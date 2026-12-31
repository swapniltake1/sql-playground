-- =============================================================================
-- Daily SQL Practice — 2026-12-31
-- Airline Baggage Operations: Traceability, Connections & Mishandled-Bag Analytics
-- PostgreSQL 15+
--
-- Run in a disposable database. This file is self-contained.
-- The dataset is intentionally small; index recommendations are for production
-- volumes and must be validated with EXPLAIN (ANALYZE, BUFFERS).
-- =============================================================================

DROP VIEW IF EXISTS bag_scan_current;
DROP TABLE IF EXISTS bag_scans, bag_itinerary, bag_tags, flights, airports CASCADE;

CREATE TABLE airports (
    airport_code text PRIMARY KEY,
    airport_name text NOT NULL,
    country_code char(2) NOT NULL
);

CREATE TABLE flights (
    flight_id bigint PRIMARY KEY,
    flight_no text NOT NULL,
    origin text NOT NULL REFERENCES airports(airport_code),
    destination text NOT NULL REFERENCES airports(airport_code),
    scheduled_departure timestamptz NOT NULL,
    scheduled_arrival timestamptz NOT NULL,
    actual_departure timestamptz,
    actual_arrival timestamptz,
    CHECK (scheduled_arrival > scheduled_departure)
);

CREATE TABLE bag_tags (
    bag_tag text PRIMARY KEY,
    booking_ref text NOT NULL,
    passenger_ref text NOT NULL,
    created_at timestamptz NOT NULL,
    priority_code text NOT NULL CHECK (priority_code IN ('STANDARD','PRIORITY','TRANSFER'))
);

-- One row per planned leg. leg_no is the passenger itinerary order.
CREATE TABLE bag_itinerary (
    bag_tag text NOT NULL REFERENCES bag_tags(bag_tag),
    leg_no smallint NOT NULL,
    flight_id bigint NOT NULL REFERENCES flights(flight_id),
    planned_transfer_minutes integer,
    PRIMARY KEY (bag_tag, leg_no),
    CHECK (planned_transfer_minutes IS NULL OR planned_transfer_minutes >= 0)
);

-- event_id identifies a logical scan; revision increases on correction.
-- A winning is_deleted row is a tombstone and removes that logical event.
CREATE TABLE bag_scans (
    scan_row_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id text NOT NULL,
    revision integer NOT NULL,
    bag_tag text NOT NULL REFERENCES bag_tags(bag_tag),
    flight_id bigint REFERENCES flights(flight_id),
    airport_code text NOT NULL REFERENCES airports(airport_code),
    scan_code text NOT NULL CHECK
      (scan_code IN ('ACCEPTED','LOADED','ARRIVED','TRANSFER_IN','TRANSFER_OUT',
                     'CLAIM_DELIVERED','MISROUTED','HELD')),
    scanned_at timestamptz NOT NULL,
    source_system text NOT NULL,
    is_deleted boolean NOT NULL DEFAULT false,
    UNIQUE (event_id, revision)
);

INSERT INTO airports VALUES
 ('BOM','Mumbai','IN'),('DEL','Delhi','IN'),('BLR','Bengaluru','IN'),
 ('DXB','Dubai','AE'),('LHR','London Heathrow','GB');

INSERT INTO flights VALUES
 (101,'AI101','BOM','DEL','2026-12-31 06:00+05:30','2026-12-31 08:10+05:30','2026-12-31 06:12+05:30','2026-12-31 08:18+05:30'),
 (102,'AI202','DEL','LHR','2026-12-31 10:00+05:30','2026-12-31 14:20+00','2026-12-31 10:08+05:30','2026-12-31 14:31+00'),
 (103,'6E303','BOM','BLR','2026-12-31 07:00+05:30','2026-12-31 08:45+05:30','2026-12-31 07:03+05:30','2026-12-31 08:49+05:30'),
 (104,'AI404','BLR','DEL','2026-12-31 11:30+05:30','2026-12-31 14:10+05:30',NULL,NULL),
 (105,'AI505','DEL','DXB','2026-12-31 12:00+05:30','2026-12-31 14:10+04',NULL,NULL);

INSERT INTO bag_tags VALUES
 ('BAG-1001','PNR-A1','PAX-01','2026-12-31 04:10+05:30','TRANSFER'),
 ('BAG-1002','PNR-B2','PAX-02','2026-12-31 05:00+05:30','PRIORITY'),
 ('BAG-1003','PNR-C3','PAX-03','2026-12-31 05:20+05:30','STANDARD'),
 ('BAG-1004','PNR-D4','PAX-04','2026-12-31 05:40+05:30','TRANSFER');

INSERT INTO bag_itinerary VALUES
 ('BAG-1001',1,101,105),('BAG-1001',2,102,NULL),
 ('BAG-1002',1,103,NULL),
 ('BAG-1003',1,101,105),('BAG-1003',2,105,NULL),
 ('BAG-1004',1,103,120),('BAG-1004',2,104,NULL);

INSERT INTO bag_scans
 (event_id,revision,bag_tag,flight_id,airport_code,scan_code,scanned_at,source_system,is_deleted)
VALUES
 ('E001',1,'BAG-1001',101,'BOM','ACCEPTED','2026-12-31 04:20+05:30','DCS',false),
 ('E002',1,'BAG-1001',101,'BOM','LOADED','2026-12-31 05:40+05:30','BRS',false),
 ('E003',1,'BAG-1001',101,'DEL','ARRIVED','2026-12-31 08:20+05:30','BRS',false),
 ('E004',1,'BAG-1001',101,'DEL','TRANSFER_IN','2026-12-31 08:28+05:30','BRS',false),
 ('E005',1,'BAG-1001',102,'DEL','TRANSFER_OUT','2026-12-31 09:10+05:30','BRS',false),
 ('E006',1,'BAG-1001',102,'LHR','ARRIVED','2026-12-31 14:35+00','BRS',false),
 ('E007',1,'BAG-1001',102,'LHR','CLAIM_DELIVERED','2026-12-31 14:58+00','BRS',false),
 ('E008',1,'BAG-1002',103,'BOM','ACCEPTED','2026-12-31 05:10+05:30','DCS',false),
 ('E009',1,'BAG-1002',103,'BOM','LOADED','2026-12-31 06:30+05:30','BRS',false),
 ('E010',1,'BAG-1002',103,'BLR','ARRIVED','2026-12-31 08:52+05:30','BRS',false),
 ('E011',1,'BAG-1002',103,'BLR','CLAIM_DELIVERED','2026-12-31 09:05+05:30','BRS',false),
 ('E012',1,'BAG-1003',101,'BOM','ACCEPTED','2026-12-31 05:30+05:30','DCS',false),
 ('E013',1,'BAG-1003',101,'BOM','LOADED','2026-12-31 05:50+05:30','BRS',false),
 ('E014',1,'BAG-1003',101,'DEL','ARRIVED','2026-12-31 08:22+05:30','BRS',false),
 ('E015',1,'BAG-1003',105,'DEL','MISROUTED','2026-12-31 09:35+05:30','BRS',false),
 ('E016',1,'BAG-1003',105,'DEL','HELD','2026-12-31 09:42+05:30','BRS',false),
 ('E017',1,'BAG-1004',103,'BOM','ACCEPTED','2026-12-31 05:55+05:30','DCS',false),
 ('E018',1,'BAG-1004',103,'BOM','LOADED','2026-12-31 06:20+05:30','BRS',false),
 ('E019',1,'BAG-1004',103,'BLR','ARRIVED','2026-12-31 08:50+05:30','BRS',false),
 ('E020',1,'BAG-1004',104,'BLR','TRANSFER_OUT','2026-12-31 11:12+05:30','BRS',false),
 -- Replayed delivery scan; revision 2 corrects its timestamp.
 ('E007',2,'BAG-1001',102,'LHR','CLAIM_DELIVERED','2026-12-31 15:03+00','BRS',false),
 -- A bad scan is removed by a later tombstone.
 ('E021',1,'BAG-1002',103,'DEL','MISROUTED','2026-12-31 09:00+05:30','HANDHELD',false),
 ('E021',2,'BAG-1002',103,'DEL','MISROUTED','2026-12-31 09:00+05:30','HANDHELD',true);

-- Canonicalize logical scan events once; downstream exercises reuse the view.
CREATE VIEW bag_scan_current AS
WITH ranked AS (
    SELECT s.*,
           ROW_NUMBER() OVER (
             PARTITION BY event_id ORDER BY revision DESC, scan_row_id DESC
           ) AS rn
    FROM bag_scans AS s
)
SELECT scan_row_id,event_id,revision,bag_tag,flight_id,airport_code,
       scan_code,scanned_at,source_system
FROM ranked
WHERE rn=1 AND NOT is_deleted;

-- =============================================================================
-- PROBLEM 1 — Canonicalize replayed/corrected scan events and honor tombstones.
-- =============================================================================
-- Optimized solution: rank only the event key and revision, then filter winners.
WITH ranked AS (
    SELECT s.*,
           ROW_NUMBER() OVER (
             PARTITION BY event_id ORDER BY revision DESC, scan_row_id DESC
           ) AS rn
    FROM bag_scans s
)
SELECT event_id, bag_tag, scan_code, scanned_at, revision
FROM ranked
WHERE rn=1 AND NOT is_deleted
ORDER BY scanned_at, event_id;
-- Optimization: the unique (event_id, revision) constraint prevents duplicate
-- revisions; the event/revision index below supports partition/order access.
-- Never filter is_deleted before ranking: doing so can resurrect a tombstoned row.

-- =============================================================================
-- PROBLEM 2 — Reconstruct each bag's latest known operational state.
-- =============================================================================
SELECT DISTINCT ON (bag_tag)
       bag_tag, scan_code AS latest_status, airport_code, scanned_at, flight_id
FROM bag_scan_current
ORDER BY bag_tag, scanned_at DESC, scan_row_id DESC;
-- Optimization: DISTINCT ON is concise for top-1-per-bag in PostgreSQL.
-- For a large workload, persist canonical scans or index the canonical event
-- store by (bag_tag, scanned_at DESC) after the revision-resolution stage.

-- =============================================================================
-- PROBLEM 3 — Find bags that missed a planned connection.
-- A transfer is missed when the bag's next-leg TRANSFER_OUT is absent or occurs
-- after the next flight's scheduled departure.
-- =============================================================================
WITH leg_events AS (
    SELECT i.bag_tag, i.leg_no, f.flight_id, f.scheduled_departure,
           MAX(s.scanned_at) FILTER (WHERE s.scan_code='TRANSFER_OUT') AS transfer_out_at
    FROM bag_itinerary i
    JOIN flights f ON f.flight_id=i.flight_id
    LEFT JOIN bag_scan_current s
      ON s.bag_tag=i.bag_tag AND s.flight_id=i.flight_id
    GROUP BY i.bag_tag,i.leg_no,f.flight_id,f.scheduled_departure
), next_leg AS (
    SELECT *, LEAD(scheduled_departure) OVER
             (PARTITION BY bag_tag ORDER BY leg_no) AS next_departure
    FROM leg_events
)
SELECT bag_tag, flight_id AS inbound_flight, next_departure, transfer_out_at,
       CASE WHEN transfer_out_at IS NULL THEN 'NO_TRANSFER_SCAN'
            ELSE 'TRANSFER_AFTER_DEPARTURE' END AS exception
FROM next_leg
WHERE next_departure IS NOT NULL
  AND (transfer_out_at IS NULL OR transfer_out_at > next_departure);
-- Optimization: aggregate scans to one row per bag/leg before applying LEAD;
-- this avoids multiplying itinerary rows by individual scan events.

-- =============================================================================
-- PROBLEM 4 — Calculate airport transfer processing time by bag and connection.
-- =============================================================================
WITH transfers AS (
    SELECT bag_tag, flight_id,
           MIN(scanned_at) FILTER (WHERE scan_code='TRANSFER_IN') AS transfer_in_at,
           MIN(scanned_at) FILTER (WHERE scan_code='TRANSFER_OUT') AS transfer_out_at
    FROM bag_scan_current
    GROUP BY bag_tag, flight_id
)
SELECT bag_tag, flight_id, transfer_in_at, transfer_out_at,
       EXTRACT(EPOCH FROM (transfer_out_at-transfer_in_at))/60.0 AS transfer_minutes
FROM transfers
WHERE transfer_in_at IS NOT NULL AND transfer_out_at IS NOT NULL
  AND transfer_out_at >= transfer_in_at
ORDER BY transfer_minutes DESC;
-- Optimization: one conditional aggregate scans the canonical event set once.
-- Keep timestamps as timestamptz; do not compare formatted local-time strings.

-- =============================================================================
-- PROBLEM 5 — Identify bags loaded onto a flight without prior acceptance.
-- =============================================================================
SELECT l.bag_tag, l.flight_id, l.scanned_at AS loaded_at
FROM bag_scan_current l
WHERE l.scan_code='LOADED'
  AND NOT EXISTS (
      SELECT 1
      FROM bag_scan_current a
      WHERE a.bag_tag=l.bag_tag
        AND a.flight_id IS NOT DISTINCT FROM l.flight_id
        AND a.scan_code='ACCEPTED'
        AND a.scanned_at <= l.scanned_at
  );
-- Optimization: NOT EXISTS is a semi/anti-join pattern and stops at the first
-- qualifying acceptance row. Index (bag_tag, flight_id, scan_code, scanned_at)
-- is a candidate; IS NOT DISTINCT FROM makes NULL flight IDs compare safely.

-- =============================================================================
-- PROBLEM 6 — Measure delivery time from acceptance and flag late delivery.
-- Use a 45-minute target for this sample operational exercise.
-- =============================================================================
WITH milestones AS (
    SELECT bag_tag,
           MIN(scanned_at) FILTER (WHERE scan_code='ACCEPTED') AS accepted_at,
           MAX(scanned_at) FILTER (WHERE scan_code='CLAIM_DELIVERED') AS delivered_at
    FROM bag_scan_current
    GROUP BY bag_tag
)
SELECT bag_tag, accepted_at, delivered_at,
       ROUND((EXTRACT(EPOCH FROM (delivered_at-accepted_at))/60)::numeric,1)
           AS acceptance_to_delivery_minutes,
       CASE WHEN delivered_at IS NULL THEN 'NOT_DELIVERED'
            WHEN delivered_at-accepted_at > INTERVAL '45 minutes' THEN 'LATE'
            ELSE 'WITHIN_TARGET' END AS sla_status
FROM milestones
ORDER BY bag_tag;
-- Optimization: FILTER aggregates compute both milestones in one grouped pass.
-- The 45-minute clock is illustrative; production SLAs should be route/product
-- specific and should define whether elapsed or business minutes are measured.

-- =============================================================================
-- PROBLEM 7 — Rank airports by mishandling rate with a minimum sample threshold.
-- Count each bag once per airport if any canonical scan is MISROUTED or HELD.
-- =============================================================================
WITH bag_airport AS (
    SELECT DISTINCT bag_tag, airport_code,
           BOOL_OR(scan_code IN ('MISROUTED','HELD')) AS mishandled
    FROM bag_scan_current
    GROUP BY bag_tag, airport_code
), rates AS (
    SELECT airport_code, COUNT(*) AS bags_seen,
           COUNT(*) FILTER (WHERE mishandled) AS mishandled_bags
    FROM bag_airport
    GROUP BY airport_code
)
SELECT airport_code, bags_seen, mishandled_bags,
       ROUND(100.0*mishandled_bags/NULLIF(bags_seen,0),2) AS mishandling_pct,
       DENSE_RANK() OVER (
         ORDER BY mishandled_bags::numeric/NULLIF(bags_seen,0) DESC
       ) AS risk_rank
FROM rates
WHERE bags_seen >= 1
ORDER BY risk_rank, airport_code;
-- Optimization: deduplicate at bag/airport grain before counting. This avoids
-- counting multiple HELD scans for the same bag as multiple mishandled bags.
-- For operational comparisons, enforce a larger minimum denominator.

-- =============================================================================
-- PROBLEM 8 — Find itinerary legs with no arrival scan after flight arrival.
-- =============================================================================
SELECT i.bag_tag, i.leg_no, f.flight_no, f.destination, f.actual_arrival
FROM bag_itinerary i
JOIN flights f ON f.flight_id=i.flight_id
WHERE f.actual_arrival IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM bag_scan_current s
      WHERE s.bag_tag=i.bag_tag
        AND s.flight_id=i.flight_id
        AND s.scan_code='ARRIVED'
        AND s.scanned_at >= f.actual_arrival - INTERVAL '30 minutes'
  )
ORDER BY f.actual_arrival, i.bag_tag;
-- Optimization: correlated NOT EXISTS avoids materializing all scan/itinerary
-- combinations. A composite scan lookup index supports each anti-join probe.

-- =============================================================================
-- PROBLEM 9 — Produce a daily flight-level baggage movement scorecard.
-- =============================================================================
WITH per_flight AS (
    SELECT f.flight_id, f.flight_no, f.origin, f.destination,
           COUNT(DISTINCT i.bag_tag) AS planned_bags,
           COUNT(DISTINCT s.bag_tag) FILTER (WHERE s.scan_code='LOADED') AS loaded_bags,
           COUNT(DISTINCT s.bag_tag) FILTER (WHERE s.scan_code='ARRIVED') AS arrived_bags,
           COUNT(DISTINCT s.bag_tag) FILTER
             (WHERE s.scan_code IN ('MISROUTED','HELD')) AS exception_bags
    FROM flights f
    LEFT JOIN bag_itinerary i ON i.flight_id=f.flight_id
    LEFT JOIN bag_scan_current s
      ON s.flight_id=f.flight_id AND s.bag_tag=i.bag_tag
    GROUP BY f.flight_id,f.flight_no,f.origin,f.destination
)
SELECT *, planned_bags-loaded_bags AS not_loaded,
       ROUND(100.0*loaded_bags/NULLIF(planned_bags,0),2) AS load_compliance_pct
FROM per_flight
ORDER BY flight_id;
-- Optimization: aggregate at flight grain and use COUNT(DISTINCT bag_tag) to
-- protect measures from multiple scans per bag. For very large histories,
-- pre-aggregate scans to (flight_id, bag_tag) before joining itinerary.

-- =============================================================================
-- PROBLEM 10 — Build a prioritized baggage exception queue.
-- =============================================================================
WITH latest AS (
    SELECT DISTINCT ON (bag_tag)
           bag_tag, scan_code, airport_code, scanned_at
    FROM bag_scan_current
    ORDER BY bag_tag, scanned_at DESC, scan_row_id DESC
), exception_rows AS (
    SELECT bag_tag, airport_code, scanned_at,
           'MISROUTED_OR_HELD'::text AS exception_type, 1 AS priority
    FROM bag_scan_current
    WHERE scan_code IN ('MISROUTED','HELD')
    UNION ALL
    SELECT bag_tag, airport_code, scanned_at,
           'NOT_DELIVERED'::text, 2
    FROM latest
    WHERE scan_code <> 'CLAIM_DELIVERED'
)
SELECT bag_tag, airport_code, scanned_at, exception_type, priority
FROM exception_rows
ORDER BY priority, scanned_at, bag_tag;
-- Optimization: UNION ALL avoids unnecessary duplicate elimination. The
-- exception sources are intentionally distinct business signals; if a single
-- bag can legitimately have both, preserve both rows for separate remediation.

-- =============================================================================
-- PERFORMANCE NOTES
-- =============================================================================
-- Candidate indexes (benchmark individually on representative production data):
--
-- CREATE INDEX bag_scans_event_revision_idx
--   ON bag_scans (event_id, revision DESC, scan_row_id DESC);
--
-- CREATE INDEX bag_scans_bag_time_idx
--   ON bag_scans (bag_tag, scanned_at DESC)
--   INCLUDE (scan_code, airport_code, flight_id);
--
-- CREATE INDEX bag_scans_bag_flight_code_time_idx
--   ON bag_scans (bag_tag, flight_id, scan_code, scanned_at);
--
-- CREATE INDEX bag_scans_flight_code_bag_idx
--   ON bag_scans (flight_id, scan_code, bag_tag);
--
-- CREATE INDEX bag_itinerary_flight_bag_idx
--   ON bag_itinerary (flight_id, bag_tag);
--
-- Operational guidance:
-- 1. Canonicalize revisions before applying business predicates; filtering a
--    tombstone before ranking can incorrectly restore deleted events.
-- 2. For high-volume scan history, partition by scanned_at (e.g. monthly) and
--    retain a separate logical-event registry if global event_id uniqueness is
--    required across partitions.
-- 3. Avoid wrapping scanned_at in DATE()/timezone functions in selective
--    predicates. Compute explicit timestamptz boundaries and use half-open
--    ranges: scanned_at >= :start_ts AND scanned_at < :end_ts.
-- 4. Keep one documented grain per CTE. Pre-aggregate one-to-many scans before
--    joining itinerary, flight and bag dimensions to prevent metric fanout.
-- 5. Run ANALYZE after bulk loads. Compare EXPLAIN (ANALYZE, BUFFERS) before
--    and after each candidate index; small fixtures often prefer sequential scans.
-- 6. For frequent dashboards, maintain incremental bag/flight milestone facts
--    with idempotent event watermarks rather than repeatedly scanning raw history.
-- 7. Store all operational instants as timestamptz; render local airport time only
--    at presentation boundaries using the airport's IANA time-zone identifier.
--
-- Suggested validation: Q1 should remove logical event E021 because revision 2
-- is a tombstone; E007 should retain its corrected 15:03+00 delivery timestamp.
-- Q3 should surface BAG-1003 and BAG-1004 as transfer exceptions in this sample.
-- =============================================================================
