# Project proposal

*Name: Samantha Taylormoore*

*Date: 10/7/26*


## 1. Project summary

My project will examine satellite radio reception by combining ground-station observation records from SatNOGS with satellite catalog information from CelesTrak and transmitter metadata stored in Supabase. The finished pipeline will organize these sources into joined datasets that support comparisons across satellites, ground stations, transmitter modes, frequency bands, and satellite pass elevations. Its Gold tables could help ground-station operators and researchers identify patterns in reported reception outcomes and understand which satellites and transmitters have the most observation coverage. These results will describe associations in the collected observations rather than establish why a particular transmission was successfully received.

## 2. Questions your pipeline will answer

1. Within the selected observation period, which satellites have the highest reported reception success rates, and how many observations support each rate?

2. For satellites observed by multiple ground stations, how do reported reception success rates differ across stations?

3. How does reported reception success vary across maximum pass elevation ranges of 0–30, 30–60, and 60–90 degrees?

4. How do observation counts and reported reception success rates differ across frequency bands and transmitter modes?

## 3. Data sources

### 3.1 API source

- **Name and link:** [SatNOGS Network observations API](https://network.satnogs.org/api/observations/)
- **What it contains:** Each record represents one scheduled satellite observation by a ground station. Fields include the observation ID, satellite catalog number, station ID and location, transmitter UUID, observation start and end times, maximum pass elevation, frequency, transmitter mode, and reported observation status. For Sprint 01, I plan to ingest a sample of approximately 250 observations from October 1, 2026. I will expand the historical coverage in later sprints as the API’s rate limits permit.
- **Access:**  My initial requests succeeded without an API key. Responses contain 25 records per page, and cursor pagination is provided through the HTTP Link header. During testing, I received a 429 Too Many Requests response after retrieving approximately 1,500 records. Subsequent ingestion will use smaller batches, save each page immediately, and respect the API’s Retry-After header.
- **Update frequency:** This is a changing operational dataset. New observations are scheduled over time, and existing records can change as observation results are uploaded or reviewed. I have not confirmed a fixed update schedule.
- **Real or mock:** This is a real API containing satellite observation records.

### 3.2 File source (CSV, JSON, or Parquet)

- **Name and link:** [CelesTrak Satellite Catalog (SATCAT)](https://celestrak.org/satcat/), publishes and formats the SATCAT for public access, which is the underlying official satellite tracking data originates from the USSF.
- **Format:** CSV 
- **What it contains:** Each row represents one cataloged space object, and contains approximately 70,000 rows and is 6.8 MB. It includes NORAD (North American Aerospace Defense Command) catalog numbers, international designators, object types, ownership and operational status codes, launch and decay dates, and orbital characteristics such as period, inclination, apogee, and perigee. These fields will provide context for the objects observed by SatNOGS and support comparisons across launch years and object characteristics. 
- **How you will obtain it:** Direct download from CelesTrak SATCAT.

### 3.3 Database source (SQL or MongoDB)

- **Name:** Satellite transmitter reference database.
- **Database:** Supabase (Postgres).
- **What it contains:** A transmitters table with one row per transmitter UUID. Planned fields include transmitter description, satellite identifier, operating mode, frequency bounds, baud rate, and status. I expect hundreds to a few thousand records, with the actual count and available fields confirmed during exploration.
- **Where the data comes from:** I will obtain publicly available transmitter metadata from SatNOGS DB and load it into Supabase during source setup. The pipeline will then ingest the table through JDBC. Transmitter UUIDs will connect these reference records to individual SatNOGS observations.

At this point, the database source is the least explored part of my plan. I still need to test access, inspect the transmitter records, and verify UUID matches with the observation data before finalizing its setup.

## 4. How the sources connect

*Your sources need to relate to each other: a Gold layer built from three unrelated datasets is three projects, not one. What keys or attributes will you join on (a location, a date, an ID, a name)? What problems do you anticipate in matching them (inconsistent formats, different granularity, missing values)?*

SatNOGS observations will be the central dataset, with each record representing one satellite observation by a ground station. I will join the observations’ `norad_cat_id` to the CelesTrak catalog’s `NORAD_CAT_ID` to add launch, ownership, and orbital information. I also plan to join the observations’ `transmitter_uuid` to the transmitter database’s `uuid` to add transmitter reference information. Multiple observations can refer to the same cataloged object or transmitter, making these planned many-to-one joins.

Initial API exploration confirmed that observation records contain both join identifiers, but overlap with the reference datasets still needs to be verified. Potential problems include different ID data types, missing identifiers, duplicate reference keys, and unmatched records. Another potential area I will need to investigate more is that some of the API fields contain nested structures, such as dictionaries and arrays, which may need to be flattened in Silver before they can be used for analysis.

## 5. Ingestion plan

- **API:** Following the API ingestion pattern from Lesson 06, I used `requests` and cursor links in the HTTP response headers to download a sample of 250 observations from October 1, 2026. Each page was saved immediately as newline-delimited JSON under `/Volumes/final_project/bronze/landing/observations_2026-10-01_sample`. This initial sample uses overwrite mode; later sprints will expand coverage and investigate incremental ingestion.
- **File:** I downloaded the CelesTrak SATCAT CSV, containing approximately 70,000 rows and totaling 6.8 MB. I will upload it to `/Volumes/final_project/bronze/landing`, read it with Spark’s CSV reader, and write `final_project.bronze.satcat_raw`. This will initially be a one-time full load of the catalog snapshot.
- **Database:** I will obtain transmitter metadata from SatNOGS DB and populate a Supabase `transmitters` table. Following the database ingestion pattern from class, I will use JDBC to perform an initial full load into `final_project.bronze.transmitters_raw`. Credentials will be stored in the `dat342` secret scope.


## 6. Risks and open questions

API rate limiting is a confirmed risk. Initial testing received a `429 Too Many Requests` response after approximately 1,500 observations, followed by a lengthy cooldown. A later attempt successfully saved 250 observations using a ten-page limit and pauses between requests. I will continue saving pages immediately, respect the `Retry-After` header, and add checkpointing before expanding ingestion. 

The transmitter database remains the least explored source. I still need to test access, confirm available fields, and verify UUID matches. I will also confirm that the observation and transmitter datasets satisfy the course’s source requirements despite originating within the same ecosystem.

Other risks include unmatched catalog records, duplicate reference keys, changing source schemas, and differences between current reference metadata and historical observations. I will validate join coverage and report missing information rather than silently dropping observations. For analysis, `unknown` and `failed` outcomes will be reported separately rather than automatically counted as unsuccessful reception.
