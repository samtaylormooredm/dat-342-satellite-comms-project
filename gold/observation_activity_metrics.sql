CREATE OR REPLACE VIEW final_project.gold.observation_activity_metrics
WITH METRICS
LANGUAGE YAML
AS $$
version: 1.1
comment: Scheduled satellite observation activity for observations with matching transmitter metadata.
source: final_project.gold.fact_observation
joins:
  - name: start_date
    source: final_project.gold.dim_date
    'on': source.start_date_key = start_date.date_key
  - name: station
    source: final_project.gold.dim_station
    'on': source.station_key = station.station_key
fields:
  - name: observation_date
    expr: start_date.date
    comment: UTC date when the scheduled observation starts.
  - name: station_id
    expr: station.station_id
    comment: SatNOGS ID of the ground station assigned to the observation.
  - name: station_name
    expr: station.station_name
    comment: Name reported for the SatNOGS ground station.
  - name: station_latitude
    expr: CAST(station.station_lat AS DOUBLE)
    comment: Reported ground station latitude in decimal degrees.
  - name: station_longitude
    expr: CAST(station.station_lng AS DOUBLE)
    comment: Reported ground station longitude in decimal degrees.
  - name: transmitter_mode
    expr: source.transmitter_mode
    comment: Transmission mode recorded on the observation.
  - name: transmitter_mode_group
    display_name: Transmission mode group
    expr: >-
      CASE
        WHEN source.transmitter_mode IN (
          'FSK AX.100 MODE 5', 'FSK AX.25 G3RUH', 'FSK QUBIK', 'GENESIS FSK'
        ) THEN 'FSK'
        WHEN source.transmitter_mode = 'AFSK TUBIX10' THEN 'AFSK'
        WHEN source.transmitter_mode = 'BPSK PMT-A3' THEN 'BPSK'
        WHEN source.transmitter_mode = 'GFSK PKST' THEN 'GFSK'
        WHEN source.transmitter_mode = 'GMSK USP' THEN 'GMSK'
        WHEN source.transmitter_mode = 'MSK AX.100 MODE 5' THEN 'MSK'
        ELSE source.transmitter_mode
      END
    comment: Observation-time mode grouped under its base label for selected protocol variants.
  - name: frequency_band
    expr: source.frequency_band
    comment: Band derived from the frequency recorded on the observation.
  - name: observer
    expr: source.observer
    comment: SatNOGS account that scheduled the observation.
measures:
  - name: scheduled_observations
    expr: COUNT(1)
    comment: Number of scheduled observations included in Gold.
  - name: distinct_satellites
    expr: COUNT(DISTINCT source.satellite_key)
    comment: Number of distinct satellites targeted by the included observations.
  - name: distinct_transmitters
    expr: COUNT(DISTINCT source.transmitter_key)
    comment: Number of distinct transmitters targeted by the included observations.
  - name: distinct_stations
    expr: COUNT(DISTINCT source.station_key)
    comment: Number of distinct ground stations assigned to the included observations.
$$;

SELECT
    transmitter_mode_group,
    MEASURE(scheduled_observations) AS scheduled_observations
FROM final_project.gold.observation_activity_metrics
WHERE transmitter_mode_group IS NOT NULL
GROUP BY transmitter_mode_group
HAVING MEASURE(scheduled_observations) >= 100
ORDER BY scheduled_observations DESC, transmitter_mode_group;

SELECT
    observer,
    MEASURE(scheduled_observations) AS scheduled_observations,
    MEASURE(distinct_stations) AS distinct_stations
FROM final_project.gold.observation_activity_metrics
GROUP BY observer
ORDER BY scheduled_observations DESC
LIMIT 10;


SELECT
    station_id,
    MEASURE(scheduled_observations) AS scheduled_observations,
    MEASURE(distinct_satellites) AS distinct_satellites
FROM final_project.gold.observation_activity_metrics
WHERE observation_date IS NOT NULL
GROUP BY station_id
ORDER BY scheduled_observations DESC
LIMIT 10;