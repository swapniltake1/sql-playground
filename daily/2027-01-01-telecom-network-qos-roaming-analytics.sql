-- ============================================================================
-- Daily SQL Practice — 2027-01-01
-- Telecom Network QoS, Roaming & Usage Analytics
-- PostgreSQL 15+
--
-- Run independently in a disposable database. Setup is executable; reference
-- solutions are intentionally commented so each problem can be attempted first.
-- Monetary amounts use USD for this synthetic dataset.
-- ============================================================================

DROP VIEW IF EXISTS tel_canonical_sessions;
DROP TABLE IF EXISTS tel_roaming_cdrs, tel_network_events, tel_usage_events,
                     tel_sessions, tel_subscribers, tel_cell_sites CASCADE;

CREATE TABLE tel_subscribers (
    subscriber_id bigint PRIMARY KEY,
    home_region text NOT NULL,
    plan_code text NOT NULL,
    monthly_data_gb numeric(8,2) NOT NULL CHECK (monthly_data_gb > 0),
    active_from date NOT NULL,
    active_to date
);

CREATE TABLE tel_cell_sites (
    cell_id text PRIMARY KEY,
    city text NOT NULL,
    region text NOT NULL,
    technology text NOT NULL CHECK (technology IN ('4G','5G')),
    capacity_mbps numeric(10,2) NOT NULL CHECK (capacity_mbps > 0)
);

-- Event revisions are append-only. A later DELETE is a winning tombstone.
CREATE TABLE tel_sessions (
    source_event_id text NOT NULL,
    revision_no integer NOT NULL,
    operation text NOT NULL CHECK (operation IN ('UPSERT','DELETE')),
    session_id text NOT NULL,
    subscriber_id bigint NOT NULL REFERENCES tel_subscribers,
    cell_id text NOT NULL REFERENCES tel_cell_sites,
    started_at timestamptz NOT NULL,
    ended_at timestamptz,
    downlink_mb numeric(12,3) NOT NULL DEFAULT 0,
    uplink_mb numeric(12,3) NOT NULL DEFAULT 0,
    dropped boolean NOT NULL DEFAULT false,
    ingested_at timestamptz NOT NULL,
    PRIMARY KEY (source_event_id, revision_no),
    CHECK (ended_at IS NULL OR ended_at >= started_at),
    CHECK (downlink_mb >= 0 AND uplink_mb >= 0)
);

CREATE TABLE tel_usage_events (
    usage_id bigint PRIMARY KEY,
    subscriber_id bigint NOT NULL REFERENCES tel_subscribers,
    occurred_at timestamptz NOT NULL,
    usage_type text NOT NULL CHECK (usage_type IN ('DATA','VOICE')),
    quantity numeric(12,3) NOT NULL CHECK (quantity >= 0),
    rated_amount numeric(12,4) NOT NULL CHECK (rated_amount >= 0),
    is_roaming boolean NOT NULL DEFAULT false
);

CREATE TABLE tel_roaming_cdrs (
    partner_cdr_id text NOT NULL,
    revision_no integer NOT NULL,
    operation text NOT NULL CHECK (operation IN ('UPSERT','DELETE')),
    subscriber_id bigint NOT NULL REFERENCES tel_subscribers,
    partner_code text NOT NULL,
    visited_country text NOT NULL,
    started_at timestamptz NOT NULL,
    duration_seconds integer NOT NULL CHECK (duration_seconds >= 0),
    data_mb numeric(12,3) NOT NULL CHECK (data_mb >= 0),
    wholesale_amount numeric(12,4) NOT NULL CHECK (wholesale_amount >= 0),
    ingested_at timestamptz NOT NULL,
    PRIMARY KEY (partner_cdr_id, revision_no)
);

INSERT INTO tel_subscribers VALUES
(101,'WEST','FLEX-50',50,'2026-01-01',NULL),
(102,'WEST','BASIC-10',10,'2026-01-01',NULL),
(103,'SOUTH','FLEX-50',50,'2026-01-01',NULL),
(104,'NORTH','PRO-100',100,'2026-01-01',NULL),
(105,'SOUTH','BASIC-10',10,'2026-01-01',NULL);

INSERT INTO tel_cell_sites VALUES
('W-MUM-01','Mumbai','WEST','5G',900),
('W-PUN-02','Pune','WEST','4G',350),
('S-BLR-01','Bengaluru','SOUTH','5G',850),
('N-DEL-03','Delhi','NORTH','4G',400);

INSERT INTO tel_sessions VALUES
('EVT-001',1,'UPSERT','S-1001',101,'W-MUM-01','2026-01-01 08:00+00','2026-01-01 08:20+00',1200,120,false,'2026-01-01 08:21+00'),
('EVT-001',2,'UPSERT','S-1001',101,'W-MUM-01','2026-01-01 08:00+00','2026-01-01 08:20+00',1250,125,false,'2026-01-01 08:25+00'),
('EVT-002',1,'UPSERT','S-1002',102,'W-MUM-01','2026-01-01 08:10+00','2026-01-01 08:18+00',850,60,true,'2026-01-01 08:19+00'),
('EVT-003',1,'UPSERT','S-1003',103,'S-BLR-01','2026-01-01 09:00+00','2026-01-01 09:45+00',4100,500,false,'2026-01-01 09:46+00'),
('EVT-004',1,'UPSERT','S-1004',104,'N-DEL-03','2026-01-01 10:00+00','2026-01-01 10:12+00',600,80,true,'2026-01-01 10:13+00'),
('EVT-005',1,'UPSERT','S-1005',105,'W-PUN-02','2026-01-01 11:00+00','2026-01-01 11:30+00',2100,210,false,'2026-01-01 11:31+00'),
('EVT-006',1,'UPSERT','S-1006',101,'W-PUN-02','2026-01-01 12:00+00','2026-01-01 12:10+00',400,40,false,'2026-01-01 12:11+00'),
('EVT-006',2,'DELETE','S-1006',101,'W-PUN-02','2026-01-01 12:00+00','2026-01-01 12:10+00',400,40,false,'2026-01-01 12:30+00');

INSERT INTO tel_usage_events VALUES
(1,101,'2026-01-01 08:20+00','DATA',1.34,0.00,false),
(2,101,'2026-01-01 12:10+00','DATA',0.42,0.00,false),
(3,102,'2026-01-01 08:18+00','DATA',0.91,0.00,false),
(4,103,'2026-01-01 09:45+00','DATA',4.60,0.00,false),
(5,104,'2026-01-01 10:12+00','DATA',0.68,0.00,false),
(6,105,'2026-01-01 11:30+00','DATA',2.31,0.00,false),
(7,101,'2026-01-01 13:00+00','VOICE',8,0.24,true),
(8,103,'2026-01-01 14:00+00','VOICE',3,0.12,true);

INSERT INTO tel_roaming_cdrs VALUES
('R-9001',1,'UPSERT',101,'PARTNER-A','SG','2026-01-01 13:00+00',480,85,1.70,'2026-01-01 13:10+00'),
('R-9001',2,'UPSERT',101,'PARTNER-A','SG','2026-01-01 13:00+00',480,90,1.80,'2026-01-01 13:20+00'),
('R-9002',1,'UPSERT',103,'PARTNER-B','AE','2026-01-01 14:00+00',180,30,0.95,'2026-01-01 14:05+00'),
('R-9003',1,'UPSERT',104,'PARTNER-A','GB','2026-01-01 15:00+00',120,12,0.40,'2026-01-01 15:06+00'),
('R-9004',1,'UPSERT',105,'PARTNER-C','US','2026-01-01 16:00+00',300,55,1.20,'2026-01-01 16:10+00'),
('R-9004',2,'DELETE',105,'PARTNER-C','US','2026-01-01 16:00+00',300,55,1.20,'2026-01-01 16:30+00');

-- Q1. Canonicalize session events: latest revision wins; DELETE removes the row.
-- Solution:
-- WITH ranked AS (
--   SELECT s.*, row_number() OVER (
--     PARTITION BY source_event_id ORDER BY revision_no DESC, ingested_at DESC
--   ) AS rn
--   FROM tel_sessions s
-- )
-- SELECT * FROM ranked WHERE rn=1 AND operation <> 'DELETE';
-- Optimization: rank only once by the event key and filter tombstones after ranking.
-- Ranking after filtering DELETE would incorrectly resurrect an older revision.

-- Q2. Calculate valid session duration, total GB and dropped-session rate by cell.
-- Solution:
-- WITH ranked AS (
--   SELECT s.*, row_number() OVER (
--     PARTITION BY source_event_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn
--   FROM tel_sessions s
-- ), live AS (
--   SELECT * FROM ranked WHERE rn=1 AND operation='UPSERT'
-- )
-- SELECT cell_id, count(*) AS sessions,
--        round(sum(extract(epoch FROM ended_at-started_at))/60,2) AS minutes,
--        round(sum(downlink_mb+uplink_mb)/1024,3) AS total_gb,
--        round(100.0*count(*) FILTER (WHERE dropped)/NULLIF(count(*),0),2) AS drop_pct
-- FROM live WHERE ended_at IS NOT NULL GROUP BY cell_id ORDER BY cell_id;
-- Optimization: aggregate after canonicalization to avoid counting replays twice.

-- Q3. Rank cells by dropped-session percentage, requiring at least two sessions.
-- Solution:
-- WITH base AS (
--   SELECT cell_id, count(*) n, count(*) FILTER (WHERE dropped) drops
--   FROM (
--     SELECT s.*, row_number() OVER (
--       PARTITION BY source_event_id ORDER BY revision_no DESC, ingested_at DESC
--     ) rn FROM tel_sessions s
--   ) x WHERE rn=1 AND operation='UPSERT' GROUP BY cell_id
-- )
-- SELECT cell_id, n, drops,
--        round(100.0*drops/NULLIF(n,0),2) drop_pct,
--        dense_rank() OVER (ORDER BY drops::numeric/NULLIF(n,0) DESC) risk_rank
-- FROM base WHERE n>=2 ORDER BY risk_rank, cell_id;
-- Optimization: compute counts once at cell grain; rank the small aggregate, not raw events.

-- Q4. Find subscribers whose daily data usage exceeds their plan allowance.
-- Solution:
-- WITH usage AS (
--   SELECT subscriber_id, sum(quantity) FILTER (WHERE usage_type='DATA') AS data_gb
--   FROM tel_usage_events
--   WHERE occurred_at >= timestamptz '2026-01-01 00:00+00'
--     AND occurred_at <  timestamptz '2026-01-02 00:00+00'
--   GROUP BY subscriber_id
-- )
-- SELECT s.subscriber_id, s.plan_code, s.monthly_data_gb, u.data_gb
-- FROM usage u JOIN tel_subscribers s USING (subscriber_id)
-- WHERE u.data_gb > s.monthly_data_gb;
-- Optimization: apply a half-open timestamp range to the fact table and aggregate before joining.
-- Note: this exercise compares one day's GB with a monthly allowance only as a threshold
-- demonstration; production rating must compare usage to the correct billing-cycle balance.

-- Q5. Canonicalize roaming CDRs and reconcile partner wholesale totals by partner/country.
-- Solution:
-- WITH ranked AS (
--   SELECT r.*, row_number() OVER (
--     PARTITION BY partner_cdr_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn FROM tel_roaming_cdrs r
-- )
-- SELECT partner_code, visited_country, count(*) cdrs,
--        sum(data_mb) data_mb, sum(wholesale_amount) wholesale_usd
-- FROM ranked WHERE rn=1 AND operation='UPSERT'
-- GROUP BY partner_code, visited_country ORDER BY partner_code, visited_country;
-- Optimization: deduplicate partner records before financial aggregation; preserve currency grain.

-- Q6. Identify roaming CDRs arriving more than 15 minutes after session start.
-- Solution:
-- WITH ranked AS (
--   SELECT r.*, row_number() OVER (
--     PARTITION BY partner_cdr_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn FROM tel_roaming_cdrs r
-- )
-- SELECT partner_cdr_id, partner_code, started_at, ingested_at,
--        ingested_at-started_at AS reporting_lag
-- FROM ranked WHERE rn=1 AND operation='UPSERT'
--   AND ingested_at > started_at + interval '15 minutes';
-- Optimization: use a single canonical row per CDR; for large history, persist canonical state
-- or process incremental revision ranges rather than repeatedly scanning all revisions.

-- Q7. Build 15-minute cell utilization from active sessions and configured capacity.
-- Solution (session-overlap approximation):
-- WITH ranked AS (
--   SELECT s.*, row_number() OVER (
--     PARTITION BY source_event_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn FROM tel_sessions s
-- ), live AS (
--   SELECT * FROM ranked WHERE rn=1 AND operation='UPSERT'
-- ), buckets AS (
--   SELECT cell_id, date_bin(interval '15 minutes', started_at,
--                            timestamptz '2026-01-01 00:00+00') bucket,
--          sum(downlink_mb+uplink_mb) mb
--   FROM live GROUP BY cell_id, bucket
-- )
-- SELECT b.cell_id, b.bucket, c.capacity_mbps, b.mb,
--        round(b.mb*8*1024/900/c.capacity_mbps*100,2) AS approx_capacity_pct
-- FROM buckets b JOIN tel_cell_sites c USING (cell_id);
-- Optimization: date_bin provides deterministic fixed-width buckets and aggregates before lookup.
-- Caveat: this is a traffic-volume proxy, not true peak throughput; use interval telemetry
-- or time-sliced overlap allocation for engineering-grade utilization.

-- Q8. Find cells with no canonical session activity during the reporting day.
-- Solution:
-- WITH ranked AS (
--   SELECT s.*, row_number() OVER (
--     PARTITION BY source_event_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn FROM tel_sessions s
-- ), active_cells AS (
--   SELECT DISTINCT cell_id FROM ranked
--   WHERE rn=1 AND operation='UPSERT'
--     AND started_at >= timestamptz '2026-01-01 00:00+00'
--     AND started_at <  timestamptz '2026-01-02 00:00+00'
-- )
-- SELECT c.cell_id, c.city, c.technology
-- FROM tel_cell_sites c
-- WHERE NOT EXISTS (SELECT 1 FROM active_cells a WHERE a.cell_id=c.cell_id);
-- Optimization: NOT EXISTS expresses an anti-join and avoids multiplying site rows.

-- Q9. Produce subscriber-level home versus roaming usage and wholesale cost.
-- Solution:
-- WITH usage AS (
--   SELECT subscriber_id,
--          sum(quantity) FILTER (WHERE usage_type='DATA' AND NOT is_roaming) home_gb,
--          sum(quantity) FILTER (WHERE usage_type='DATA' AND is_roaming) roaming_gb
--   FROM tel_usage_events GROUP BY subscriber_id
-- ), cdr AS (
--   SELECT subscriber_id, sum(wholesale_amount) wholesale_usd
--   FROM (
--     SELECT r.*, row_number() OVER (
--       PARTITION BY partner_cdr_id ORDER BY revision_no DESC, ingested_at DESC
--     ) rn FROM tel_roaming_cdrs r
--   ) x WHERE rn=1 AND operation='UPSERT' GROUP BY subscriber_id
-- )
-- SELECT s.subscriber_id, coalesce(u.home_gb,0) home_gb,
--        coalesce(u.roaming_gb,0) roaming_gb,
--        coalesce(c.wholesale_usd,0) wholesale_usd
-- FROM tel_subscribers s LEFT JOIN usage u USING (subscriber_id)
-- LEFT JOIN cdr c USING (subscriber_id) ORDER BY s.subscriber_id;
-- Optimization: aggregate each independent fact to subscriber grain before joining, preventing fanout.

-- Q10. Create a prioritized network/roaming exception feed with stable keys.
-- Solution:
-- WITH ranked AS (
--   SELECT s.*, row_number() OVER (
--     PARTITION BY source_event_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn FROM tel_sessions s
-- ), live AS (
--   SELECT * FROM ranked WHERE rn=1 AND operation='UPSERT'
-- )
-- SELECT 'DROPPED_SESSION' exception_type, session_id exception_key,
--        cell_id subject_key, 'HIGH' priority, started_at event_time
-- FROM live WHERE dropped
-- UNION ALL
-- SELECT 'LATE_ROAMING_CDR', partner_cdr_id, partner_code, 'MEDIUM', started_at
-- FROM (
--   SELECT r.*, row_number() OVER (
--     PARTITION BY partner_cdr_id ORDER BY revision_no DESC, ingested_at DESC
--   ) rn FROM tel_roaming_cdrs r
-- ) r WHERE rn=1 AND operation='UPSERT'
--   AND ingested_at > started_at + interval '15 minutes';
-- Optimization: UNION ALL avoids unnecessary duplicate elimination; stable source keys
-- make downstream alert upserts idempotent. Deduplicate each event stream before unioning.

-- Suggested indexes (benchmark on representative volumes):
-- CREATE INDEX ON tel_sessions (source_event_id, revision_no DESC, ingested_at DESC);
-- CREATE INDEX ON tel_sessions (started_at, cell_id) WHERE operation='UPSERT';
-- CREATE INDEX ON tel_usage_events (occurred_at, subscriber_id) INCLUDE (usage_type, quantity, is_roaming);
-- CREATE INDEX ON tel_roaming_cdrs (partner_cdr_id, revision_no DESC, ingested_at DESC);
-- CREATE INDEX ON tel_roaming_cdrs (started_at, partner_code) WHERE operation='UPSERT';

-- Performance notes:
-- 1. Run EXPLAIN (ANALYZE, BUFFERS) with production-like cardinality; tiny fixtures
--    usually favor sequential scans and cannot prove an index is useful.
-- 2. Keep predicates on raw timestamp columns half-open and sargable; avoid DATE(column).
-- 3. For append-only revision streams, consider partitioning by ingestion date and maintaining
--    a compact current-state table keyed by source_event_id.
-- 4. Size work_mem per operation carefully; window sorts may spill when revision history grows.
-- 5. Keep units and currency explicit (MB vs GB, wholesale USD vs retail rating).
-- 6. Distinguish session-level dropped-call rate from subscriber, cell, and time-window KPIs.
-- 7. Real radio KPIs require counters such as PRB utilization, RSRP/RSRQ, handover attempts,
--    and throughput samples; session volume is only a simplified training proxy.
