# Satellite Observation Activity Analysis

*DAT 342 Data Engineering, Fall 2026. Samantha Taylormoore.*

This pipeline combines SatNOGS observations, CelesTrak satellite catalog data, and transmitter metadata to analyze scheduled satellite observation activity. Bronze ingestion and Silver validation feed an observation-level Gold star schema. A metric view powers a Databricks dashboard that compares transmission modes, frequency bands, and ground station activity.

The analysis describes scheduling and satellite coverage within the collected sample. Reception quality and station performance are outside its scope.

## Data sources

| Source | Type | Ingestion method | Link |
|--------|------|------------------|------|
| SatNOGS observations | API | Cursor-paginated requests with checkpointed NDJSON pages in a Databricks Volume | [Observations API](https://network.satnogs.org/api/observations/) |
| CelesTrak Satellite Catalog (SATCAT) | CSV | Staged CSV read as strings and written to Bronze | [SATCAT documentation](https://celestrak.org/satcat/satcat-format.php) |
| SatNOGS transmitter metadata in Supabase | PostgreSQL | JDBC snapshot of `public.transmitters` | [Transmitter data](https://db.satnogs.org/api/transmitters/) |

The dashboard sample covers five UTC observation start dates. It includes October 1 and October 20–23, 2026. A checkpointed backfill expanded collection beyond the initial October 1 sample.

## Architecture

All tables and the metric view use the `final_project` catalog.

- **Bronze** lands observation pages as NDJSON under `/Volumes/final_project/bronze/landing/` and merges completed daily downloads into `observations_raw` by observation ID. The SATCAT and transmitter notebooks load their snapshots into `satcat_raw` and `transmitters_raw`.
- **Silver** standardizes strings and categories, converts dates and numeric fields, removes exact duplicates, and flags conflicting primary keys. YAML validation rules direct invalid records to quarantine.
- **EDA** profiles the Silver tables for key quality, source matches, date coverage, and observation activity. The notebook runs separately from the production workflow.
- **Gold** builds an observation fact table, four dimensions, and three summaries. The Gold notebook also checks keys, joins, and totals.
- **Metric view and dashboard** use the Gold fact table and its date and station dimensions to compare scheduled observations and distinct satellite, transmitter, and station counts. The metric view recalculates each measure from the observation rows that match the selected filters.

The Databricks job runs the three Bronze ingestion notebooks, then builds Silver and Gold in dependency order. The repository also includes a notebook runner for the Silver quality unit tests. These tests use synthetic data to check validation behavior without accessing external sources or modifying project tables.

Observations match transmitter records on `transmitter_uuid = uuid` and SATCAT records on `norad_cat_id`. The Gold fact includes observations with matching transmitter records and retains satellites with missing SATCAT attributes.

### Gold tables

| Table | Grain and purpose |
|-------|-------------------|
| `dim_satellite` | One observed satellite identifier with available SATCAT attributes and a `satcat_matched` flag |
| `dim_transmitter` | One transmitter UUID with its reference attributes |
| `dim_station` | One station ID with its name and coordinates from the latest included observation |
| `dim_date` | One UTC calendar date, used for observation start and end dates |
| `fact_observation` | One scheduled observation with dimension keys, observer, timestamps, observation-time transmitter fields, frequency band, duration, and pass geometry |
| `activity_mode_band` | One transmission mode and frequency band, with observation counts, distinct coverage, and frequency statistics |
| `activity_station` | One station, with observation counts, satellite and mode coverage, active dates, and elevation context |
| `activity_observer` | One observer account, with observation counts and station, satellite, transmitter, and date coverage |

Observation-time mode and frequency are stored separately from current transmitter reference attributes. The pipeline distinguishes missing modes from the literal SatNOGS value `UNKNOWN`. The metric view groups selected mode variants for the dashboard while retaining the original mode field.

Dimensions use Type 1 semantics. Gold refreshes rebuild the dimensions, fact, and summaries together because generated dimension keys can shift when dimension membership changes.

<img width="2800" height="2160" alt="Gold star schema showing the observation fact table and its satellite, transmitter, station, and date dimensions" src="https://github.com/user-attachments/assets/79e2a40c-2d37-4fc8-bdb3-bdd2b18039ea" />

## Repository layout

```text
setup_catalog.py                      Creates the catalog, schemas, and landing Volume
workflows/
  satellite_pipeline.yaml             Databricks job configuration and task dependencies
bronze/
  ingest_observations.ipynb            Downloads observation pages and builds Bronze
  ingest_satcat.ipynb                  Loads the staged SATCAT CSV
  ingest_transmitters.ipynb            Loads Supabase transmitters through JDBC
silver/
  build_silver.ipynb                   Cleans and validates records and checks joins
  quality_rules.yml                    Defines validation rules and quarantine thresholds
  quality.py                          Implements shared validation functions
gold/
  build_gold.ipynb                     Builds and validates Gold tables
  observation_activity_metrics.sql     Defines the dashboard metric view
eda/
  explore_silver.ipynb                 Profiles Silver data and documents design findings
tests/
  test_quality.py                      Unit tests for Silver validation
  run_tests.ipynb                      Runs the quality tests in Databricks
PROPOSAL.md                            Project proposal and analysis questions
README.md                              Pipeline and dashboard documentation
```

## How to run

1. Run `setup_catalog.py` to create the `final_project` catalog, schemas, and landing Volume.
2. Configure the Databricks Secrets listed below and confirm that the Supabase project contains `public.transmitters`.
3. Stage the SATCAT CSV at `/Volumes/final_project/bronze/landing/satcat/satcat.csv`.
4. Open the `satellite_observation_pipeline` job in Databricks. Use `workflows/satellite_pipeline.yaml` as the job configuration reference and check that the job points to the Git branch you intend to run.
5. Set `start_date`, `end_date` (exclusive), and `max_pages_per_run` for the observation ingestion task. Each run requests one UTC day. To rebuild the dashboard sample from an empty catalog, run the job for October 1 and each day from October 20 through October 23, 2026.
6. Select **Run now** and check the task results in the job’s run history. To run the Silver validation unit tests separately, open `tests/run_tests.ipynb` and run it in Databricks.
7. After Gold builds successfully, run the `CREATE OR REPLACE VIEW ... WITH METRICS` statement in [`gold/observation_activity_metrics.sql`](gold/observation_activity_metrics.sql). Run that statement when setting up the view or changing its definition. In Databricks AI/BI Dashboards, select `final_project.gold.observation_activity_metrics` as the dataset.

Observation ingestion saves each downloaded page as a checkpoint. Incomplete downloads and API cooldowns fail the ingestion task and preserve progress. After resolving the issue or waiting for the cooldown, use **Repair run** to resume. SATCAT and transmitter ingestion refresh their Bronze snapshots. Silver and Gold use overwrite refreshes.

## Data quality

Validation rules and quarantine thresholds are defined in `silver/quality_rules.yml` and applied by `silver/quality.py`.

| Table | Main checks |
|-------|-------------|
| Observations | Required identifiers, timestamps, and maximum elevation, positive identifiers, recognized statuses, elevation from 0 to 90 degrees, and valid start and end time ordering |
| SATCAT | Required catalog ID, valid numeric and date conversions, recognized object types, inclination and period ranges, launch and decay date ordering, and apogee at or above perigee |
| Transmitters | Required UUID and satellite ID, recognized status and type, positive supplied frequencies, ordered frequency bounds, and valid supplied update timestamp |

Exact duplicates are removed before validation. Records that still share a primary key are flagged as conflicts. The rules allow missing metadata for optional fields.

Failed records retain their `quality_flag` and original conversion inputs in:

- `final_project.bronze.observations_quarantine`
- `final_project.bronze.satcat_quarantine`
- `final_project.bronze.transmitters_quarantine`

Silver saves the quarantine records before checking the threshold. If more than **5%** of a table’s validated rows are quarantined, publication of that Silver table stops.

Join validation checks identifier types, primary-key quality, preservation of one row per observation, and satellite ID agreement between observations and matched transmitters. Gold checks fact-ID uniqueness, dimension-key uniqueness, foreign-key resolution, and reconciliation of each summary’s observation total to the fact table.

### EDA findings shaping Gold

The documented sample contains **36,919 transmitter-matched observations** and **837 distinct satellite identifiers**.

| Finding | Gold design decision |
|---------|---------------------|
| Of 837 observed satellite identifiers, 643 match SATCAT and 194 lack catalog matches | Retain all observed satellite identifiers with a flag for SATCAT coverage |
| Observation and reference modes differ in 90 observations, and downlink-low values differ in 24 | Keep observation-time fields separate from reference attributes |
| GFSK leads by observation count among original mode labels, while FM covers the most distinct satellites and transmitters | Report observation counts alongside distinct coverage |
| Grouping selected mode variants puts FSK first by observation count in the dashboard | Keep both the original mode and the grouped dashboard field |
| Maximum elevation describes the geometry of a pass | Retain maximum elevation as observation context |

These findings describe the five sampled dates. Additional ingestion can change the counts and rankings.

## Dashboard

The Databricks dashboard uses `final_project.gold.observation_activity_metrics` to explore 36,919 scheduled SatNOGS observations from October 1 and October 20–23, 2026 (UTC). Use the date filter to compare observation counts by transmission mode and frequency band, map ground station activity, and see how many distinct satellites each station targeted.

<img width="1242" height="543" alt="Dashboard date filter and stacked bar chart of scheduled observations by transmission mode and frequency band" src="https://github.com/user-attachments/assets/e267e757-0211-4319-90dd-260c3664fcdd" />

<img width="1247" height="244" alt="Transmission mode acronym key and total scheduled observations counter" src="https://github.com/user-attachments/assets/7e9340d9-ec8e-445d-9c2b-f55ba5464d11" />

<img width="1236" height="656" alt="World map of scheduled observations by SatNOGS ground station and frequency band" src="https://github.com/user-attachments/assets/807a1fbe-a9b1-43c4-8482-9a4bc80f7d73" />

<img width="1255" height="481" alt="Ground station activity table ranked by scheduled observation count, with distinct satellite counts" src="https://github.com/user-attachments/assets/a63c7912-d19e-4eff-828e-d5dda790fe31" />

## Credentials

The transmitter ingestion notebook uses Databricks Secrets under the `dat342` scope. Keep passwords, connection strings, and API keys out of the repository.

| Secret key | Used by |
|------------|---------|
| `satellite-jdbc-url` | `bronze/ingest_transmitters.ipynb` |
| `satellite-db-user` | `bronze/ingest_transmitters.ipynb` |
| `satellite-db-password` | `bronze/ingest_transmitters.ipynb` |

Observation ingestion uses the public SatNOGS endpoint. SATCAT ingestion reads the CSV staged in the landing Volume.
