# Satellite Observation Activity Analysis

*DAT 342 Data Engineering, Fall 2026. Samantha Taylormoore.*

This pipeline combines SatNOGS observations, CelesTrak satellite catalog data, and transmitter metadata to analyze satellite observation activity. Bronze ingestion and Silver cleaning feed an observation-level Gold star schema and summaries across transmission modes, frequency bands, ground stations, and observer accounts.

The analysis describes scheduling activity and coverage within the collected sample. Observation volume is not interpreted as reception quality or station performance.

## Data sources

| Source | Type | Ingestion method | Link |
|--------|------|------------------|------|
| SatNOGS observations | API | `requests`, cursor pagination, and checkpointed NDJSON files landed in a Volume | [Observations API](https://network.satnogs.org/api/observations/) |
| CelesTrak Satellite Catalog (SATCAT) | File (CSV) | Previously staged CSV read from a Volume as strings and written to Bronze | [SATCAT documentation](https://celestrak.org/satcat/satcat-format.php) |
| SatNOGS transmitter metadata loaded into Supabase | Database (PostgreSQL) | JDBC full load from `public.transmitters` | [Transmitter data](https://db.satnogs.org/api/transmitters/) |

Observation collection expanded beyond the initial October 1 sample through a checkpointed backfill. The EDA notebook reports the actual earliest and latest observation timestamps and distinct observation dates.

## Architecture

All tables use the `final_project` catalog.

- **Bronze:** Observation pages land as NDJSON under `/Volumes/final_project/bronze/landing/`. Completed daily downloads are merged into `observations_raw` by observation ID. SATCAT and transmitter snapshots are loaded into `satcat_raw` and `transmitters_raw`.
- **Silver:** Strings are trimmed, blanks become nulls, categorical values are standardized, and dates and numeric fields are converted. Exact duplicates are removed, conflicting primary keys are flagged, and YAML validation rules separate valid records from quarantine.
- **EDA:** Silver tables are profiled for key quality, time coverage, source matching, transmission characteristics, and station and observer activity. Findings inform the Gold design.
- **Gold:** Four dimension tables describe satellites, transmitters, stations, and dates. `fact_observation` stores one row per scheduled observation, and three purpose-built summaries describe observation activity.
- A Databricks Workflow orchestrates six tasks. Three Bronze ingestion tasks and a Silver quality unit-test task run independently. Silver waits for all four to succeed, followed by Gold. Tests use synthetic data to check validation behavior without accessing external sources or modifying project tables.

Observations connect to transmitters through `transmitter_uuid = uuid` and to SATCAT through `norad_cat_id`. Gold includes observations with matching transmitter records. Missing SATCAT matches do not exclude observations.

### Gold tables

| Table | Grain and purpose |
|-------|-------------------|
| `dim_satellite` | One observed satellite identifier, enriched with available SATCAT attributes and a `satcat_matched` flag |
| `dim_transmitter` | One transmitter UUID, with retained reference attributes |
| `dim_station` | One station ID, using descriptive attributes from its latest included observation |
| `dim_date` | One UTC calendar date, used for observation start and end dates |
| `fact_observation` | One scheduled observation, with dimension keys, observer, timestamps, observation-time transmitter fields, frequency band, duration, and pass geometry |
| `activity_mode_band` | One transmission mode and frequency band, with observation counts, distinct coverage, and frequency statistics |
| `activity_station` | One station, with observation counts, satellite and mode coverage, active dates, and elevation context |
| `activity_observer` | One observer account, with observation counts and station, satellite, transmitter, and date coverage |

Observation-time mode and frequency remain separate from current transmitter reference attributes. Null modes remain distinguishable from literal source values such as `UNKNOWN`.

Dimensions use current-value Type 1 semantics. Available reference snapshots do not establish historical attribute versions, so Type 2 history is not inferred. Gold refreshes rebuild the dimensions, fact, and summaries together because generated dimension keys can change when members change.

Distinct counts and medians are recalculated at the requested grouping level rather than summed or averaged across summary rows.

<img width="2800" height="2160" alt="satellite_star_schema" src="https://github.com/user-attachments/assets/79e2a40c-2d37-4fc8-bdb3-bdd2b18039ea" />


## Repository layout

```text
setup_catalog.py                 Creates catalog, schemas, and landing Volume
workflows/
  satellite_pipeline.yaml        Databricks job configuration and task dependencies
bronze/
  ingest_observations.ipynb       Downloads observation pages and builds Bronze
  ingest_satcat.ipynb             Loads the staged SATCAT CSV into Bronze
  ingest_transmitters.ipynb       Loads Supabase transmitters through JDBC
silver/
  build_silver.ipynb              Cleaning, validation, quarantine, and join checks
  quality_rules.yml              Validation rules and quarantine thresholds
  quality.py                     Shared validation functions
gold/
  build_gold.ipynb                Builds dimensions, fact, summaries, and Gold checks
eda/
  explore_silver.ipynb            Silver profiling, visualizations, and design findings
tests/
  test_quality.py                 Unit tests for Silver validation
  run_tests.ipynb                  Runs tests and fails the task if any fail
PROPOSAL.md                      Project proposal and analysis questions
README.md                        Pipeline documentation
```

## How to run

1. Run `setup_catalog.py` once to create the catalog, schemas, and landing Volume.
2. Configure the Databricks Secrets listed below and ensure the Supabase project is active and contains `public.transmitters`.
3. Stage the SATCAT snapshot at `/Volumes/final_project/bronze/landing/satcat/satcat.csv`.
4. Open the `satellite_observation_pipeline` Databricks job. Its configuration is saved in `workflows/satellite_pipeline.yaml`.
5. Set the observation task parameters: `start_date`, `end_date` (exclusive), and `max_pages_per_run`. Each run requests one UTC day.
6. Select **Run now** and monitor task status, logs, and validation results in the job’s run history.

The job runs the Bronze ingestion and quality-test tasks, then Silver and Gold according to their dependencies. A failed ingestion or test task blocks Silver and Gold. EDA remains a separate analytical notebook.

Observation ingestion checkpoints each downloaded page and merges completed days into Bronze by observation ID. Incomplete downloads and API cooldowns fail the task, blocking downstream processing while preserving progress. After resolving a failure or waiting for the cooldown, retry using **Repair run**.

SATCAT reloads the staged CSV, and transmitter ingestion refreshes its snapshot from Supabase. Silver and Gold use overwrite refreshes. The job currently runs on demand with fixed observation dates; a recurring schedule would require an explicit date-selection policy.




## Data quality

Validation rules and per-table quarantine thresholds live in `silver/quality_rules.yml`. The Silver notebook applies them using `silver/quality.py`.

| Table | Main checks |
|-------|-------------|
| Observations | Required identifiers, timestamps, and maximum elevation; positive identifiers; recognized statuses; elevation between 0 and 90 degrees; end time not before start time |
| SATCAT | Required catalog ID; valid numeric and date conversions; recognized object types; inclination and period ranges; launch/decay ordering; apogee not below perigee |
| Transmitters | Required UUID and satellite ID; recognized status and type; positive supplied frequencies; correctly ordered frequency bounds; valid supplied update timestamp |

Exact duplicates are removed before validation. Remaining records sharing a primary key are flagged as conflicts. Optional missing metadata is allowed where the rules permit it.

Failed records retain their `quality_flag` and original conversion inputs in:

- `final_project.bronze.observations_quarantine`
- `final_project.bronze.satcat_quarantine`
- `final_project.bronze.transmitters_quarantine`

Quarantine is saved before checking the threshold. If more than **5%** of a table’s validated records are quarantined, publication of that Silver table stops.

Join validation checks shared identifier types, primary-key quality, preservation of one row per observation, and satellite ID agreement between observations and matched transmitters.

### EDA findings shaping Gold

The documented EDA sample contains **36,919 transmitter-matched observations**.

| Finding | Gold design decision |
|---------|---------------------|
| Of 837 observed satellite identifiers, 643 match SATCAT and 194 do not | Preserve unmatched identifiers with null catalog attributes and a coverage flag |
| Observation and reference modes disagree in 90 observations; downlink-low values disagree in 24 | Retain observation-time fields separately from reference attributes |
| GFSK leads in observation volume, while FM covers the most distinct satellites and transmitters | Report distinct coverage alongside observation counts |
| Observer `fredy` accounts for approximately 30.1% of analyzed observations | Include an observer activity summary and acknowledge scheduling concentration |
| Maximum elevation describes pass geometry | Retain elevation as context rather than a reception-quality measure |

These figures describe the documented EDA sample and may change after additional ingestion. Satellite-level SATCAT coverage is distinct from observation-level join coverage.

Gold validation checks fact-ID uniqueness, preservation of the included population, unique dimension keys, resolved foreign keys, and reconciliation of each summary’s observation total to the fact table.

## Dashboard

Planned for Sprint 05. Views will compare observation activity across transmission modes and frequency bands, ground stations, and observer accounts. Observation counts will appear alongside coverage metrics and the collected time period.

<img width="1242" height="543" alt="Screenshot 2026-12-06 at 5 04 36 PM" src="https://github.com/user-attachments/assets/e267e757-0211-4319-90dd-260c3664fcdd" />
<img width="1247" height="244" alt="Screenshot 2026-12-06 at 5 05 02 PM" src="https://github.com/user-attachments/assets/7e9340d9-ec8e-445d-9c2b-f55ba5464d11" />
<img width="1236" height="656" alt="Screenshot 2026-12-06 at 5 05 24 PM" src="https://github.com/user-attachments/assets/807a1fbe-a9b1-43c4-8482-9a4bc80f7d73" />
<img width="1255" height="481" alt="Screenshot 2026-12-06 at 5 05 43 PM" src="https://github.com/user-attachments/assets/a63c7912-d19e-4eff-828e-d5dda790fe31" />





## Credentials

Credentials are stored in Databricks Secrets under scope `dat342`. Passwords, connection strings, and API keys must not be committed to the repository.

| Secret key | Used by |
|------------|---------|
| `satellite-jdbc-url` | `bronze/ingest_transmitters.ipynb` |
| `satellite-db-user` | `bronze/ingest_transmitters.ipynb` |
| `satellite-db-password` | `bronze/ingest_transmitters.ipynb` |

The observations ingestion uses the public SatNOGS endpoint without an API key. SATCAT ingestion reads a previously staged CSV from the landing Volume.
