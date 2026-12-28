-- =============================================================================
-- Daily SQL Practice — 2026-12-28
-- Topic: Urban Transit Reliability, Headway Regularity & Service Performance
-- Platform: PostgreSQL 15+
-- Run in a disposable database. All entities and events are synthetic.
-- =============================================================================

DROP SCHEMA IF EXISTS transit_practice CASCADE;
CREATE SCHEMA transit_practice;
SET search_path = transit_practice, public;

-- ---------------------------------------------------------------------------
-- Setup: routes, stops, scheduled trips, vehicle runs, AVL observations,
-- passenger counts, incidents and service calendars.
-- ---------------------------------------------------------------------------

CREATE TABLE routes (
    route_id text PRIMARY KEY,
    route_name text NOT NULL,
    mode text NOT NULL CHECK (mode IN ('BUS','TRAM','METRO')),
    service_area text NOT NULL
);

CREATE TABLE stops (
    stop_id text PRIMARY KEY,
    stop_name text NOT NULL,
    zone_id text NOT NULL
);

CREATE TABLE route_stops (
    route_id text NOT NULL REFERENCES routes,
    stop_id text NOT NULL REFERENCES stops,
    stop_sequence integer NOT NULL,
    distance_from_origin_km numeric(8,3) NOT NULL,
    PRIMARY KEY (route_id, stop_sequence),
    UNIQUE (route_id, stop_id)
);

CREATE TABLE scheduled_trips (
    trip_id text PRIMARY KEY,
    service_date date NOT NULL,
    route_id text NOT NULL REFERENCES routes,
    direction smallint NOT NULL CHECK (direction IN (0,1)),
    scheduled_start timestamptz NOT NULL,
    scheduled_end timestamptz NOT NULL,
    vehicle_type text NOT NULL
);

CREATE TABLE vehicle_runs (
    run_event_id bigint PRIMARY KEY,
    trip_id text NOT NULL REFERENCES scheduled_trips,
    revision integer NOT NULL,
    recorded_at timestamptz NOT NULL,
    actual_start timestamptz,
    actual_end timestamptz,
    status text NOT NULL CHECK (status IN ('STARTED','COMPLETED','CANCELLED')),
    is_tombstone boolean NOT NULL DEFAULT false,
    UNIQUE (trip_id, revision)
);

CREATE TABLE avl_observations (
    observation_id bigint PRIMARY KEY,
    trip_id text NOT NULL REFERENCES scheduled_trips,
    stop_id text NOT NULL REFERENCES stops,
    observed_at timestamptz NOT NULL,
    source_version integer NOT NULL,
    latitude numeric(9,6),
    longitude numeric(9,6),
    delay_seconds integer,
    is_tombstone boolean NOT NULL DEFAULT false
);

CREATE TABLE passenger_counts (
    count_id bigint PRIMARY KEY,
    trip_id text NOT NULL REFERENCES scheduled_trips,
    stop_id text NOT NULL REFERENCES stops,
    counted_at timestamptz NOT NULL,
    boardings integer NOT NULL CHECK (boardings >= 0),
    alightings integer NOT NULL CHECK (alightings >= 0)
);

CREATE TABLE service_incidents (
    incident_id text PRIMARY KEY,
    route_id text NOT NULL REFERENCES routes,
    started_at timestamptz NOT NULL,
    resolved_at timestamptz,
    severity text NOT NULL CHECK (severity IN ('LOW','MEDIUM','HIGH','CRITICAL')),
    incident_type text NOT NULL
);

INSERT INTO routes VALUES
 ('R10','Riverside Connector','BUS','NORTH'),
 ('R20','Central Tram','TRAM','CORE'),
 ('R30','Airport Express','BUS','SOUTH');

INSERT INTO stops VALUES
 ('S1','Riverside','Z1'),('S2','Market Street','Z1'),
 ('S3','Central Station','Z2'),('S4','Museum','Z2'),
 ('S5','Airport Terminal','Z3');

INSERT INTO route_stops VALUES
 ('R10','S1',1,0.0),('R10','S2',2,2.4),('R10','S3',3,5.1),
 ('R20','S2',1,0.0),('R20','S3',2,1.8),('R20','S4',3,3.2),
 ('R30','S3',1,0.0),('R30','S4',2,4.5),('R30','S5',3,18.0);

INSERT INTO scheduled_trips VALUES
 ('T100','2026-12-28','R10',0,'2026-12-28 07:00+05:30','2026-12-28 07:35+05:30','DIESEL'),
 ('T101','2026-12-28','R10',0,'2026-12-28 07:10+05:30','2026-12-28 07:45+05:30','ELECTRIC'),
 ('T102','2026-12-28','R10',0,'2026-12-28 07:20+05:30','2026-12-28 07:55+05:30','ELECTRIC'),
 ('T200','2026-12-28','R20',0,'2026-12-28 07:05+05:30','2026-12-28 07:30+05:30','TRAM'),
 ('T201','2026-12-28','R20',0,'2026-12-28 07:15+05:30','2026-12-28 07:40+05:30','TRAM'),
 ('T300','2026-12-28','R30',0,'2026-12-28 08:00+05:30','2026-12-28 08:45+05:30','DIESEL'),
 ('T301','2026-12-28','R30',0,'2026-12-28 08:20+05:30','2026-12-28 09:05+05:30','ELECTRIC'),
 ('T302','2026-12-28','R30',0,'2026-12-28 08:40+05:30','2026-12-28 09:25+05:30','ELECTRIC');

INSERT INTO vehicle_runs VALUES
 (1,'T100',1,'2026-12-28 07:02+05:30','2026-12-28 07:03+05:30','2026-12-28 07:39+05:30','COMPLETED',false),
 (2,'T101',1,'2026-12-28 07:13+05:30','2026-12-28 07:16+05:30','2026-12-28 07:51+05:30','COMPLETED',false),
 (3,'T101',2,'2026-12-28 07:18+05:30','2026-12-28 07:17+05:30','2026-12-28 07:48+05:30','COMPLETED',false),
 (4,'T102',1,'2026-12-28 07:25+05:30',NULL,NULL,'CANCELLED',false),
 (5,'T200',1,'2026-12-28 07:06+05:30','2026-12-28 07:06+05:30','2026-12-28 07:32+05:30','COMPLETED',false),
 (6,'T201',1,'2026-12-28 07:17+05:30','2026-12-28 07:20+05:30','2026-12-28 07:46+05:30','COMPLETED',false),
 (7,'T300',1,'2026-12-28 08:04+05:30','2026-12-28 08:07+05:30','2026-12-28 08:59+05:30','COMPLETED',false),
 (8,'T301',1,'2026-12-28 08:24+05:30','2026-12-28 08:28+05:30','2026-12-28 09:14+05:30','COMPLETED',false),
 (9,'T302',1,'2026-12-28 08:43+05:30','2026-12-28 08:44+05:30','2026-12-28 09:31+05:30','COMPLETED',false);

INSERT INTO avl_observations VALUES
 (1001,'T100','S1','2026-12-28 07:03+05:30',1,19.1000,72.8500,180,false),
 (1002,'T100','S2','2026-12-28 07:13+05:30',1,19.1100,72.8600,240,false),
 (1003,'T100','S3','2026-12-28 07:24+05:30',1,19.1200,72.8700,300,false),
 (1004,'T101','S1','2026-12-28 07:17+05:30',1,19.1000,72.8500,420,false),
 (1005,'T101','S1','2026-12-28 07:17+05:30',2,19.1000,72.8500,360,false),
 (1006,'T101','S2','2026-12-28 07:29+05:30',1,19.1100,72.8600,480,false),
 (1007,'T101','S2','2026-12-28 07:29+05:30',3,NULL,NULL,NULL,true),
 (1008,'T200','S2','2026-12-28 07:06+05:30',1,19.1100,72.8600,60,false),
 (1009,'T200','S3','2026-12-28 07:16+05:30',1,19.1200,72.8700,120,false),
 (1010,'T201','S2','2026-12-28 07:20+05:30',1,19.1100,72.8600,300,false),
 (1011,'T201','S3','2026-12-28 07:31+05:30',1,19.1200,72.8700,360,false),
 (1012,'T300','S3','2026-12-28 08:07+05:30',1,19.1200,72.8700,420,false),
 (1013,'T300','S5','2026-12-28 08:51+05:30',1,19.2000,72.9000,840,false),
 (1014,'T301','S3','2026-12-28 08:28+05:30',1,19.1200,72.8700,480,false),
 (1015,'T301','S5','2026-12-28 09:08+05:30',1,19.2000,72.9000,780,false),
 (1016,'T302','S3','2026-12-28 08:44+05:30',1,19.1200,72.8700,240,false),
 (1017,'T302','S5','2026-12-28 09:23+05:30',1,19.2000,72.9000,660,false);

INSERT INTO passenger_counts VALUES
 (1,'T100','S1','2026-12-28 07:03+05:30',18,0),
 (2,'T100','S2','2026-12-28 07:13+05:30',9,4),
 (3,'T100','S3','2026-12-28 07:24+05:30',5,12),
 (4,'T101','S1','2026-12-28 07:17+05:30',22,0),
 (5,'T101','S2','2026-12-28 07:29+05:30',11,6),
 (6,'T200','S2','2026-12-28 07:06+05:30',14,0),
 (7,'T200','S3','2026-12-28 07:16+05:30',7,9),
 (8,'T201','S2','2026-12-28 07:20+05:30',17,0),
 (9,'T201','S3','2026-12-28 07:31+05:30',6,11),
 (10,'T300','S3','2026-12-28 08:07+05:30',30,0),
 (11,'T300','S5','2026-12-28 08:51+05:30',0,25),
 (12,'T301','S3','2026-12-28 08:28+05:30',34,0),
 (13,'T301','S5','2026-12-28 09:08+05:30',0,29),
 (14,'T302','S3','2026-12-28 08:44+05:30',28,0),
 (15,'T302','S5','2026-12-28 09:23+05:30',0,24);

INSERT INTO service_incidents VALUES
 ('I1','R10','2026-12-28 07:08+05:30','2026-12-28 07:26+05:30','HIGH','ROAD_CONGESTION'),
 ('I2','R30','2026-12-28 08:10+05:30','2026-12-28 08:42+05:30','MEDIUM','SIGNAL_FAULT'),
 ('I3','R20','2026-12-28 07:12+05:30',NULL,'LOW','CROWDING');

-- =============================================================================
-- PROBLEMS & OPTIMIZED REFERENCE SOLUTIONS
-- =============================================================================

-- Q1. Canonicalize vehicle-run revisions and identify cancelled trips.
-- Optimization: rank only events for the service date, then remove winning
-- tombstones/statuses. A composite index supports the partition/order keys.
WITH ranked AS (
    SELECT vr.*,
           ROW_NUMBER() OVER (
             PARTITION BY trip_id
             ORDER BY revision DESC, recorded_at DESC, run_event_id DESC
           ) AS rn
    FROM vehicle_runs vr
    JOIN scheduled_trips st USING (trip_id)
    WHERE st.service_date = DATE '2026-12-28'
)
SELECT trip_id, status, actual_start, actual_end
FROM ranked
WHERE rn = 1 AND NOT is_tombstone
ORDER BY trip_id;
-- Expected: T102 is CANCELLED; T101 uses revision 2.

-- Q2. Calculate on-time start performance by route (within 5 minutes).
-- Optimization: aggregate after canonicalization, preventing revision fanout.
WITH ranked AS (
    SELECT vr.*,
           ROW_NUMBER() OVER (
             PARTITION BY trip_id
             ORDER BY revision DESC, recorded_at DESC, run_event_id DESC
           ) rn
    FROM vehicle_runs vr
),
latest AS (
    SELECT r.trip_id, r.status, r.actual_start, st.route_id, st.scheduled_start
    FROM ranked r
    JOIN scheduled_trips st USING (trip_id)
    WHERE r.rn = 1 AND NOT r.is_tombstone
)
SELECT route_id,
       COUNT(*) FILTER (WHERE status = 'COMPLETED') AS completed_trips,
       COUNT(*) FILTER (
         WHERE status = 'COMPLETED'
           AND actual_start <= scheduled_start + INTERVAL '5 minutes'
       ) AS on_time_starts,
       ROUND(100.0 * COUNT(*) FILTER (
         WHERE status = 'COMPLETED'
           AND actual_start <= scheduled_start + INTERVAL '5 minutes'
       ) / NULLIF(COUNT(*) FILTER (WHERE status = 'COMPLETED'),0),2)
         AS on_time_pct
FROM latest
GROUP BY route_id
ORDER BY route_id;
-- Optimization: FILTER aggregates compute multiple KPIs in one grouped scan.

-- Q3. Detect irregular headways at a route's first stop.
-- Problem: flag gaps above 1.5 times the planned 10-minute headway.
-- Optimization: use LAG once over the small, route/date-filtered trip set.
WITH starts AS (
    SELECT st.route_id, st.trip_id, vr.actual_start,
           LAG(vr.actual_start) OVER (
             PARTITION BY st.route_id, st.direction
             ORDER BY vr.actual_start
           ) AS previous_start
    FROM scheduled_trips st
    JOIN LATERAL (
        SELECT v.actual_start
        FROM vehicle_runs v
        WHERE v.trip_id = st.trip_id
          AND v.status = 'COMPLETED'
          AND NOT v.is_tombstone
        ORDER BY v.revision DESC, v.recorded_at DESC
        LIMIT 1
    ) vr ON true
    WHERE st.service_date = DATE '2026-12-28'
)
SELECT route_id, trip_id, actual_start, previous_start,
       ROUND(EXTRACT(EPOCH FROM (actual_start-previous_start))/60.0,2)
         AS headway_minutes
FROM starts
WHERE previous_start IS NOT NULL
  AND actual_start - previous_start > INTERVAL '15 minutes'
ORDER BY route_id, actual_start;
-- Performance note: LATERAL LIMIT 1 benefits from (trip_id, revision DESC).

-- Q4. Canonicalize AVL observations, respecting corrections and tombstones.
-- Optimization: rank by natural event key and source version; filter the
-- winning tombstone only after ranking so older values do not reappear.
WITH ranked AS (
    SELECT a.*,
           ROW_NUMBER() OVER (
             PARTITION BY trip_id, stop_id, observed_at
             ORDER BY source_version DESC, observation_id DESC
           ) rn
    FROM avl_observations a
    WHERE observed_at >= TIMESTAMPTZ '2026-12-28 00:00:00+05:30'
      AND observed_at <  TIMESTAMPTZ '2026-12-29 00:00:00+05:30'
)
SELECT trip_id, stop_id, observed_at, delay_seconds
FROM ranked
WHERE rn = 1 AND NOT is_tombstone
ORDER BY trip_id, observed_at;
-- Expected: T101/S2 at 07:29 is absent because version 3 is a tombstone.

-- Q5. Compute passenger load progression per trip and identify peak load.
-- Optimization: aggregate boarding/alighting at trip-stop grain before joining
-- the ordered route sequence; window SUM avoids correlated running totals.
WITH stop_flow AS (
    SELECT trip_id, stop_id,
           SUM(boardings) AS boardings,
           SUM(alightings) AS alightings
    FROM passenger_counts
    GROUP BY trip_id, stop_id
),
ordered AS (
    SELECT sf.trip_id, rs.route_id, rs.stop_sequence, sf.stop_id,
           sf.boardings, sf.alightings,
           SUM(sf.boardings-sf.alightings) OVER (
             PARTITION BY sf.trip_id ORDER BY rs.stop_sequence
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS estimated_load
    FROM stop_flow sf
    JOIN route_stops rs ON rs.stop_id = sf.stop_id
    JOIN scheduled_trips st
      ON st.trip_id = sf.trip_id AND st.route_id = rs.route_id
)
SELECT trip_id, route_id, MAX(estimated_load) AS peak_load
FROM ordered
GROUP BY trip_id, route_id
ORDER BY route_id, trip_id;
-- Performance note: validate count completeness and negative load anomalies
-- before treating estimated_load as an operational passenger count.

-- Q6. Rank routes by passenger-weighted delay using canonical AVL data.
-- Optimization: aggregate passenger counts separately to trip grain, then
-- join one row per trip; this prevents stop-level fanout.
WITH ranked AS (
    SELECT a.*,
           ROW_NUMBER() OVER (
             PARTITION BY trip_id, stop_id, observed_at
             ORDER BY source_version DESC, observation_id DESC
           ) rn
    FROM avl_observations a
),
delay_by_trip AS (
    SELECT trip_id, AVG(delay_seconds) AS avg_delay_seconds
    FROM ranked
    WHERE rn=1 AND NOT is_tombstone AND delay_seconds IS NOT NULL
    GROUP BY trip_id
),
pax_by_trip AS (
    SELECT trip_id, SUM(boardings) AS boardings
    FROM passenger_counts
    GROUP BY trip_id
)
SELECT st.route_id,
       ROUND(SUM(d.avg_delay_seconds*p.boardings)
             / NULLIF(SUM(p.boardings),0),2) AS passenger_weighted_delay_sec
FROM delay_by_trip d
JOIN pax_by_trip p USING (trip_id)
JOIN scheduled_trips st USING (trip_id)
WHERE st.service_date = DATE '2026-12-28'
GROUP BY st.route_id
ORDER BY passenger_weighted_delay_sec DESC;
-- Optimization: each fact source is reduced to trip grain before joining.

-- Q7. Measure incident exposure: minutes of service overlapping incidents.
-- Optimization: use range overlap predicates and aggregate per route; avoid
-- joining every AVL ping to incidents, which would multiply exposure.
WITH trip_windows AS (
    SELECT st.route_id, st.trip_id, vr.actual_start, vr.actual_end
    FROM scheduled_trips st
    JOIN LATERAL (
        SELECT actual_start, actual_end
        FROM vehicle_runs v
        WHERE v.trip_id=st.trip_id AND v.status='COMPLETED'
          AND NOT v.is_tombstone
        ORDER BY revision DESC, recorded_at DESC LIMIT 1
    ) vr ON true
    WHERE st.service_date=DATE '2026-12-28'
)
SELECT tw.route_id, COUNT(DISTINCT si.incident_id) AS overlapping_incidents,
       SUM(EXTRACT(EPOCH FROM (
         LEAST(tw.actual_end, COALESCE(si.resolved_at,tw.actual_end))
         - GREATEST(tw.actual_start,si.started_at)
       ))/60.0) AS overlap_trip_minutes
FROM trip_windows tw
JOIN service_incidents si
  ON si.route_id=tw.route_id
 AND si.started_at < tw.actual_end
 AND COALESCE(si.resolved_at,tw.actual_end) > tw.actual_start
GROUP BY tw.route_id
ORDER BY tw.route_id;
-- Performance note: for large incident histories, store generated tstzrange
-- values and use GiST indexes for range-overlap searches.

-- Q8. Find stop-level dwell/observation gaps and missing AVL coverage.
-- Optimization: derive expected route stops first, then anti-join observed
-- stop events; NOT EXISTS avoids materializing a wide outer join.
WITH expected AS (
    SELECT st.trip_id, rs.stop_id, rs.stop_sequence
    FROM scheduled_trips st
    JOIN route_stops rs ON rs.route_id=st.route_id
    WHERE st.service_date=DATE '2026-12-28'
),
canonical AS (
    SELECT a.trip_id, a.stop_id, a.observed_at,
           ROW_NUMBER() OVER (
             PARTITION BY trip_id,stop_id,observed_at
             ORDER BY source_version DESC,observation_id DESC
           ) rn,
           a.is_tombstone
    FROM avl_observations a
)
SELECT e.trip_id, e.stop_id, e.stop_sequence
FROM expected e
WHERE NOT EXISTS (
    SELECT 1 FROM canonical c
    WHERE c.trip_id=e.trip_id AND c.stop_id=e.stop_id
      AND c.rn=1 AND NOT c.is_tombstone
)
ORDER BY e.trip_id,e.stop_sequence;
-- Caveat: this is a simple coverage screen; production systems should apply
-- a time tolerance and stop-level arrival/departure event definitions.

-- Q9. Produce route-level service reliability with cancellation and delay KPIs.
-- Optimization: canonicalize run revisions once and aggregate route-level
-- measures in one pass; COALESCE prevents null metrics for empty categories.
WITH ranked AS (
    SELECT v.*,
           ROW_NUMBER() OVER (
             PARTITION BY trip_id ORDER BY revision DESC,recorded_at DESC
           ) rn
    FROM vehicle_runs v
),
run_kpis AS (
    SELECT st.route_id, COUNT(*) AS scheduled,
           COUNT(*) FILTER (WHERE r.status='CANCELLED') AS cancelled,
           COUNT(*) FILTER (WHERE r.status='COMPLETED') AS operated,
           AVG(EXTRACT(EPOCH FROM (r.actual_start-st.scheduled_start)))
             FILTER (WHERE r.status='COMPLETED') AS avg_start_delay_sec
    FROM scheduled_trips st
    LEFT JOIN ranked r ON r.trip_id=st.trip_id AND r.rn=1
                       AND NOT r.is_tombstone
    WHERE st.service_date=DATE '2026-12-28'
    GROUP BY st.route_id
)
SELECT route_id, scheduled, operated, cancelled,
       ROUND(100.0*cancelled/NULLIF(scheduled,0),2) AS cancellation_pct,
       ROUND(avg_start_delay_sec,2) AS avg_start_delay_sec
FROM run_kpis
ORDER BY route_id;
-- Optimization: conditional aggregates avoid multiple scans of vehicle_runs.

-- Q10. Build a prioritized operational exception queue.
-- Optimization: normalize exceptions with UNION ALL (no duplicate-elimination
-- sort), then apply one final deterministic sort for dispatch consumption.
WITH cancelled AS (
    SELECT st.route_id, st.trip_id
    FROM scheduled_trips st
    JOIN LATERAL (
        SELECT status, is_tombstone
        FROM vehicle_runs v
        WHERE v.trip_id=st.trip_id
        ORDER BY revision DESC,recorded_at DESC LIMIT 1
    ) r ON true
    WHERE st.service_date=DATE '2026-12-28'
      AND r.status='CANCELLED' AND NOT r.is_tombstone
),
late AS (
    SELECT st.route_id, st.trip_id,
           EXTRACT(EPOCH FROM (v.actual_start-st.scheduled_start))::integer
             AS delay_seconds
    FROM scheduled_trips st
    JOIN LATERAL (
        SELECT actual_start,status,is_tombstone
        FROM vehicle_runs v WHERE v.trip_id=st.trip_id
        ORDER BY revision DESC,recorded_at DESC LIMIT 1
    ) v ON true
    WHERE st.service_date=DATE '2026-12-28'
      AND v.status='COMPLETED' AND NOT v.is_tombstone
      AND v.actual_start > st.scheduled_start + INTERVAL '5 minutes'
),
exceptions AS (
    SELECT route_id,trip_id,'CANCELLED_TRIP'::text AS exception_type,
           1 AS priority, NULL::integer AS metric_value
    FROM cancelled
    UNION ALL
    SELECT route_id,trip_id,'LATE_START',2,delay_seconds
    FROM late
)
SELECT route_id,trip_id,exception_type,priority,metric_value
FROM exceptions
ORDER BY priority,metric_value DESC NULLS LAST,route_id,trip_id;
-- Optimization: UNION ALL preserves source rows without a DISTINCT sort.
-- In production, persist a refreshed canonical-run staging relation if the
-- same revision logic powers many reports.

-- ---------------------------------------------------------------------------
-- Indexing & operational performance lab
-- Apply selectively after inspecting workload selectivity and write overhead.
-- ---------------------------------------------------------------------------
CREATE INDEX vehicle_runs_latest_idx
    ON vehicle_runs (trip_id, revision DESC, recorded_at DESC, run_event_id DESC)
    INCLUDE (status, actual_start, actual_end, is_tombstone);

CREATE INDEX avl_event_version_idx
    ON avl_observations (trip_id, stop_id, observed_at, source_version DESC)
    INCLUDE (delay_seconds, is_tombstone);

CREATE INDEX scheduled_service_route_idx
    ON scheduled_trips (service_date, route_id, direction, scheduled_start)
    INCLUDE (scheduled_end, vehicle_type);

CREATE INDEX passenger_trip_stop_idx
    ON passenger_counts (trip_id, stop_id)
    INCLUDE (boardings, alightings);

CREATE INDEX incidents_route_start_idx
    ON service_incidents (route_id, started_at)
    INCLUDE (resolved_at, severity, incident_type);

ANALYZE vehicle_runs;
ANALYZE avl_observations;
ANALYZE scheduled_trips;
ANALYZE passenger_counts;
ANALYZE service_incidents;

-- Benchmark representative queries before/after indexes:
-- EXPLAIN (ANALYZE, BUFFERS, VERBOSE) <query>;
--
-- Performance notes:
-- 1. Keep service_date and timestamp predicates sargable; avoid wrapping
--    indexed columns in DATE(), timezone conversion or COALESCE in filters.
-- 2. Revision-aware canonicalization must rank tombstones before filtering
--    them, otherwise an older event can incorrectly reappear.
-- 3. Pre-aggregate passenger counts before joining to trip/stop telemetry to
--    protect measures from many-to-many join fanout.
-- 4. For large AVL history, partition by observation month and retain a
--    bounded hot-data window; create matching indexes on each partition.
-- 5. Use extended statistics when route/date distributions are correlated;
--    refresh ANALYZE after major backfills.
-- 6. Compare actual versus estimated rows, buffer hits/reads, sort spills and
--    nested-loop iteration counts. Do not add indexes without plan evidence.
-- 7. For PostgreSQL 19, evaluate release-specific planner and maintenance
--    improvements only after workload testing; do not assume a new major
--    version removes the need for statistics, indexing or query design.
--
-- Suggested validation: verify T101 uses run revision 2, T102 is cancelled,
-- the tombstoned T101/S2 AVL point is absent, and route totals reconcile to
-- the scheduled-trip and passenger-count source grains.
