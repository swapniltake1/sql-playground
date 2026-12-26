-- =============================================================================
-- Daily SQL Practice — 2026-12-26
-- Pharmaceutical Cold-Chain Traceability, Excursion Risk & Recall Readiness
-- PostgreSQL 15+
--
-- Run in a disposable database. Creates an isolated coldchain_practice schema.
-- Synthetic operational data only; no patient or personal data.
-- =============================================================================

DROP SCHEMA IF EXISTS coldchain_practice CASCADE;
CREATE SCHEMA coldchain_practice;
SET search_path = coldchain_practice, public;

-- 0. Setup: lots, shipments, custody events, sensor telemetry, specifications
CREATE TABLE products (
  product_id text PRIMARY KEY,
  product_name text NOT NULL,
  min_temp_c numeric(5,2) NOT NULL,
  max_temp_c numeric(5,2) NOT NULL,
  shelf_life_days integer NOT NULL CHECK (shelf_life_days > 0)
);
CREATE TABLE lots (
  lot_id text PRIMARY KEY,
  product_id text NOT NULL REFERENCES products,
  manufactured_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  released boolean NOT NULL,
  CHECK (expires_at > manufactured_at)
);
CREATE TABLE shipments (
  shipment_id text PRIMARY KEY,
  lot_id text NOT NULL REFERENCES lots,
  origin text NOT NULL,
  destination text NOT NULL,
  dispatched_at timestamptz NOT NULL,
  received_at timestamptz,
  carrier text NOT NULL,
  status text NOT NULL CHECK (status IN ('in_transit','received','held','cancelled'))
);
CREATE TABLE custody_events (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_event_id text NOT NULL,
  shipment_id text NOT NULL REFERENCES shipments,
  event_type text NOT NULL,
  event_at timestamptz NOT NULL,
  revision_no integer NOT NULL,
  location text NOT NULL,
  is_tombstone boolean NOT NULL DEFAULT false,
  ingested_at timestamptz NOT NULL
);
CREATE TABLE sensor_readings (
  reading_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL,
  shipment_id text NOT NULL REFERENCES shipments,
  measured_at timestamptz NOT NULL,
  revision_no integer NOT NULL,
  temperature_c numeric(6,2) NOT NULL,
  battery_pct numeric(5,2) NOT NULL,
  is_tombstone boolean NOT NULL DEFAULT false,
  ingested_at timestamptz NOT NULL
);
CREATE TABLE recall_notices (
  notice_id text PRIMARY KEY,
  product_id text NOT NULL REFERENCES products,
  lot_id text,
  effective_at timestamptz NOT NULL,
  reason text NOT NULL
);
CREATE TABLE delivery_checks (
  check_id text PRIMARY KEY,
  shipment_id text NOT NULL REFERENCES shipments,
  checked_at timestamptz NOT NULL,
  seal_intact boolean NOT NULL,
  packaging_intact boolean NOT NULL,
  logger_present boolean NOT NULL
);

INSERT INTO products VALUES
 ('VAX-A','Temperature-sensitive vaccine',2,8,365),
 ('BIO-B','Biologic therapy',2,8,540),
 ('KIT-C','Diagnostic reagent',2,25,730);

INSERT INTO lots VALUES
 ('LOT-101','VAX-A','2026-10-01 00:00+00','2027-10-01 00:00+00',true),
 ('LOT-102','VAX-A','2026-11-01 00:00+00','2027-11-01 00:00+00',true),
 ('LOT-201','BIO-B','2026-09-15 00:00+00','2028-03-08 00:00+00',true),
 ('LOT-301','KIT-C','2026-08-01 00:00+00','2028-07-31 00:00+00',true);

INSERT INTO shipments VALUES
 ('SHP-1','LOT-101','Pune DC','Mumbai Clinic','2026-12-25 02:00+00','2026-12-25 08:00+00','Carrier-A','received'),
 ('SHP-2','LOT-102','Pune DC','Nagpur Hub','2026-12-25 03:00+00',NULL,'Carrier-B','in_transit'),
 ('SHP-3','LOT-201','Mumbai DC','Nashik Hospital','2026-12-24 23:00+00','2026-12-25 11:00+00','Carrier-A','received'),
 ('SHP-4','LOT-301','Pune DC','Kolhapur Lab','2026-12-25 01:00+00','2026-12-25 07:00+00','Carrier-C','received');

INSERT INTO custody_events
(source_event_id,shipment_id,event_type,event_at,revision_no,location,is_tombstone,ingested_at)
VALUES
 ('E1','SHP-1','PICKED','2026-12-25 02:00+00',1,'Pune DC',false,'2026-12-25 02:01+00'),
 ('E2','SHP-1','DEPARTED','2026-12-25 02:30+00',1,'Pune DC',false,'2026-12-25 02:31+00'),
 ('E3','SHP-1','ARRIVED','2026-12-25 08:00+00',1,'Mumbai Clinic',false,'2026-12-25 08:01+00'),
 ('E3','SHP-1','ARRIVED','2026-12-25 08:00+00',1,'Mumbai Clinic',false,'2026-12-25 08:03+00'),
 ('E4','SHP-2','PICKED','2026-12-25 03:00+00',1,'Pune DC',false,'2026-12-25 03:02+00'),
 ('E5','SHP-2','DEPARTED','2026-12-25 03:30+00',1,'Pune DC',false,'2026-12-25 03:31+00'),
 ('E6','SHP-3','PICKED','2026-12-24 23:00+00',1,'Mumbai DC',false,'2026-12-24 23:01+00'),
 ('E7','SHP-3','ARRIVED','2026-12-25 11:00+00',1,'Nashik Hospital',false,'2026-12-25 11:02+00'),
 ('E8','SHP-4','PICKED','2026-12-25 01:00+00',1,'Pune DC',false,'2026-12-25 01:01+00'),
 ('E9','SHP-4','DEPARTED','2026-12-25 01:20+00',1,'Pune DC',false,'2026-12-25 01:21+00'),
 ('E10','SHP-4','ARRIVED','2026-12-25 07:00+00',1,'Kolhapur Lab',false,'2026-12-25 07:01+00'),
 ('E11','SHP-4','ARRIVED','2026-12-25 07:00+00',1,'Kolhapur Lab',true,'2026-12-25 07:05+00');

INSERT INTO sensor_readings
(device_id,shipment_id,measured_at,revision_no,temperature_c,battery_pct,is_tombstone,ingested_at)
VALUES
 ('D-1','SHP-1','2026-12-25 03:00+00',1,4.0,98,false,'2026-12-25 03:01+00'),
 ('D-1','SHP-1','2026-12-25 04:00+00',1,5.0,97,false,'2026-12-25 04:01+00'),
 ('D-1','SHP-1','2026-12-25 05:00+00',1,9.5,96,false,'2026-12-25 05:01+00'),
 ('D-1','SHP-1','2026-12-25 05:00+00',2,7.5,96,false,'2026-12-25 05:15+00'),
 ('D-1','SHP-1','2026-12-25 06:00+00',1,6.0,95,false,'2026-12-25 06:01+00'),
 ('D-2','SHP-2','2026-12-25 04:00+00',1,5.0,88,false,'2026-12-25 04:01+00'),
 ('D-2','SHP-2','2026-12-25 05:00+00',1,8.8,86,false,'2026-12-25 05:01+00'),
 ('D-2','SHP-2','2026-12-25 06:00+00',1,10.2,84,false,'2026-12-25 06:01+00'),
 ('D-2','SHP-2','2026-12-25 07:00+00',1,9.7,82,false,'2026-12-25 07:01+00'),
 ('D-3','SHP-3','2026-12-25 01:00+00',1,3.5,95,false,'2026-12-25 01:01+00'),
 ('D-3','SHP-3','2026-12-25 05:00+00',1,4.0,93,false,'2026-12-25 05:01+00'),
 ('D-3','SHP-3','2026-12-25 09:00+00',1,4.5,91,false,'2026-12-25 09:01+00'),
 ('D-4','SHP-4','2026-12-25 02:00+00',1,18.0,99,false,'2026-12-25 02:01+00'),
 ('D-4','SHP-4','2026-12-25 04:00+00',1,19.0,98,false,'2026-12-25 04:01+00');

INSERT INTO recall_notices VALUES
 ('RC-7','VAX-A','LOT-102','2026-12-25 06:00+00','Quality investigation hold');

INSERT INTO delivery_checks VALUES
 ('C-1','SHP-1','2026-12-25 08:00+00',true,true,true),
 ('C-2','SHP-3','2026-12-25 11:00+00',true,false,true),
 ('C-3','SHP-4','2026-12-25 07:00+00',true,true,false);

-- Q1. Canonicalize custody events, including duplicate deliveries and tombstones.
-- Keep the highest revision; latest ingestion breaks ties. Filter tombstones
-- only after ranking so a deleted winner does not resurrect an older event.
WITH ranked AS (
 SELECT e.*, ROW_NUMBER() OVER (
   PARTITION BY source_event_id
   ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
 ) rn
 FROM custody_events e
)
SELECT source_event_id, shipment_id, event_type, event_at, location
FROM ranked
WHERE rn=1 AND NOT is_tombstone
ORDER BY shipment_id,event_at;
-- Optimization: rank the narrow event stream once; do not DISTINCT away
-- legitimate same-time events that have different source_event_id values.

-- Q2. Canonicalize sensor readings and identify temperature excursions.
-- Compare each winning reading with the product's allowed temperature band.
WITH ranked AS (
 SELECT r.*, ROW_NUMBER() OVER (
   PARTITION BY device_id, shipment_id, measured_at
   ORDER BY revision_no DESC, ingested_at DESC, reading_id DESC
 ) rn
 FROM sensor_readings r
), canonical AS (
 SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone
)
SELECT c.shipment_id,c.device_id,c.measured_at,c.temperature_c,
       p.min_temp_c,p.max_temp_c,
       CASE WHEN c.temperature_c NOT BETWEEN p.min_temp_c AND p.max_temp_c
            THEN 'EXCURSION' ELSE 'IN_RANGE' END AS reading_status
FROM canonical c
JOIN shipments s USING (shipment_id)
JOIN lots l USING (lot_id)
JOIN products p USING (product_id)
ORDER BY c.shipment_id,c.measured_at;
-- Optimization: join product limits after revision filtering to reduce rows
-- entering joins; keep thresholds in product metadata, not hard-coded CASEs.

-- Q3. Calculate excursion episodes and duration between observations.
-- Mark contiguous out-of-range observations as episodes per shipment/device.
-- The duration is an observed-sample span, not proof of continuous exposure.
WITH ranked AS (
 SELECT r.*, ROW_NUMBER() OVER (
   PARTITION BY device_id,shipment_id,measured_at
   ORDER BY revision_no DESC,ingested_at DESC,reading_id DESC
 ) rn FROM sensor_readings r
), c AS (
 SELECT r.*,p.min_temp_c,p.max_temp_c,
        (r.temperature_c NOT BETWEEN p.min_temp_c AND p.max_temp_c) AS outside
 FROM ranked r JOIN shipments s USING(shipment_id)
 JOIN lots l USING(lot_id) JOIN products p USING(product_id)
 WHERE rn=1 AND NOT is_tombstone
), marked AS (
 SELECT *, CASE WHEN outside AND NOT COALESCE(LAG(outside) OVER w,false)
                THEN 1 ELSE 0 END AS new_episode
 FROM c
 WINDOW w AS(PARTITION BY shipment_id,device_id ORDER BY measured_at)
), grouped AS (
 SELECT *, SUM(new_episode) OVER(
   PARTITION BY shipment_id,device_id ORDER BY measured_at
 ) AS episode_id
 FROM marked
)
SELECT shipment_id,device_id,episode_id,
       MIN(measured_at) AS first_outside_sample,
       MAX(measured_at) AS last_outside_sample,
       COUNT(*) AS outside_samples
FROM grouped WHERE outside
GROUP BY shipment_id,device_id,episode_id
ORDER BY shipment_id,device_id,episode_id;
-- Optimization: a running episode key avoids a quadratic self-join. For a
-- formal exposure duration, define interpolation and missing-sample policy.

-- Q4. Measure telemetry coverage and maximum sampling gap.
-- Generate expected hourly slots between dispatch and receipt/current cutoff.
-- Left join canonical readings so missing slots remain visible.
WITH RECURSIVE slots AS (
 SELECT s.shipment_id,s.dispatched_at AS slot_at,
        COALESCE(s.received_at, TIMESTAMPTZ '2026-12-25 12:00+00') AS cutoff_at
 FROM shipments s
 UNION ALL
 SELECT shipment_id,slot_at+INTERVAL '1 hour',cutoff_at
 FROM slots WHERE slot_at+INTERVAL '1 hour'<=cutoff_at
), ranked AS (
 SELECT r.*,ROW_NUMBER() OVER(
   PARTITION BY device_id,shipment_id,measured_at
   ORDER BY revision_no DESC,ingested_at DESC,reading_id DESC
 ) rn FROM sensor_readings r
), canonical AS (
 SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone
)
SELECT sl.shipment_id,COUNT(*) AS expected_slots,
       COUNT(c.reading_id) AS observed_slots,
       ROUND(100.0*COUNT(c.reading_id)/NULLIF(COUNT(*),0),2) AS coverage_pct
FROM slots sl
LEFT JOIN canonical c
 ON c.shipment_id=sl.shipment_id AND c.measured_at=sl.slot_at
GROUP BY sl.shipment_id
ORDER BY sl.shipment_id;
-- Optimization: create only the bounded expected time grid, then left join
-- canonical observations. For long histories, use generate_series and bound
-- the interval before expansion; avoid unbounded recursive slot generation.

-- Q5. Build shipment chain-of-custody timeline and transit duration.
-- Use canonical events, ordered event sequence and LEAD to derive stage spans.
WITH ranked AS (
 SELECT e.*,ROW_NUMBER() OVER(
   PARTITION BY source_event_id
   ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
 ) rn FROM custody_events e
), c AS (
 SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone
)
SELECT shipment_id,event_type,event_at,location,
       LEAD(event_type) OVER w AS next_event,
       LEAD(event_at) OVER w AS next_event_at,
       EXTRACT(EPOCH FROM (LEAD(event_at) OVER w-event_at))/60
         AS minutes_to_next_event
FROM c
WINDOW w AS(PARTITION BY shipment_id ORDER BY event_at,event_id)
ORDER BY shipment_id,event_at;
-- Optimization: LEAD computes adjacent stage boundaries in one ordered pass.
-- Use a deterministic tie-breaker where multiple events share a timestamp.

-- Q6. Flag shipments requiring quarantine or quality review.
-- Combine excursion presence, telemetry coverage, recall applicability and
-- delivery-check failures. This is an operational screening example only.
WITH ranked AS (
 SELECT r.*,ROW_NUMBER() OVER(
   PARTITION BY device_id,shipment_id,measured_at
   ORDER BY revision_no DESC,ingested_at DESC,reading_id DESC
 ) rn FROM sensor_readings r
), canonical AS (
 SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone
), sensor_flags AS (
 SELECT c.shipment_id,
        BOOL_OR(c.temperature_c NOT BETWEEN p.min_temp_c AND p.max_temp_c) excursion,
        COUNT(*) readings
 FROM canonical c JOIN shipments s USING(shipment_id)
 JOIN lots l USING(lot_id) JOIN products p USING(product_id)
 GROUP BY c.shipment_id
)
SELECT s.shipment_id,
       COALESCE(sf.excursion,false) AS has_excursion,
       (rn.notice_id IS NOT NULL) AS recall_hold,
       (dc.seal_intact IS FALSE OR dc.packaging_intact IS FALSE
        OR dc.logger_present IS FALSE) AS delivery_check_failed,
       CASE WHEN rn.notice_id IS NOT NULL THEN 'RECALL_HOLD'
            WHEN COALESCE(sf.excursion,false) THEN 'QUALITY_REVIEW'
            WHEN dc.check_id IS NULL THEN 'MISSING_DELIVERY_CHECK'
            WHEN NOT dc.seal_intact OR NOT dc.packaging_intact OR NOT dc.logger_present
              THEN 'PACKAGING_OR_LOGGER_REVIEW'
            ELSE 'NO_RULE_TRIGGER' END AS recommended_queue
FROM shipments s JOIN lots l USING(lot_id)
LEFT JOIN sensor_flags sf USING(shipment_id)
LEFT JOIN recall_notices rn
 ON rn.product_id=l.product_id
 AND (rn.lot_id IS NULL OR rn.lot_id=l.lot_id)
 AND rn.effective_at<=COALESCE(s.received_at,TIMESTAMPTZ '2026-12-26 00:00+00')
LEFT JOIN delivery_checks dc USING(shipment_id)
ORDER BY s.shipment_id;
-- Optimization: reduce raw telemetry to one row per shipment before joining
-- other one-to-many sources; production rules should preserve all notice/check
-- records explicitly rather than assuming a single matching row.

-- Q7. Identify lots approaching expiry while still in the distribution network.
-- Use a parameterized as-of date and a sargable range predicate.
SELECT l.lot_id,p.product_name,l.expires_at,s.shipment_id,s.destination,
       (l.expires_at::date-DATE '2026-12-26') AS days_to_expiry
FROM lots l JOIN products p USING(product_id)
JOIN shipments s USING(lot_id)
WHERE l.expires_at >= TIMESTAMPTZ '2026-12-26 00:00+00'
  AND l.expires_at <  TIMESTAMPTZ '2027-01-26 00:00+00'
  AND s.status IN ('in_transit','held')
ORDER BY l.expires_at,s.shipment_id;
-- Optimization: compare the timestamp column to constant bounds rather than
-- wrapping it in DATE()/CAST in the WHERE clause, preserving index eligibility.

-- Q8. Rank carriers by on-time delivery and temperature excursion rate.
-- Treat received shipments with both dispatch and receipt timestamps as the
-- denominator; excursion is computed from canonical telemetry.
WITH ranked AS (
 SELECT r.*,ROW_NUMBER() OVER(
   PARTITION BY device_id,shipment_id,measured_at
   ORDER BY revision_no DESC,ingested_at DESC,reading_id DESC
 ) rn FROM sensor_readings r
), c AS (
 SELECT c.shipment_id,
        BOOL_OR(c.temperature_c NOT BETWEEN p.min_temp_c AND p.max_temp_c) excursion
 FROM ranked c JOIN shipments s USING(shipment_id)
 JOIN lots l USING(lot_id) JOIN products p USING(product_id)
 WHERE rn=1 AND NOT is_tombstone
 GROUP BY c.shipment_id
), carrier_kpi AS (
 SELECT s.carrier,COUNT(*) shipments,
        COUNT(*) FILTER(WHERE s.received_at<=s.dispatched_at+INTERVAL '8 hours') on_time,
        COUNT(*) FILTER(WHERE COALESCE(c.excursion,false)) excursion_shipments
 FROM shipments s LEFT JOIN c USING(shipment_id)
 WHERE s.status='received' AND s.received_at IS NOT NULL
 GROUP BY s.carrier
)
SELECT carrier,shipments,on_time,excursion_shipments,
       ROUND(100.0*on_time/NULLIF(shipments,0),2) on_time_pct,
       ROUND(100.0*excursion_shipments/NULLIF(shipments,0),2) excursion_pct
FROM carrier_kpi ORDER BY on_time_pct DESC,excursion_pct;
-- Optimization: aggregate to shipment grain before carrier aggregation; FILTER
-- avoids separate scans for each conditional KPI.

-- Q9. Find late-arriving telemetry and ingestion lag percentiles.
-- Compare event time with ingestion time and report P50/P95 by device.
SELECT device_id,COUNT(*) readings,
       ROUND(AVG(EXTRACT(EPOCH FROM(ingested_at-measured_at))/60)::numeric,2)
         avg_lag_minutes,
       ROUND((PERCENTILE_CONT(0.50) WITHIN GROUP
         (ORDER BY EXTRACT(EPOCH FROM(ingested_at-measured_at))/60))::numeric,2)
         p50_lag_minutes,
       ROUND((PERCENTILE_CONT(0.95) WITHIN GROUP
         (ORDER BY EXTRACT(EPOCH FROM(ingested_at-measured_at))/60))::numeric,2)
         p95_lag_minutes
FROM sensor_readings
GROUP BY device_id ORDER BY p95_lag_minutes DESC;
-- Optimization: ordered-set aggregates calculate percentile diagnostics in one
-- grouped pass. In production, retain raw arrival timestamps and watermark policy.

-- Q10. Produce a recall traceability manifest for each affected lot.
-- Include every shipment and latest custody location so an operator can
-- identify distribution scope quickly.
WITH notices AS (
 SELECT DISTINCT product_id,lot_id,effective_at
 FROM recall_notices
), ranked_events AS (
 SELECT e.*,ROW_NUMBER() OVER(
   PARTITION BY source_event_id
   ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
 ) rn FROM custody_events e
), latest_location AS (
 SELECT DISTINCT ON(shipment_id)
        shipment_id,event_at,location,event_type
 FROM ranked_events
 WHERE rn=1 AND NOT is_tombstone
 ORDER BY shipment_id,event_at DESC,event_id DESC
)
SELECT n.product_id,l.lot_id,s.shipment_id,s.destination,s.status,
       ll.event_at AS last_custody_event_at,ll.location AS last_known_location,
       ll.event_type AS last_event
FROM notices n JOIN lots l USING(product_id)
JOIN shipments s USING(lot_id)
LEFT JOIN latest_location ll USING(shipment_id)
WHERE n.lot_id IS NULL OR n.lot_id=l.lot_id
ORDER BY l.lot_id,s.shipment_id;
-- Optimization: resolve latest event once per shipment with DISTINCT ON and
-- a matching order; avoid a correlated MAX(timestamp) join that can duplicate
-- rows when timestamps tie. For large systems, persist a maintained event head.

-- Performance lab: candidate indexes; benchmark with representative volume.
CREATE INDEX ix_cc_event_source_revision
 ON custody_events(source_event_id,revision_no DESC,ingested_at DESC,event_id DESC);
CREATE INDEX ix_cc_event_shipment_time
 ON custody_events(shipment_id,event_at DESC)
 INCLUDE(event_type,location,source_event_id,revision_no,is_tombstone);
CREATE INDEX ix_cc_sensor_shipment_time
 ON sensor_readings(shipment_id,measured_at)
 INCLUDE(device_id,temperature_c,battery_pct,revision_no,is_tombstone,ingested_at);
CREATE INDEX ix_cc_sensor_device_revision
 ON sensor_readings(device_id,shipment_id,measured_at,revision_no DESC,ingested_at DESC);
CREATE INDEX ix_cc_shipments_status_dispatch
 ON shipments(status,dispatched_at) INCLUDE(lot_id,carrier,destination);
CREATE INDEX ix_cc_lots_expiry
 ON lots(expires_at) INCLUDE(product_id,lot_id) WHERE released;

-- Performance notes:
-- * Run EXPLAIN (ANALYZE, BUFFERS) before/after each candidate index.
-- * Keep event-time and ingestion-time semantics separate; late data can revise
--   earlier conclusions, so dashboards need explicit watermarks/reprocessing.
-- * Partition high-volume sensor history by measured_at (monthly RANGE) only
--   after validating retention, pruning and cross-partition query patterns.
-- * Consider BRIN on append-correlated measured_at for broad time scans, while
--   retaining B-tree indexes for selective shipment/device lookups.
-- * Do not infer continuous exposure from sparse samples without an agreed
--   interpolation policy; distinguish excursion detection from disposition.
-- * Recall scope must include current and historical custody, transfers,
--   split shipments and returned stock; this compact exercise models shipments.
-- * Enforce idempotent ingestion with stable source keys and transactionally
--   maintained canonical heads when query-time ranking becomes too expensive.
-- * Refresh statistics after bulk loads; inspect sort spills, row-estimate error,
--   heap fetches and buffer reads rather than assuming an index always wins.

-- Expected spot checks:
-- Q1: duplicate E3 appears once; E11 is absent because its winning event is a tombstone.
-- Q2/Q3: SHP-2 has multiple above-range samples; SHP-1's corrected 05:00 value is 7.5.
-- Q6/Q10: LOT-102 / SHP-2 is in recall scope; delivery-check failures are surfaced.
-- Q4: sparse SHP-3 telemetry produces lower hourly coverage than SHP-1.
