# Satellite Observation Activity Analysis

*DAT 342 Data Engineering, Fall 2026. Samantha Taylormoore.*

This project examines how satellite observation activity is distributed across transmission modes, frequency bands, and ground stations. The pipeline combines SatNOGS observation records with CelesTrak satellite catalog data and transmitter metadata stored in Supabase. An interactive Databricks dashboard compares scheduled observation volume by mode and band, maps ground station activity, and shows how coverage varies across stations based on the number of distinct satellites each station targeted.

## Data sources

| Source | Type | Ingestion method | Link |
|--------|------|------------------|------|
| SatNOGS observations | API | Cursor-paginated requests with checkpointed NDJSON pages in a Databricks Volume | [Observations API](https://network.satnogs.org/api/observations/) |
| CelesTrak Satellite Catalog (SATCAT) | CSV | Staged CSV read as strings and written to Bronze | [SATCAT documentation](https://celestrak.org/satcat/satcat-format.php) |
| SatNOGS transmitter metadata in Supabase | PostgreSQL | JDBC snapshot of `public.transmitters` | [Transmitter data](https://db.satnogs.org/api/transmitters/) |

The dashboard sample covers five UTC observation start dates. It includes October 1 and October 20–23, 2026. A checkpointed backfill expanded collection beyond the initial October 1 sample.

## Architecture

The Databricks workflow builds Bronze, Silver, and Gold tables in the
`final_project` catalog.

- **Bronze** checkpoints SatNOGS API pages, merges completed daily downloads by
  observation ID, and loads SATCAT and Supabase transmitter snapshots.
- **Silver** standardizes and validates records, removes exact duplicates, and
  routes invalid records to quarantine.
- **Gold** builds and validates the observation fact table, dimensions, and
  activity summaries. Observations join to transmitters by UUID and to SATCAT
  by NORAD catalog ID. The Gold fact requires a transmitter match and retains
  observations with missing SATCAT metadata.
- **Metric view** joins the Gold fact to its date and station dimensions,
  groups selected transmission mode variants, and recalculates observation
  totals and distinct counts for the current dashboard filters.

### Gold tables

| Table | Grain and purpose |
|---|---|
| `fact_observation` | One scheduled observation, with dimension keys, timestamps, observation-time mode and band, and pass geometry |
| `dim_satellite` | One satellite identifier, with available SATCAT attributes and a match flag |
| `dim_transmitter` | One transmitter UUID, with reference attributes |
| `dim_station` | One ground station, with its latest included name and coordinates |
| `dim_date` | One UTC calendar date |
| `activity_mode_band` | One original transmission mode and frequency band, with activity and coverage counts |
| `activity_station` | One ground station, with activity and coverage counts |
| `activity_observer` | One observer account, with activity and coverage counts |

Gold rebuilds the fact, dimensions, and summaries together to keep generated
dimension keys consistent across refreshes.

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

1. Run `setup_catalog.py`, configure the Databricks secrets listed below, and
   confirm that `public.transmitters` is available in Supabase. Stage the SATCAT
   CSV at `/Volumes/final_project/bronze/landing/satcat/satcat.csv`.
2. Open the `satellite_observation_pipeline` job using
   [`workflows/satellite_pipeline.yaml`](workflows/satellite_pipeline.yaml) as the
   configuration reference. Set `start_date`, `end_date` (exclusive), and
   `max_pages_per_run`, then select **Run now**. To reproduce the dashboard sample
   from an empty catalog, run the job once for each UTC date listed in **Data sources**.
3. After Gold succeeds, run the `CREATE OR REPLACE VIEW ... WITH METRICS` statement
   in [`gold/observation_activity_metrics.sql`](gold/observation_activity_metrics.sql).
   Use `final_project.gold.observation_activity_metrics` as the dashboard dataset.

Use **Repair run** to resume an incomplete observation download from its saved
checkpoint. Run the Silver validation tests separately with
[`tests/run_tests.ipynb`](tests/run_tests.ipynb).

## Data quality

Silver standardizes data types, removes exact duplicates, and flags records
that still share a primary key. Validation rules in `silver/quality_rules.yml`
check required fields, valid ranges, and consistency within each record, such
as observation start and end times or transmitter frequency bounds.

Invalid records are written to source-specific quarantine tables with a
`quality_flag` and the original values used in type conversions. If more than
5% of a source's evaluated records are quarantined, the pipeline stops
publication of that Silver table.

Join checks verify that reference matches preserve one row per observation
and that matched transmitter and observation records agree on satellite ID.
Gold checks fact and dimension key uniqueness, verifies that foreign keys
resolve, and reconciles summary observation counts to the fact table.

### EDA findings shaping Gold

The sample contains **36,919 transmitter-matched observations** across
**837 distinct satellite identifiers**.

| Finding | Design decision |
|---|---|
| 643 of 837 satellite identifiers matched SATCAT. | Retain all 837 identifiers and flag catalog matches. |
| Observation and reference modes differed in 90 records, and downlink-low values differed in 24. | Store observation-time and reference attributes separately. |
| GFSK led in observation volume among original mode labels, while FM had the broadest satellite and transmitter coverage. | Report observation volume alongside distinct coverage. |
| FSK led after selected mode variants were grouped. | Preserve the original mode in Gold and expose a grouped mode in the dashboard metric view. |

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
