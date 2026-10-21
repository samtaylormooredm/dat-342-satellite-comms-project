# Satellite Radio Reception Analysis

*DAT 342 Data Engineering, Fall 2026. Samantha Taylormoore.*

This pipeline combines SatNOGS observations, CelesTrak satellite catalog data, and transmitter metadata to analyze reported satellite reception outcomes. Bronze ingestion and Silver cleaning are implemented. Planned Gold tables will compare outcomes and observation coverage across satellites, ground stations, pass elevations, frequency bands, and transmitter modes.

## Data sources

| Source | Type | Ingestion method | Link |
|--------|------|------------------|------|
| SatNOGS observations | API | `requests`, cursor pagination, and checkpointed NDJSON files landed in a Volume | [Observations API](https://network.satnogs.org/api/observations/) |
| CelesTrak Satellite Catalog (SATCAT) | File (CSV) | CSV copied into a Volume, read as strings, and written to Bronze | [SATCAT documentation](https://celestrak.org/satcat/satcat-format.php) |
| SatNOGS transmitter metadata loaded into Supabase | Database (PostgreSQL) | JDBC full load from `public.transmitters` | [Transmitter data](https://db.satnogs.org/api/transmitters/) |

The current observation window is October 1, 2026, 00:00 UTC through October 2, 00:00 UTC. This supports a daily snapshot; longer-term comparisons require additional observation windows.

## Architecture

All tables use the `final_project` catalog.

- **Bronze:** Observation pages land as NDJSON under `/Volumes/final_project/bronze/landing/`. SATCAT is copied into the landing Volume before ingestion, while transmitters are read directly from Supabase through JDBC. Each source is written to a separate Delta table: `observations_raw`, `satcat_raw`, or `transmitters_raw`.
- **Silver:** Strings are trimmed, blanks become nulls, categorical values are standardized, and dates and numeric fields are converted. Exact duplicates are removed, conflicting primary keys are flagged, and YAML validation rules separate valid records from quarantine.
- **Join validation:** Observations connect to transmitters through `transmitter_uuid = uuid` and to SATCAT through `norad_cat_id`. Left joins preserve observations without matching catalog metadata. The combined `joined` DataFrame validates the three-source integration but is not yet saved as a Gold table.
- **Gold (planned):** Selected attributes from all three sources will support observation-level analysis and summaries by station, satellite, transmitter mode, frequency band, and pass elevation.

## Repository layout

```text
setup_catalog.py                 Creates catalog, schemas, and landing Volume
run_pipeline.ipynb               Runs Bronze ingestion followed by Silver
bronze/
  ingest_observations.ipynb       Downloads observation pages and builds Bronze
  ingest_satcat.ipynb             Lands the SATCAT CSV and builds Bronze
  ingest_transmitters.ipynb       Loads Supabase transmitters through JDBC
silver/
  build_silver.ipynb              Cleaning, validation, quarantine, and join checks
  quality_rules.yml              Validation rules and quarantine thresholds
  quality.py                     Shared validation functions
gold/                            Planned dimensional model and summary tables
eda/                             Planned exploration of Silver data
PROPOSAL.md                      Project proposal
README.md                        Pipeline documentation
```

## How to run

1. Open the repository in Databricks and run `setup_catalog.py` once.
2. Configure the Databricks Secrets listed below and ensure Supabase contains `public.transmitters`.
3. Place `satcat.csv` at the Workspace path configured by `SOURCE_FILE` in `bronze/ingest_satcat.ipynb`. Adjust the path for your Workspace.
4. Run `run_pipeline.ipynb`, which executes:
   1. `bronze/ingest_observations`
   2. `bronze/ingest_satcat`
   3. `bronze/ingest_transmitters`
   4. `silver/build_silver`
5. Inspect individual executions through the runner's **Notebook Workflows** output. Quarantined records can also be queried from their saved Bronze tables.

The runner executes notebooks sequentially and stops if a notebook raises an error. Each notebook can also be run independently.

Observation ingestion saves a checkpoint after each downloaded page. If the API returns HTTP 429, wait for the reported cooldown and rerun to resume. Incomplete downloads stop before Bronze publication; completed downloads reuse the landed files. Use a separate landing folder and checkpoint for a different date window.

Bronze and Silver writes currently overwrite previous table contents rather than append historical snapshots. Gold execution will be added when implemented.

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

Quarantine is saved before checking the threshold. If more than **5%** of a table's validated records are quarantined, publication of that Silver table stops.

Current results:

| Table | Silver rows | Quarantined rows |
|-------|------------:|-----------------:|
| Observations | 5,958 | 16 |
| SATCAT | 70,882 | 0 |
| Transmitters | 5,121 | 0 |

The 16 quarantined observations have missing station IDs.

Join validation checks shared identifier types, non-null and unique primary keys, preservation of one row per observation, and satellite ID agreement between observations and matched transmitters.

| Reference source | Matched observations | Coverage | Unmatched observations |
|------------------|---------------------:|---------:|-----------------------:|
| SATCAT | 4,096 | 68.75% | 1,862 |
| Transmitters | 5,958 | 100.00% | 0 |

The unmatched SATCAT observations reference 103 identifiers absent from the original CSV. Temporary SatNOGS identifiers explain at least some mismatches. These observations remain valid and are preserved by left joins, with null SATCAT metadata. Analyses requiring catalog attributes will report their coverage. A possible improvement is a verified mapping between SatNOGS identifiers and official catalog IDs.

## Dashboard

Planned for Sprint 05 after Gold tables are implemented. Initial views will compare reported observation outcomes across ground stations, satellites, and transmitter characteristics, showing observation counts alongside percentages.

## Credentials

Credentials are stored in Databricks Secrets under scope `dat342`. Passwords, connection strings, and API keys must not be committed to the repository.

| Secret key | Used by |
|------------|---------|
| `satellite-jdbc-url` | `bronze/ingest_transmitters.ipynb` |
| `satellite-db-user` | `bronze/ingest_transmitters.ipynb` |
| `satellite-db-password` | `bronze/ingest_transmitters.ipynb` |

The current observations ingestion uses the public SatNOGS endpoint without an API key. SATCAT ingestion reads a locally supplied CSV.