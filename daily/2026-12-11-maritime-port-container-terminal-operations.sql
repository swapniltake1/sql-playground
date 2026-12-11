-- =============================================================================
-- Daily SQL Practice — 2026-12-11
-- Maritime Port & Container Terminal Operations: Yard Dwell, Berth Productivity
-- and Demurrage
-- PostgreSQL 14+
--
-- Run independently. This script creates schema port_practice with synthetic
-- calls, container moves, gate events, tariffs and invoices. Data intentionally
-- includes replayed corrections, missing scans, late gate-out and invoice drift.
-- =============================================================================

DROP SCHEMA IF EXISTS port_practice CASCADE;
CREATE SCHEMA port_practice;
SET search_path = port_practice, public;

-- 0. Sample schema and data
CREATE TABLE vessel_calls (
  call_id text PRIMARY KEY,
  vessel_name text NOT NULL,
  terminal text NOT NULL,
  berth text NOT NULL,
  eta timestamptz NOT NULL,
  ata timestamptz,
  atd timestamptz,
  planned_moves integer NOT NULL CHECK (planned_moves >= 0),
  CHECK (atd IS NULL OR ata IS NULL OR atd >= ata)
);

CREATE TABLE containers (
  container_id text PRIMARY KEY,
  call_id text REFERENCES vessel_calls(call_id),
  iso_size text NOT NULL,
  cargo_type text NOT NULL,
  is_reefer boolean NOT NULL DEFAULT false,
  hazardous_class text
);

CREATE TABLE move_events (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_event_id text NOT NULL,
  container_id text NOT NULL REFERENCES containers(container_id),
  event_type text NOT NULL CHECK
    (event_type IN ('discharge','yard_in','yard_out','load','restow')),
  event_ts timestamptz NOT NULL,
  revision_no integer NOT NULL,
  location_code text,
  is_void boolean NOT NULL DEFAULT false,
  ingested_at timestamptz NOT NULL
);

CREATE TABLE gate_events (
  gate_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_event_id text NOT NULL,
  container_id text NOT NULL REFERENCES containers(container_id),
  direction text NOT NULL CHECK (direction IN ('IN','OUT')),
  event_ts timestamptz NOT NULL,
  revision_no integer NOT NULL,
  is_void boolean NOT NULL DEFAULT false,
  ingested_at timestamptz NOT NULL
);

CREATE TABLE demurrage_tariffs (
  tariff_id text PRIMARY KEY,
  terminal text NOT NULL,
  cargo_type text NOT NULL,
  valid_from date NOT NULL,
  valid_to date,
  free_days integer NOT NULL CHECK (free_days >= 0),
  daily_rate numeric(12,2) NOT NULL CHECK (daily_rate >= 0),
  CHECK (valid_to IS NULL OR valid_to > valid_from)
);

CREATE TABLE customer_invoices (
  invoice_id text PRIMARY KEY,
  container_id text NOT NULL REFERENCES containers(container_id),
  billed_days integer NOT NULL,
  billed_amount numeric(12,2) NOT NULL,
  invoice_status text NOT NULL CHECK
    (invoice_status IN ('issued','paid','disputed','void'))
);

INSERT INTO vessel_calls VALUES
('C-100','MV Meridian','T-1','B-01','2026-12-09 06:00+00','2026-12-09 07:10+00','2026-12-09 18:10+00',120),
('C-101','MV Pacific','T-1','B-02','2026-12-09 10:00+00','2026-12-09 12:30+00',NULL,80),
('C-102','MV Northstar','T-2','B-03','2026-12-10 02:00+00','2026-12-10 01:40+00','2026-12-10 14:00+00',95);

INSERT INTO containers VALUES
('MSCU100001','C-100','40HC','general',false,NULL),
('MSCU100002','C-100','20GP','general',false,NULL),
('TGHU200001','C-101','40RF','reefer',true,NULL),
('OOLU300001','C-101','40HC','hazardous',false,'3'),
('CMAU400001','C-102','20GP','general',false,NULL),
('CMAU400002','C-102','40HC','general',false,NULL);

-- Duplicate delivery for M-02; correction M-03; M-11 is a winning void.
INSERT INTO move_events
(source_event_id,container_id,event_type,event_ts,revision_no,location_code,is_void,ingested_at)
VALUES
('M-01','MSCU100001','discharge','2026-12-09 08:00+00',1,'B-01',false,'2026-12-09 08:01+00'),
('M-02','MSCU100001','yard_in','2026-12-09 09:00+00',1,'Y-A12',false,'2026-12-09 09:01+00'),
('M-02','MSCU100001','yard_in','2026-12-09 09:00+00',1,'Y-A12',false,'2026-12-09 09:04+00'),
('M-03','MSCU100001','yard_out','2026-12-11 07:00+00',1,'Y-A12',false,'2026-12-11 07:02+00'),
('M-03','MSCU100001','yard_out','2026-12-11 07:00+00',2,'Y-A14',false,'2026-12-11 07:20+00'),
('M-04','MSCU100001','load','2026-12-11 09:00+00',1,'B-01',false,'2026-12-11 09:01+00'),
('M-05','MSCU100002','discharge','2026-12-09 08:20+00',1,'B-01',false,'2026-12-09 08:21+00'),
('M-06','MSCU100002','yard_in','2026-12-09 10:00+00',1,'Y-B02',false,'2026-12-09 10:01+00'),
('M-07','TGHU200001','discharge','2026-12-09 13:00+00',1,'B-02',false,'2026-12-09 13:01+00'),
('M-08','TGHU200001','yard_in','2026-12-09 14:00+00',1,'R-REEFER-4',false,'2026-12-09 14:01+00'),
('M-09','OOLU300001','discharge','2026-12-09 13:30+00',1,'B-02',false,'2026-12-09 13:31+00'),
('M-10','OOLU300001','yard_in','2026-12-09 14:30+00',1,'HZ-03',false,'2026-12-09 14:31+00'),
('M-11','CMAU400001','yard_in','2026-12-10 05:00+00',1,'Y-C01',false,'2026-12-10 05:01+00'),
('M-11','CMAU400001','yard_in','2026-12-10 05:00+00',2,'Y-C01',true,'2026-12-10 06:00+00'),
('M-12','CMAU400002','discharge','2026-12-10 03:00+00',1,'B-03',false,'2026-12-10 03:01+00'),
('M-13','CMAU400002','yard_in','2026-12-10 04:00+00',1,'Y-C05',false,'2026-12-10 04:01+00');

INSERT INTO gate_events
(source_event_id,container_id,direction,event_ts,revision_no,is_void,ingested_at)
VALUES
('G-01','MSCU100001','IN','2026-12-09 11:00+00',1,false,'2026-12-09 11:01+00'),
('G-02','MSCU100001','OUT','2026-12-11 08:00+00',1,false,'2026-12-11 08:02+00'),
('G-03','MSCU100002','IN','2026-12-09 12:00+00',1,false,'2026-12-09 12:01+00'),
('G-04','TGHU200001','IN','2026-12-09 16:00+00',1,false,'2026-12-09 16:01+00'),
('G-05','OOLU300001','IN','2026-12-09 17:00+00',1,false,'2026-12-09 17:01+00'),
('G-06','CMAU400001','IN','2026-12-10 08:00+00',1,false,'2026-12-10 08:01+00'),
('G-07','CMAU400002','IN','2026-12-10 09:00+00',1,false,'2026-12-10 09:01+00');

INSERT INTO demurrage_tariffs VALUES
('TAR-GEN-1','T-1','general','2026-01-01',NULL,2,75.00),
('TAR-REF-1','T-1','reefer','2026-01-01',NULL,1,145.00),
('TAR-HAZ-1','T-1','hazardous','2026-01-01',NULL,1,180.00),
('TAR-GEN-2','T-2','general','2026-01-01',NULL,3,60.00);

INSERT INTO customer_invoices VALUES
('INV-01','MSCU100001',2,150.00,'issued'),
('INV-02','MSCU100002',5,225.00,'disputed'),
('INV-03','TGHU200001',3,290.00,'issued'),
('INV-04','OOLU300001',2,360.00,'paid');

-- -----------------------------------------------------------------------------
-- Problems and optimized reference solutions
-- -----------------------------------------------------------------------------

-- Q1. Canonicalize move events with replay, correction and tombstone semantics.
-- Problem: retain the highest revision per source_event_id; break ties by
-- ingestion time and event ID. Remove a winning void only after ranking.
-- Optimization: one window pass over the raw event stream; filtering voids
-- before ranking would incorrectly resurrect an older revision.
WITH ranked AS (
  SELECT m.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
         ) AS rn
  FROM move_events m
)
SELECT source_event_id, container_id, event_type, event_ts, location_code
FROM ranked
WHERE rn=1 AND NOT is_void
ORDER BY container_id,event_ts;

-- Q2. Reconstruct each container's current terminal location and lifecycle state.
-- Problem: report latest canonical move per container, including containers
-- whose only latest event is a voided event (they should have no active move).
-- Optimization: rank once, then DISTINCT ON the surviving canonical stream.
WITH ranked AS (
  SELECT m.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
         ) rn
  FROM move_events m
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_void)
SELECT DISTINCT ON (container_id)
       container_id,event_type,event_ts,location_code
FROM canonical
ORDER BY container_id,event_ts DESC,event_id DESC;

-- Q3. Calculate vessel berth turnaround and schedule variance.
-- Problem: measure berth occupancy from actual arrival (ATA) to departure
-- (ATD), and compare ATA with ETA. Keep open calls visible.
-- Optimization: compute elapsed intervals in one projection; avoid joining
-- container-level rows, which would multiply call-level metrics.
SELECT call_id,vessel_name,terminal,berth,eta,ata,atd,
       ROUND((EXTRACT(EPOCH FROM (atd-ata))/3600.0)::numeric,2) AS berth_hours,
       ROUND((EXTRACT(EPOCH FROM (ata-eta))/60.0)::numeric,2) AS arrival_variance_min,
       CASE WHEN atd IS NULL THEN 'OPEN_CALL' ELSE 'COMPLETED' END AS call_status
FROM vessel_calls
WHERE ata IS NOT NULL
ORDER BY ata;

-- Q4. Calculate berth move productivity.
-- Problem: compare planned moves with observed discharge/load/restow moves
-- between ATA and ATD (or current time for open calls).
-- Optimization: aggregate move events to call grain before joining calls;
-- count distinct source IDs to avoid replay inflation.
WITH ranked AS (
  SELECT m.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
         ) rn
  FROM move_events m
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_void),
call_moves AS (
  SELECT c.call_id,
         COUNT(*) FILTER (WHERE m.event_type IN ('discharge','load','restow')) AS observed_moves
  FROM vessel_calls c
  LEFT JOIN containers x ON x.call_id=c.call_id
  LEFT JOIN canonical m ON m.container_id=x.container_id
    AND m.event_ts >= c.ata
    AND m.event_ts < COALESCE(c.atd,now())
  GROUP BY c.call_id
)
SELECT c.call_id,c.vessel_name,c.planned_moves,cm.observed_moves,
       ROUND(cm.observed_moves/NULLIF(
         EXTRACT(EPOCH FROM (COALESCE(c.atd,now())-c.ata))/3600.0,0
       ),2) AS moves_per_berth_hour
FROM vessel_calls c
JOIN call_moves cm USING(call_id)
WHERE c.ata IS NOT NULL
ORDER BY moves_per_berth_hour DESC NULLS LAST;

-- Q5. Derive container yard dwell from discharge to load or gate-out.
-- Problem: compute elapsed hours from first discharge until earliest exit
-- event (load or gate OUT); containers without an exit remain open.
-- Optimization: aggregate event timestamps separately to container grain,
-- then join compact result sets rather than pairing every event combination.
WITH ranked AS (
  SELECT m.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
         ) rn
  FROM move_events m
),
moves AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_void),
discharge AS (
  SELECT container_id,MIN(event_ts) AS discharged_at
  FROM moves WHERE event_type='discharge' GROUP BY container_id
),
load_out AS (
  SELECT container_id,MIN(event_ts) AS loaded_at
  FROM moves WHERE event_type='load' GROUP BY container_id
),
gate_ranked AS (
  SELECT g.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,gate_event_id DESC
         ) rn
  FROM gate_events g
),
gate_out AS (
  SELECT container_id,MIN(event_ts) AS gated_out_at
  FROM gate_ranked WHERE rn=1 AND NOT is_void AND direction='OUT'
  GROUP BY container_id
)
SELECT d.container_id,d.discharged_at,
       LEAST(COALESCE(l.loaded_at,'infinity'::timestamptz),
             COALESCE(g.gated_out_at,'infinity'::timestamptz)) AS exit_at,
       ROUND((EXTRACT(EPOCH FROM (
         LEAST(COALESCE(l.loaded_at,'infinity'::timestamptz),
               COALESCE(g.gated_out_at,'infinity'::timestamptz))
         -d.discharged_at))/3600.0)::numeric,2) AS dwell_hours,
       CASE WHEN l.loaded_at IS NULL AND g.gated_out_at IS NULL
            THEN 'DWELLING' ELSE 'EXITED' END AS dwell_status
FROM discharge d
LEFT JOIN load_out l USING(container_id)
LEFT JOIN gate_out g USING(container_id)
ORDER BY dwell_hours DESC NULLS FIRST;

-- Q6. Calculate demurrage using point-in-time tariff selection.
-- Problem: for containers with a gate-in and no gate-out, calculate billable
-- days after tariff free time. Tariff validity uses [valid_from, valid_to).
-- Optimization: canonicalize gate events, aggregate to container first, then
-- use a LATERAL top-1 tariff lookup with an indexable equality/date predicate.
WITH gate_ranked AS (
  SELECT g.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,gate_event_id DESC
         ) rn
  FROM gate_events g
),
gate_times AS (
  SELECT container_id,
         MIN(event_ts) FILTER (WHERE direction='IN') AS gate_in,
         MAX(event_ts) FILTER (WHERE direction='OUT') AS gate_out
  FROM gate_ranked
  WHERE rn=1 AND NOT is_void
  GROUP BY container_id
)
SELECT x.container_id,x.cargo_type,g.gate_in,g.gate_out,
       t.tariff_id,t.free_days,t.daily_rate,
       GREATEST(0,CEIL(
         EXTRACT(EPOCH FROM (COALESCE(g.gate_out,now())-g.gate_in))/86400.0
       )::integer-t.free_days) AS billable_days,
       GREATEST(0,CEIL(
         EXTRACT(EPOCH FROM (COALESCE(g.gate_out,now())-g.gate_in))/86400.0
       )::integer-t.free_days)*t.daily_rate AS calculated_demurrage
FROM gate_times g
JOIN containers x USING(container_id)
JOIN vessel_calls c USING(call_id)
JOIN LATERAL (
  SELECT dt.*
  FROM demurrage_tariffs dt
  WHERE dt.terminal=c.terminal
    AND dt.cargo_type=x.cargo_type
    AND dt.valid_from <= g.gate_in::date
    AND (dt.valid_to IS NULL OR g.gate_in::date < dt.valid_to)
  ORDER BY dt.valid_from DESC
  LIMIT 1
) t ON true
WHERE g.gate_in IS NOT NULL
  AND g.gate_out IS NULL
ORDER BY calculated_demurrage DESC;

-- Q7. Reconcile issued/paid invoices to calculated demurrage.
-- Problem: show amount variance and flag disputes or differences over one cent.
-- Optimization: reuse the same compact gate-in/out and tariff lookup grain;
-- filter void invoices before joining to avoid unnecessary rows.
WITH gate_ranked AS (
  SELECT g.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,gate_event_id DESC
         ) rn
  FROM gate_events g
),
gate_times AS (
  SELECT container_id,
         MIN(event_ts) FILTER (WHERE direction='IN') gate_in,
         MAX(event_ts) FILTER (WHERE direction='OUT') gate_out
  FROM gate_ranked WHERE rn=1 AND NOT is_void GROUP BY container_id
),
expected AS (
  SELECT x.container_id,
         GREATEST(0,CEIL(EXTRACT(EPOCH FROM
           (COALESCE(g.gate_out,now())-g.gate_in))/86400.0)::integer-t.free_days)
           *t.daily_rate AS expected_amount
  FROM gate_times g
  JOIN containers x USING(container_id)
  JOIN vessel_calls c USING(call_id)
  JOIN LATERAL (
    SELECT dt.free_days,dt.daily_rate
    FROM demurrage_tariffs dt
    WHERE dt.terminal=c.terminal AND dt.cargo_type=x.cargo_type
      AND dt.valid_from<=g.gate_in::date
      AND (dt.valid_to IS NULL OR g.gate_in::date<dt.valid_to)
    ORDER BY dt.valid_from DESC LIMIT 1
  ) t ON true
  WHERE g.gate_in IS NOT NULL
)
SELECT i.invoice_id,i.container_id,i.invoice_status,
       i.billed_days,i.billed_amount,e.expected_amount,
       ROUND((i.billed_amount-e.expected_amount)::numeric,2) AS amount_variance,
       CASE WHEN i.invoice_status='disputed' THEN 'REVIEW_DISPUTE'
            WHEN ABS(i.billed_amount-e.expected_amount)>0.01 THEN 'AMOUNT_MISMATCH'
            ELSE 'MATCH' END AS reconciliation_status
FROM customer_invoices i
JOIN expected e USING(container_id)
WHERE i.invoice_status<>'void'
ORDER BY i.invoice_id;

-- Q8. Find containers with missing or inconsistent lifecycle scans.
-- Problem: flag yard-out without yard-in, load without discharge, duplicate
-- active gate-ins, and gate-out before gate-in.
-- Optimization: conditional aggregates collapse events to one row/container;
-- the query avoids repeated correlated counts against the raw event tables.
WITH mr AS (
  SELECT m.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
         ) rn
  FROM move_events m
),
gr AS (
  SELECT g.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,gate_event_id DESC
         ) rn
  FROM gate_events g
),
m AS (
  SELECT container_id,
    COUNT(*) FILTER(WHERE event_type='yard_in') yard_in_count,
    COUNT(*) FILTER(WHERE event_type='yard_out') yard_out_count,
    COUNT(*) FILTER(WHERE event_type='discharge') discharge_count,
    COUNT(*) FILTER(WHERE event_type='load') load_count
  FROM mr WHERE rn=1 AND NOT is_void GROUP BY container_id
),
g AS (
  SELECT container_id,
    COUNT(*) FILTER(WHERE direction='IN') gate_in_count,
    MIN(event_ts) FILTER(WHERE direction='IN') gate_in,
    MAX(event_ts) FILTER(WHERE direction='OUT') gate_out
  FROM gr WHERE rn=1 AND NOT is_void GROUP BY container_id
)
SELECT x.container_id,
       COALESCE(m.yard_in_count,0) yard_in_count,
       COALESCE(m.yard_out_count,0) yard_out_count,
       COALESCE(m.discharge_count,0) discharge_count,
       COALESCE(m.load_count,0) load_count,
       COALESCE(g.gate_in_count,0) gate_in_count,
       CASE
         WHEN COALESCE(m.yard_out_count,0)>COALESCE(m.yard_in_count,0)
           THEN 'YARD_OUT_WITHOUT_YARD_IN'
         WHEN COALESCE(m.load_count,0)>COALESCE(m.discharge_count,0)
           THEN 'LOAD_WITHOUT_DISCHARGE'
         WHEN COALESCE(g.gate_in_count,0)>1 THEN 'MULTIPLE_GATE_INS'
         WHEN g.gate_out<g.gate_in THEN 'GATE_OUT_BEFORE_GATE_IN'
       END AS exception_code
FROM containers x
LEFT JOIN m USING(container_id)
LEFT JOIN g USING(container_id)
WHERE COALESCE(m.yard_out_count,0)>COALESCE(m.yard_in_count,0)
   OR COALESCE(m.load_count,0)>COALESCE(m.discharge_count,0)
   OR COALESCE(g.gate_in_count,0)>1
   OR g.gate_out<g.gate_in
ORDER BY x.container_id;

-- Q9. Rank terminal yard dwell risk by cargo type.
-- Problem: rank exited containers by dwell duration and calculate each
-- container's share of total dwell hours within its cargo type.
-- Optimization: derive one dwell row/container, then use a window sum and
-- row_number; avoid joining the event stream back to itself.
WITH ranked AS (
  SELECT m.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
         ) rn
  FROM move_events m
),
moves AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_void),
dwell AS (
  SELECT x.container_id,x.cargo_type,
         MIN(m.event_ts) FILTER(WHERE m.event_type='discharge') discharged_at,
         MIN(m.event_ts) FILTER(WHERE m.event_type='load') loaded_at
  FROM containers x LEFT JOIN moves m USING(container_id)
  GROUP BY x.container_id,x.cargo_type
),
scored AS (
  SELECT *,
         EXTRACT(EPOCH FROM (loaded_at-discharged_at))/3600.0 dwell_hours
  FROM dwell
  WHERE discharged_at IS NOT NULL AND loaded_at IS NOT NULL
)
SELECT container_id,cargo_type,ROUND(dwell_hours::numeric,2) dwell_hours,
       RANK() OVER(PARTITION BY cargo_type ORDER BY dwell_hours DESC) dwell_rank,
       ROUND(100*dwell_hours/NULLIF(
         SUM(dwell_hours) OVER(PARTITION BY cargo_type),0
       ),2) AS cargo_dwell_share_pct
FROM scored
ORDER BY cargo_type,dwell_rank;

-- Q10. Produce a daily terminal operations exception summary.
-- Problem: combine open vessel calls, long-dwell import containers, and
-- invoice mismatches into a compact operational queue.
-- Optimization: normalize each source to the same narrow shape with UNION ALL;
-- aggregate only once at the end. UNION ALL avoids an unnecessary sort/distinct.
WITH open_calls AS (
  SELECT 'VESSEL'::text entity_type,call_id entity_id,
         'OPEN_BERTH_CALL'::text exception_code,eta event_ts
  FROM vessel_calls WHERE atd IS NULL
),
container_dwell AS (
  SELECT x.container_id,MIN(m.event_ts) discharge_at
  FROM containers x
  JOIN move_events m ON m.container_id=x.container_id AND m.event_type='discharge'
  WHERE NOT m.is_void
  GROUP BY x.container_id
),
long_dwell AS (
  SELECT 'CONTAINER'::text entity_type,container_id entity_id,
         'DWELL_OVER_48H'::text exception_code,discharge_at event_ts
  FROM container_dwell
  WHERE discharge_at < now()-INTERVAL '48 hours'
),
invoice_issues AS (
  SELECT 'INVOICE'::text entity_type,i.invoice_id entity_id,
         'DISPUTED_INVOICE'::text exception_code,NULL::timestamptz event_ts
  FROM customer_invoices i
  WHERE i.invoice_status='disputed'
)
SELECT entity_type,exception_code,COUNT(*) exception_count,
       MIN(event_ts) oldest_event_at
FROM (
  SELECT * FROM open_calls
  UNION ALL SELECT * FROM long_dwell
  UNION ALL SELECT * FROM invoice_issues
) exceptions
GROUP BY entity_type,exception_code
ORDER BY exception_count DESC,entity_type,exception_code;

-- -----------------------------------------------------------------------------
-- Performance lab: candidate indexes and production notes
-- -----------------------------------------------------------------------------

-- Revision-aware canonicalization: supports event ID partition/order.
CREATE INDEX ix_move_source_revision
  ON move_events(source_event_id,revision_no DESC,ingested_at DESC,event_id DESC)
  INCLUDE(container_id,event_type,event_ts,location_code,is_void);

CREATE INDEX ix_gate_source_revision
  ON gate_events(source_event_id,revision_no DESC,ingested_at DESC,gate_event_id DESC)
  INCLUDE(container_id,direction,event_ts,is_void);

-- Container timeline and event-type filters.
CREATE INDEX ix_move_container_type_time
  ON move_events(container_id,event_type,event_ts)
  WHERE NOT is_void;

-- Point-in-time tariff search.
CREATE INDEX ix_tariff_lookup
  ON demurrage_tariffs(terminal,cargo_type,valid_from DESC)
  INCLUDE(valid_to,free_days,daily_rate);

-- Call-level reporting and invoice reconciliation.
CREATE INDEX ix_containers_call ON containers(call_id);
CREATE INDEX ix_invoice_container_active
  ON customer_invoices(container_id,invoice_status)
  WHERE invoice_status<>'void';

-- Benchmark each query with:
-- EXPLAIN (ANALYZE, BUFFERS, VERBOSE) <query>;
-- Refresh planner statistics after substantial loads:
-- ANALYZE port_practice.move_events;
-- ANALYZE port_practice.gate_events;
--
-- At scale:
-- * Partition append-heavy event tables by event_ts using monthly RANGE bounds.
-- * Keep source_event_id globally stable; enforce producer idempotency upstream.
-- * Materialize canonical event state only if correction/retraction semantics
--   are preserved and the refresh lag is operationally acceptable.
-- * Use half-open time windows [start,end) to prevent boundary double counting.
-- * Define local port timezone and day-count policy explicitly for tariff billing.
-- * A tariff overlap is a data-governance error: add an exclusion constraint or
--   validation job rather than relying on ORDER BY to hide ambiguous matches.
-- * Do not use raw row counts as crane moves when replay/correction events exist.

-- Expected spot checks:
-- Q1: M-02 appears once; M-03 uses revision 2 / location Y-A14; M-11 is absent.
-- Q3: C-101 remains an open call with NULL berth-hours.
-- Q5: MSCU100001 exits via its earlier gate-out/load event.
-- Q8: M-11's winning void means CMAU400001 has no active yard-in event.
-- Q7: invoice amounts can disagree with recalculation because billing day
--     rounding, tariff interpretation, and snapshot timing must be validated.
