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
  - name: transmitter_mode
    expr: source.transmitter_mode
    comment: Transmission mode recorded on the observation.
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
$$;

SELECT
    transmitter_mode,
    frequency_band,
    MEASURE(scheduled_observations) AS scheduled_observations,
    MEASURE(distinct_satellites) AS distinct_satellites
FROM final_project.gold.observation_activity_metrics
GROUP BY transmitter_mode, frequency_band
ORDER BY scheduled_observations DESC;