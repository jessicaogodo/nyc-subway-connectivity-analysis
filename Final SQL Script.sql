USE nyc_subway;

SELECT sc.complex_id, sc.complex_name, b.borough_name, sc.land_use_type, sc.hub_score, sc.is_accessible
FROM station_complexes sc
JOIN boroughs b on sc.borough_id = b.borough_id
WHERE sc.land_use_type = 'Institutional'
ORDER BY b.borough_name;


-- Query 1: How many stations Per borough and what types
SELECT
    b.borough_name,
    COUNT(sc.complex_id) AS total_stations,
    SUM(CASE WHEN sc.land_use_type = 'Institutional' THEN 1 ELSE 0 END) AS institutional_count,
    ROUND(AVG(sc.hub_score), 2) AS avg_hub_score
FROM boroughs b
JOIN station_complexes sc ON b.borough_id = sc.borough_id
GROUP BY b.borough_name
ORDER BY total_stations DESC;


-- Query 2: The Total Passenger Count by Borough
SELECT
    b.borough_name,
    SUM(hr.entries_count + hr.exits_count) AS total_ridership,
    COUNT(DISTINCT sc.complex_id) AS station_count
FROM boroughs b
JOIN station_complexes sc ON b.borough_id = sc.borough_id
JOIN hourly_ridership hr ON sc.complex_id = hr.complex_id
GROUP BY b.borough_name
ORDER BY total_ridership DESC; 


-- Query 3: How many train Lines Per Borough
SELECT
    b.borough_name,
    COUNT(DISTINCT s.route_id) AS route_count,
    COUNT(DISTINCT s.stop_id) AS total_stops
FROM boroughs b
JOIN station_complexes sc ON b.borough_id = sc.borough_id
JOIN stops s ON sc.complex_id = s.complex_id
GROUP BY b.borough_name
ORDER BY route_count DESC;


-- Query 4: How easy is it to switch trains per borough
SELECT
    b.borough_name,
    COUNT(t.transfer_id) AS total_transfers
FROM boroughs b
JOIN station_complexes sc ON b.borough_id = sc.borough_id
JOIN stops s ON sc.complex_id = s.complex_id
JOIN transfers t ON s.stop_id = t.from_stop_id
GROUP BY b.borough_name
ORDER BY total_transfers DESC;

-- Query 5: Connectivity index (normalized) 
CREATE OR REPLACE VIEW vw_borough_connectivity AS
SELECT c.*,
    ROUND(route_count / MAX(route_count) OVER(), 4) AS routes_norm,
    ROUND(total_stops / MAX(total_stops) OVER(), 4) AS stops_norm,
    ROUND(total_transfers / MAX(total_transfers) OVER(), 4) AS transfers_norm,
    ROUND(avg_hub_score / MAX(avg_hub_score) OVER(), 4) AS hub_norm,
    (
        route_count / MAX(route_count) OVER() +
        total_stops / MAX(total_stops) OVER() +
        total_transfers / MAX(total_transfers) OVER() +
        avg_hub_score / MAX(avg_hub_score) OVER()
    ) / 4 AS connectivity_index
FROM (
    SELECT b.borough_name,
        COUNT(DISTINCT s.route_id) AS route_count,
        COUNT(DISTINCT s.stop_id) AS total_stops,
        COUNT(DISTINCT t.transfer_id) AS total_transfers,
        (
            SELECT AVG(sc2.hub_score)
            FROM station_complexes sc2
            WHERE sc2.borough_id = b.borough_id
        ) AS avg_hub_score
    FROM boroughs b
    JOIN station_complexes sc ON b.borough_id = sc.borough_id
    JOIN stops s ON sc.complex_id = s.complex_id
    LEFT JOIN transfers t ON s.stop_id = t.from_stop_id
    GROUP BY b.borough_id, b.borough_name
) AS c;

SELECT *
FROM vw_borough_connectivity
ORDER BY connectivity_index DESC;


-- Query 6: Ridership Vs Connectivity
SELECT r.borough_name,
    r.total_ridership,
    ROUND(c.connectivity_index, 4) AS connectivity_index,
    ROUND(r.total_ridership / NULLIF(c.connectivity_index, 0), 2) AS demand_supply_ratio
FROM (
    SELECT b.borough_name,
        SUM(hr.entries_count + hr.exits_count) AS total_ridership
    FROM boroughs b
    JOIN station_complexes sc ON b.borough_id = sc.borough_id
    JOIN hourly_ridership hr ON sc.complex_id = hr.complex_id
    GROUP BY b.borough_name
) AS r
JOIN vw_borough_connectivity c
    ON r.borough_name = c.borough_name
ORDER BY demand_supply_ratio DESC;


-- Query 7: Healthcare Stations vs. Everything else 
SELECT sc.land_use_type,
    COUNT(DISTINCT sc.complex_id) AS station_count,
    SUM(hr.entries_count + hr.exits_count) AS total_ridership,
    ROUND(SUM(hr.entries_count + hr.exits_count) / COUNT(DISTINCT sc.complex_id), 2) AS avg_ridership_per_station,
    ROUND(AVG(sc.hub_score), 2) AS avg_hub_score,
    CASE
        WHEN sc.land_use_type = 'Institutional' THEN 'Healthcare Focus'
        ELSE 'Other'
    END AS category
FROM station_complexes sc
JOIN hourly_ridership hr ON sc.complex_id = hr.complex_id
GROUP BY sc.land_use_type
ORDER BY avg_ridership_per_station DESC;


-- Query 8: How Supported Are the Healthcare Stations?
SELECT sc.complex_name, b.borough_name,sc.hub_score, sc.is_accessible,
    COUNT(DISTINCT s.route_id) AS route_count,
    COUNT(DISTINCT s.stop_id) AS stop_count,
    COUNT(DISTINCT t.transfer_id) AS transfer_count
FROM station_complexes sc
JOIN boroughs b ON sc.borough_id = b.borough_id
JOIN stops s ON sc.complex_id = s.complex_id
LEFT JOIN transfers t ON s.stop_id = t.from_stop_id
WHERE sc.land_use_type = 'Institutional'
GROUP BY sc.complex_name, b.borough_name, sc.hub_score, sc.is_accessible
ORDER BY route_count DESC;


-- Query 9: Peak vs. Off-Peak Ridership
WITH hourly_totals AS (
    SELECT
        b.borough_name,
        hr.service_date,
        hr.hour_ending,
        CASE
            WHEN HOUR(hr.hour_ending) BETWEEN 7 AND 9
              OR HOUR(hr.hour_ending) BETWEEN 16 AND 19
            THEN 'Peak'
            ELSE 'Off-Peak'
        END AS period_type,
        SUM(hr.entries_count + hr.exits_count)
            AS hourly_ridership
    FROM boroughs b
    JOIN station_complexes sc
        ON b.borough_id = sc.borough_id
    JOIN hourly_ridership hr
        ON sc.complex_id = hr.complex_id
    GROUP BY b.borough_name,
             hr.service_date,
             hr.hour_ending
)
SELECT
    borough_name,
    SUM(CASE WHEN period_type = 'Peak'
        THEN hourly_ridership ELSE 0 END)
        AS peak_ridership,
    SUM(CASE WHEN period_type = 'Off-Peak'
        THEN hourly_ridership ELSE 0 END)
        AS offpeak_ridership,
    COUNT(CASE WHEN period_type = 'Peak'
        THEN 1 END) AS peak_hours,
    COUNT(CASE WHEN period_type = 'Off-Peak'
        THEN 1 END) AS offpeak_hours,
    ROUND(AVG(CASE WHEN period_type = 'Peak'
        THEN hourly_ridership END), 2)
        AS avg_hourly_peak_ridership,
    ROUND(AVG(CASE WHEN period_type = 'Off-Peak'
        THEN hourly_ridership END), 2)
        AS avg_hourly_offpeak_ridership
FROM hourly_totals
GROUP BY borough_name
ORDER BY avg_hourly_peak_ridership DESC;


-- Query 10: Weekday Vs. Weekend Ridership
WITH daily_totals AS (
    SELECT
        b.borough_name,
        hr.service_date,
        CASE
            WHEN DAYOFWEEK(hr.service_date) IN (1, 7)
            THEN 'Weekend'
            ELSE 'Weekday'
        END AS day_type,
        SUM(hr.entries_count + hr.exits_count)
            AS daily_ridership
    FROM boroughs b
    JOIN station_complexes sc
        ON b.borough_id = sc.borough_id
    JOIN hourly_ridership hr
        ON sc.complex_id = hr.complex_id
    GROUP BY b.borough_name, hr.service_date
)
SELECT
    borough_name,
    SUM(CASE WHEN day_type = 'Weekday'
        THEN daily_ridership ELSE 0 END)
        AS weekday_ridership,
    SUM(CASE WHEN day_type = 'Weekend'
        THEN daily_ridership ELSE 0 END)
        AS weekend_ridership,
    COUNT(CASE WHEN day_type = 'Weekday'
        THEN 1 END) AS weekday_days,
    COUNT(CASE WHEN day_type = 'Weekend'
        THEN 1 END) AS weekend_days,
    ROUND(AVG(CASE WHEN day_type = 'Weekday'
        THEN daily_ridership END), 2)
        AS avg_daily_weekday_ridership,
    ROUND(AVG(CASE WHEN day_type = 'Weekend'
        THEN daily_ridership END), 2)
        AS avg_daily_weekend_ridership
FROM daily_totals
GROUP BY borough_name
ORDER BY avg_daily_weekday_ridership DESC;


-- Query 11: Save my results as a view 
CREATE OR REPLACE VIEW vw_borough_summary AS
SELECT c.*,
    r.station_count,
    r.total_ridership,
    r.total_ridership / NULLIF(c.connectivity_index, 0)
        AS demand_supply_ratio
FROM vw_borough_connectivity c
JOIN (
    SELECT b.borough_name,
        COUNT(DISTINCT sc.complex_id) AS station_count,
        SUM(hr.entries_count + hr.exits_count) AS total_ridership
    FROM boroughs b
    JOIN station_complexes sc ON b.borough_id = sc.borough_id
    JOIN hourly_ridership hr ON sc.complex_id = hr.complex_id
    GROUP BY b.borough_name
) AS r ON c.borough_name = r.borough_name;

SELECT * FROM vw_borough_summary;


-- Query 12: Final Borough Ranking
SELECT borough_name,
    total_ridership,
    ROUND(connectivity_index, 4) AS connectivity_index,
    ROUND(demand_supply_ratio, 2) AS demand_supply_ratio,
    RANK() OVER (
        ORDER BY demand_supply_ratio DESC
    ) AS mismatch_rank
FROM vw_borough_summary
ORDER BY mismatch_rank;

-- Query 13: Demand Relative to Individual Connectivity Measures 
SELECT borough_name,
    total_ridership,
    ROUND(total_ridership / route_count, 0)
        AS ridership_per_route,
    ROUND(total_ridership / total_stops, 0)
        AS ridership_per_stop,
    ROUND(total_ridership / NULLIF(total_transfers, 0), 0)
        AS ridership_per_transfer
FROM vw_borough_summary;


-- Query 14: Sensitivity Analysis
SELECT borough_name,
    ROUND(connectivity_index, 4) AS original_index,
    ROUND((routes_norm + stops_norm + transfers_norm) / 3, 4)
        AS index_without_hub,
    ROUND(total_ridership / NULLIF(
        (routes_norm + stops_norm + transfers_norm) / 3, 0), 2)
        AS adjusted_demand_supply_ratio
FROM vw_borough_summary
ORDER BY adjusted_demand_supply_ratio DESC;
