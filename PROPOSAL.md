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

- **Name and link:** [SatNOGS Network observations API.](https://docs.satnogs.org/projects/satnogs-network/en/stable/api.html)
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

## 5. Ingestion plan

*For each source, briefly describe how you will land it in Bronze: which technique from our course you will use, whether it is a one-time full load or incremental, and where raw files will land (your `final_project.bronze.landing` Volume).*

## 6. Risks and open questions

*What could go wrong? Examples: an API that might change or disappear, a rate limit that makes a full load slow, a file too large for Free Edition, uncertain terms of service for a site you want to scrape. What will you do if a source falls through?*
