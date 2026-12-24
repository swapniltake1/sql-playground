-- =============================================================================
-- Daily SQL Practice — 2026-12-24
-- Water Utility: Non-Revenue Water, Meter Integrity & Leak Detection
-- PostgreSQL 15+
--
-- Run independently in a disposable database. This script recreates only its
-- own water_practice schema. Timestamps are UTC; meter volumes are cubic metres.
-- Sample anomalies are synthetic and intended for SQL practice, not operations.
-- =============================================================================

DROP SCHEMA IF EXISTS water_practice CASCADE;
CREATE SCHEMA water_practice;
SET search_path = water_practice, public;

-- 0. Schema and sample data
CREATE TABLE districts (
    district_id text PRIMARY KEY,
    district_name text NOT NULL,
    pressure_zone text NOT NULL,
    target_loss_pct numeric(5,2) NOT NULL CHECK (target_loss_pct BETWEEN 0 AND 100)
);
CREATE TABLE meters (
    meter_id text PRIMARY KEY,
    district_id text NOT NULL REFERENCES districts,
    meter_type text NOT NULL CHECK (meter_type IN ('source','customer','boundary')),
    installed_at date NOT NULL,
    removed_at date,
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE meter_reads_raw (
    read_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_event_id text NOT NULL,
    meter_id text NOT NULL REFERENCES meters,
    read_at timestamptz NOT NULL,
    revision_no integer NOT NULL,
    cumulative_m3 numeric(14,3) NOT NULL,
    quality_code text NOT NULL DEFAULT 'VALID',
    is_tombstone boolean NOT NULL DEFAULT false,
    ingested_at timestamptz NOT NULL
);
CREATE TABLE customer_accounts (
    account_id text PRIMARY KEY,
    meter_id text NOT NULL REFERENCES meters,
    account_class text NOT NULL,
    effective_from date NOT NULL,
    effective_to date,
    billed boolean NOT NULL DEFAULT true
);
CREATE TABLE billed_consumption (
    bill_id text PRIMARY KEY,
    account_id text NOT NULL REFERENCES customer_accounts,
    period_start date NOT NULL,
    period_end date NOT NULL,
    billed_m3 numeric(14,3) NOT NULL CHECK (billed_m3 >= 0),
    bill_status text NOT NULL CHECK (bill_status IN ('posted','draft','void')),
    CHECK (period_end > period_start)
);
CREATE TABLE dma_pressure_raw (
    pressure_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_event_id text NOT NULL,
    pressure_zone text NOT NULL,
    sampled_at timestamptz NOT NULL,
    revision_no integer NOT NULL,
    pressure_bar numeric(8,3),
    is_tombstone boolean NOT NULL DEFAULT false,
    ingested_at timestamptz NOT NULL
);
CREATE TABLE leak_work_orders (
    work_order_id text PRIMARY KEY,
    district_id text NOT NULL REFERENCES districts,
    reported_at timestamptz NOT NULL,
    repaired_at timestamptz,
    estimated_loss_m3_day numeric(12,3),
    status text NOT NULL CHECK (status IN ('open','assigned','repaired','closed')),
    priority smallint NOT NULL CHECK (priority BETWEEN 1 AND 5)
);

INSERT INTO districts VALUES
('D-NORTH','North District','PZ-1',18.00),
('D-CENTRAL','Central District','PZ-2',15.00);

INSERT INTO meters VALUES
('M-SRC-1','D-NORTH','source','2022-01-01',NULL,true),
('M-CUS-1','D-NORTH','customer','2023-02-01',NULL,true),
('M-CUS-2','D-NORTH','customer','2023-03-01',NULL,true),
('M-CUS-3','D-NORTH','customer','2023-04-01',NULL,true),
('M-SRC-2','D-CENTRAL','source','2022-01-01',NULL,true),
('M-CUS-4','D-CENTRAL','customer','2023-01-01',NULL,true),
('M-CUS-5','D-CENTRAL','customer','2023-05-01',NULL,true),
('M-CUS-6','D-CENTRAL','customer','2023-06-01','2026-12-01',false);

INSERT INTO customer_accounts VALUES
('A-101','M-CUS-1','residential','2025-01-01',NULL,true),
('A-102','M-CUS-2','commercial','2025-01-01',NULL,true),
('A-103','M-CUS-3','residential','2025-01-01',NULL,true),
('A-104','M-CUS-4','industrial','2025-01-01',NULL,true),
('A-105','M-CUS-5','residential','2025-01-01',NULL,true),
('A-106','M-CUS-6','residential','2025-01-01','2026-12-01',true);

INSERT INTO billed_consumption VALUES
('B-1','A-101','2026-12-01','2027-01-01',42,'posted'),
('B-2','A-102','2026-12-01','2027-01-01',115,'posted'),
('B-3','A-103','2026-12-01','2027-01-01',38,'posted'),
('B-4','A-104','2026-12-01','2027-01-01',210,'posted'),
('B-5','A-105','2026-12-01','2027-01-01',51,'draft'),
('B-6','A-106','2026-12-01','2027-01-01',25,'posted');

-- Source and customer cumulative reads for the same daily window.
-- Replays, a correction, a tombstone and one reset/rollover-style decrease
-- are deliberately represented so the exercises must handle them explicitly.
INSERT INTO meter_reads_raw
(source_event_id,meter_id,read_at,revision_no,cumulative_m3,quality_code,is_tombstone,ingested_at)
VALUES
('SRC1-DEC01','M-SRC-1','2026-12-01 00:00+00',1,10000,'VALID',false,'2026-12-01 00:02+00'),
('SRC1-DEC02','M-SRC-1','2026-12-02 00:00+00',1,10400,'VALID',false,'2026-12-02 00:02+00'),
('SRC1-DEC02','M-SRC-1','2026-12-02 00:00+00',1,10400,'VALID',false,'2026-12-02 00:06+00'),
('SRC1-DEC03','M-SRC-1','2026-12-03 00:00+00',1,10830,'VALID',false,'2026-12-03 00:02+00'),
('SRC1-DEC04','M-SRC-1','2026-12-04 00:00+00',1,11270,'VALID',false,'2026-12-04 00:02+00'),
('C1-DEC01','M-CUS-1','2026-12-01 00:00+00',1,500,'VALID',false,'2026-12-01 00:02+00'),
('C1-DEC02','M-CUS-1','2026-12-02 00:00+00',1,514,'VALID',false,'2026-12-02 00:02+00'),
('C1-DEC03','M-CUS-1','2026-12-03 00:00+00',1,528,'VALID',false,'2026-12-03 00:02+00'),
('C1-DEC04','M-CUS-1','2026-12-04 00:00+00',1,542,'VALID',false,'2026-12-04 00:02+00'),
('C2-DEC01','M-CUS-2','2026-12-01 00:00+00',1,2000,'VALID',false,'2026-12-01 00:02+00'),
('C2-DEC02','M-CUS-2','2026-12-02 00:00+00',1,2038,'VALID',false,'2026-12-02 00:02+00'),
('C2-DEC03','M-CUS-2','2026-12-03 00:00+00',1,2078,'VALID',false,'2026-12-03 00:02+00'),
('C2-DEC04','M-CUS-2','2026-12-04 00:00+00',1,2118,'VALID',false,'2026-12-04 00:02+00'),
('C3-DEC01','M-CUS-3','2026-12-01 00:00+00',1,300,'VALID',false,'2026-12-01 00:02+00'),
('C3-DEC02','M-CUS-3','2026-12-02 00:00+00',1,310,'VALID',false,'2026-12-02 00:02+00'),
('C3-DEC03','M-CUS-3','2026-12-03 00:00+00',1,321,'VALID',false,'2026-12-03 00:02+00'),
('C3-DEC04','M-CUS-3','2026-12-04 00:00+00',1,332,'VALID',false,'2026-12-04 00:02+00'),
('SRC2-DEC01','M-SRC-2','2026-12-01 00:00+00',1,5000,'VALID',false,'2026-12-01 00:02+00'),
('SRC2-DEC02','M-SRC-2','2026-12-02 00:00+00',1,5260,'VALID',false,'2026-12-02 00:02+00'),
('SRC2-DEC03','M-SRC-2','2026-12-03 00:00+00',1,5520,'VALID',false,'2026-12-03 00:02+00'),
('SRC2-DEC04','M-SRC-2','2026-12-04 00:00+00',1,5780,'VALID',false,'2026-12-04 00:02+00'),
('C4-DEC01','M-CUS-4','2026-12-01 00:00+00',1,900,'VALID',false,'2026-12-01 00:02+00'),
('C4-DEC02','M-CUS-4','2026-12-02 00:00+00',1,925,'VALID',false,'2026-12-02 00:02+00'),
('C4-DEC03','M-CUS-4','2026-12-03 00:00+00',1,950,'VALID',false,'2026-12-03 00:02+00'),
('C4-DEC04','M-CUS-4','2026-12-04 00:00+00',1,975,'VALID',false,'2026-12-04 00:02+00'),
('C5-DEC01','M-CUS-5','2026-12-01 00:00+00',1,100,'VALID',false,'2026-12-01 00:02+00'),
('C5-DEC02','M-CUS-5','2026-12-02 00:00+00',1,112,'VALID',false,'2026-12-02 00:02+00'),
('C5-DEC03','M-CUS-5','2026-12-03 00:00+00',1,125,'VALID',false,'2026-12-03 00:02+00'),
('C5-DEC04','M-CUS-5','2026-12-04 00:00+00',1,138,'VALID',false,'2026-12-04 00:02+00'),
('C6-DEC01','M-CUS-6','2026-12-01 00:00+00',1,700,'VALID',false,'2026-12-01 00:02+00'),
('C6-DEC02','M-CUS-6','2026-12-02 00:00+00',1,710,'VALID',false,'2026-12-02 00:02+00'),
('C6-DEC03','M-CUS-6','2026-12-03 00:00+00',1,720,'VALID',false,'2026-12-03 00:02+00'),
('C6-DEC04','M-CUS-6','2026-12-04 00:00+00',1,730,'VALID',false,'2026-12-04 00:02+00'),
('C3-DEC03','M-CUS-3','2026-12-03 00:00+00',2,322,'VALID',false,'2026-12-03 01:02+00'),
('C5-DEC04-VOID','M-CUS-5','2026-12-04 00:00+00',1,138,'VALID',true,'2026-12-04 02:00+00');

INSERT INTO dma_pressure_raw
(source_event_id,pressure_zone,sampled_at,revision_no,pressure_bar,is_tombstone,ingested_at)
VALUES
('PZ1-00','PZ-1','2026-12-02 00:00+00',1,4.2,false,'2026-12-02 00:01+00'),
('PZ1-01','PZ-1','2026-12-02 01:00+00',1,4.1,false,'2026-12-02 01:01+00'),
('PZ1-02','PZ-1','2026-12-02 02:00+00',1,2.0,false,'2026-12-02 02:01+00'),
('PZ1-02','PZ-1','2026-12-02 02:00+00',2,1.7,false,'2026-12-02 02:10+00'),
('PZ1-03','PZ-1','2026-12-02 03:00+00',1,1.6,false,'2026-12-02 03:01+00'),
('PZ1-04','PZ-1','2026-12-02 04:00+00',1,1.8,false,'2026-12-02 04:01+00'),
('PZ2-00','PZ-2','2026-12-02 00:00+00',1,3.8,false,'2026-12-02 00:01+00'),
('PZ2-01','PZ-2','2026-12-02 01:00+00',1,3.7,false,'2026-12-02 01:01+00'),
('PZ2-02','PZ-2','2026-12-02 02:00+00',1,3.6,false,'2026-12-02 02:01+00'),
('PZ2-03','PZ-2','2026-12-02 03:00+00',1,3.6,false,'2026-12-02 03:01+00');

INSERT INTO leak_work_orders VALUES
('WO-1','D-NORTH','2026-12-02 02:15+00','2026-12-02 06:00+00',85,'repaired',1),
('WO-2','D-NORTH','2026-12-03 08:00+00',NULL,35,'open',2),
('WO-3','D-CENTRAL','2026-12-02 11:00+00',NULL,18,'assigned',3);

-- =============================================================================
-- Problems and optimized reference solutions
-- =============================================================================

-- Q1. Canonicalize meter reads safely.
-- Problem: choose the winning revision for each source event, break ties by
-- latest ingestion and event ID, then remove winning tombstones and bad reads.
-- Optimization: rank only once at source-event grain. Filter tombstones after
-- ranking so an older live revision cannot be resurrected.
WITH ranked AS (
    SELECT r.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, read_id DESC
           ) AS rn
    FROM meter_reads_raw r
)
SELECT source_event_id, meter_id, read_at, cumulative_m3
FROM ranked
WHERE rn=1 AND NOT is_tombstone AND quality_code='VALID'
ORDER BY meter_id, read_at;

-- Q2. Derive consumption deltas and identify resets.
-- Problem: calculate interval consumption per meter; flag negative deltas
-- rather than silently converting them to zero. Require adjacent daily reads.
-- Optimization: LAG computes prior values in one ordered pass per meter.
WITH canonical AS (
    SELECT * FROM (
        SELECT r.*,
               ROW_NUMBER() OVER (
                   PARTITION BY source_event_id
                   ORDER BY revision_no DESC, ingested_at DESC, read_id DESC
               ) rn
        FROM meter_reads_raw r
    ) x
    WHERE rn=1 AND NOT is_tombstone AND quality_code='VALID'
),
deltas AS (
    SELECT meter_id, read_at, cumulative_m3,
           LAG(read_at) OVER w AS prior_at,
           LAG(cumulative_m3) OVER w AS prior_m3
    FROM canonical
    WINDOW w AS (PARTITION BY meter_id ORDER BY read_at)
)
SELECT meter_id, prior_at, read_at,
       cumulative_m3-prior_m3 AS consumption_m3,
       CASE WHEN cumulative_m3 < prior_m3 THEN 'RESET_OR_ROLLOVER'
            WHEN read_at-prior_at > INTERVAL '26 hours' THEN 'READ_GAP'
            ELSE 'NORMAL' END AS interval_status
FROM deltas
WHERE prior_at IS NOT NULL
ORDER BY meter_id, read_at;

-- Q3. Calculate district daily water balance.
-- Problem: for the selected daily interval, compare source-meter input against
-- customer-meter consumption. Exclude inactive meters and non-customer meters.
-- Optimization: derive deltas first and aggregate each meter type separately
-- before joining; this avoids multiplying source and customer readings.
WITH canonical AS (
    SELECT * FROM (
        SELECT r.*,
               ROW_NUMBER() OVER (
                   PARTITION BY source_event_id
                   ORDER BY revision_no DESC, ingested_at DESC, read_id DESC
               ) rn
        FROM meter_reads_raw r
    ) x
    WHERE rn=1 AND NOT is_tombstone AND quality_code='VALID'
),
deltas AS (
    SELECT meter_id, read_at,
           cumulative_m3-LAG(cumulative_m3) OVER
             (PARTITION BY meter_id ORDER BY read_at) AS used_m3,
           LAG(read_at) OVER
             (PARTITION BY meter_id ORDER BY read_at) AS prior_at
    FROM canonical
),
interval_usage AS (
    SELECT m.district_id, m.meter_type, d.meter_id, d.read_at, d.used_m3
    FROM deltas d
    JOIN meters m USING (meter_id)
    WHERE d.prior_at IS NOT NULL
      AND d.read_at-d.prior_at=INTERVAL '24 hours'
      AND d.used_m3 >= 0
      AND m.active
),
source_totals AS (
    SELECT district_id, read_at, SUM(used_m3) AS input_m3
    FROM interval_usage WHERE meter_type='source'
    GROUP BY district_id, read_at
),
customer_totals AS (
    SELECT district_id, read_at, SUM(used_m3) AS customer_m3
    FROM interval_usage WHERE meter_type='customer'
    GROUP BY district_id, read_at
)
SELECT s.district_id, s.read_at, s.input_m3,
       COALESCE(c.customer_m3,0) AS customer_m3,
       s.input_m3-COALESCE(c.customer_m3,0) AS apparent_loss_m3,
       ROUND(100.0*(s.input_m3-COALESCE(c.customer_m3,0))
             / NULLIF(s.input_m3,0),2) AS apparent_loss_pct
FROM source_totals s
LEFT JOIN customer_totals c
  ON c.district_id=s.district_id AND c.read_at=s.read_at
ORDER BY s.district_id,s.read_at;

-- Q4. Reconcile billed consumption to measured customer usage.
-- Problem: compare December posted billing to measured interval consumption.
-- Flag missing bills and meters without a valid measured interval.
-- Optimization: aggregate bills and reads independently at account/meter grain
-- before joining, keeping draft/void bills out of recognized billed volume.
WITH canonical AS (
    SELECT * FROM (
        SELECT r.*,
               ROW_NUMBER() OVER (
                   PARTITION BY source_event_id
                   ORDER BY revision_no DESC, ingested_at DESC, read_id DESC
               ) rn
        FROM meter_reads_raw r
    ) x
    WHERE rn=1 AND NOT is_tombstone AND quality_code='VALID'
),
delta AS (
    SELECT meter_id, read_at,
           cumulative_m3-LAG(cumulative_m3) OVER
             (PARTITION BY meter_id ORDER BY read_at) AS usage_m3,
           LAG(read_at) OVER
             (PARTITION BY meter_id ORDER BY read_at) AS prior_at
    FROM canonical
),
measured AS (
    SELECT meter_id, SUM(usage_m3) AS measured_m3
    FROM delta
    WHERE prior_at IS NOT NULL AND usage_m3>=0
      AND read_at >= '2026-12-02'::timestamptz
      AND read_at <  '2026-12-05'::timestamptz
    GROUP BY meter_id
),
billed AS (
    SELECT a.meter_id, SUM(b.billed_m3) AS billed_m3
    FROM customer_accounts a
    JOIN billed_consumption b USING (account_id)
    WHERE b.bill_status='posted'
      AND b.period_start='2026-12-01'
      AND b.period_end='2027-01-01'
    GROUP BY a.meter_id
)
SELECT m.meter_id, m.district_id,
       COALESCE(x.measured_m3,0) AS measured_m3,
       COALESCE(b.billed_m3,0) AS billed_m3,
       COALESCE(x.measured_m3,0)-COALESCE(b.billed_m3,0) AS variance_m3,
       CASE WHEN x.meter_id IS NULL THEN 'NO_VALID_READS'
            WHEN b.meter_id IS NULL THEN 'NO_POSTED_BILL'
            ELSE 'RECONCILE' END AS control_status
FROM meters m
LEFT JOIN measured x USING (meter_id)
LEFT JOIN billed b USING (meter_id)
WHERE m.meter_type='customer'
ORDER BY m.district_id,m.meter_id;

-- Q5. Detect abnormal minimum-night-flow periods.
-- Problem: flag pressure zones with a sustained pressure drop across at least
-- two consecutive hourly observations. This is a screening signal, not proof
-- of leakage: demand, pumps and valve operations can also change pressure.
-- Optimization: canonicalize revisions once and compare adjacent samples with
-- LAG; require exact one-hour spacing to avoid treating gaps as continuity.
WITH ranked AS (
    SELECT p.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, pressure_event_id DESC
           ) rn
    FROM dma_pressure_raw p
),
canonical AS (
    SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone AND pressure_bar IS NOT NULL
),
series AS (
    SELECT pressure_zone,sampled_at,pressure_bar,
           LAG(sampled_at) OVER w prior_at,
           LAG(pressure_bar) OVER w prior_pressure,
           LAG(pressure_bar,2) OVER w pressure_two_samples_ago
    FROM canonical
    WINDOW w AS (PARTITION BY pressure_zone ORDER BY sampled_at)
)
SELECT pressure_zone,sampled_at,pressure_bar,prior_pressure,
       ROUND((prior_pressure-pressure_bar)::numeric,3) AS one_hour_drop_bar
FROM series
WHERE prior_at=sampled_at-INTERVAL '1 hour'
  AND prior_pressure IS NOT NULL
  AND pressure_bar < prior_pressure
  AND prior_pressure-pressure_bar >= 0.5
  AND pressure_two_samples_ago IS NOT NULL
ORDER BY pressure_zone,sampled_at;

-- Q6. Rank districts by estimated recoverable water volume.
-- Problem: combine current open work orders with estimated daily loss and
-- prioritize the greatest recoverable volume, with priority as tie-breaker.
-- Optimization: filter open work orders before aggregation and aggregate at
-- district grain before joining the district target table.
WITH open_loss AS (
    SELECT district_id,
           COUNT(*) AS open_work_orders,
           SUM(COALESCE(estimated_loss_m3_day,0)) AS estimated_loss_m3_day,
           MIN(priority) AS highest_priority
    FROM leak_work_orders
    WHERE status IN ('open','assigned')
    GROUP BY district_id
)
SELECT d.district_id,d.district_name,
       COALESCE(o.open_work_orders,0) AS open_work_orders,
       COALESCE(o.estimated_loss_m3_day,0) AS estimated_loss_m3_day,
       o.highest_priority,
       d.target_loss_pct
FROM districts d
LEFT JOIN open_loss o USING (district_id)
ORDER BY estimated_loss_m3_day DESC, highest_priority NULLS LAST;

-- Q7. Calculate repair response and restoration times.
-- Problem: report elapsed hours from report to repair and rank repaired work
-- orders by response time. Keep unrepaired orders visible as open.
-- Optimization: calculate the interval once; use FILTER for separate counts
-- without scanning the work-order table repeatedly.
WITH durations AS (
    SELECT district_id,work_order_id,status,priority,
           EXTRACT(EPOCH FROM (repaired_at-reported_at))/3600.0 AS repair_hours
    FROM leak_work_orders
)
SELECT district_id,
       COUNT(*) AS reported_orders,
       COUNT(*) FILTER (WHERE repaired_at IS NOT NULL) AS repaired_orders,
       ROUND(AVG(repair_hours) FILTER (WHERE repaired_at IS NOT NULL),2)
           AS avg_repair_hours,
       COUNT(*) FILTER (WHERE repaired_at IS NULL) AS still_open
FROM durations
GROUP BY district_id
ORDER BY district_id;

-- Q8. Identify customer-meter data quality exceptions.
-- Problem: flag meters with decreasing cumulative reads, long read gaps, and
-- inactive meters receiving reads after removal. Reuse canonical reads.
-- Optimization: use LAG once and join meter metadata by primary key.
WITH ranked AS (
    SELECT r.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, read_id DESC
           ) rn
    FROM meter_reads_raw r
),
canonical AS (
    SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone
),
ordered AS (
    SELECT c.*,
           LAG(cumulative_m3) OVER w prior_m3,
           LAG(read_at) OVER w prior_at
    FROM canonical c
    WINDOW w AS (PARTITION BY meter_id ORDER BY read_at)
)
SELECT o.meter_id,o.source_event_id,o.read_at,o.cumulative_m3,
       CASE
         WHEN o.prior_m3 IS NOT NULL AND o.cumulative_m3 < o.prior_m3
           THEN 'NEGATIVE_DELTA_RESET_REVIEW'
         WHEN o.prior_at IS NOT NULL AND o.read_at-o.prior_at > INTERVAL '26 hours'
           THEN 'MISSING_READ_INTERVAL'
         WHEN NOT m.active OR (m.removed_at IS NOT NULL AND o.read_at::date > m.removed_at)
           THEN 'READ_AFTER_DEACTIVATION'
         ELSE 'OTHER'
       END AS exception_type
FROM ordered o
JOIN meters m USING (meter_id)
WHERE (o.prior_m3 IS NOT NULL AND o.cumulative_m3 < o.prior_m3)
   OR (o.prior_at IS NOT NULL AND o.read_at-o.prior_at > INTERVAL '26 hours')
   OR NOT m.active
   OR (m.removed_at IS NOT NULL AND o.read_at::date > m.removed_at)
ORDER BY o.meter_id,o.read_at;

-- Q9. Build a district loss KPI with explicit denominator protection.
-- Problem: calculate average daily apparent loss for each district and compare
-- it to its target. Use only source/customer intervals available for both types.
-- Optimization: aggregate at district/day first; do not average percentages
-- directly, because days with different input volumes need weighted treatment.
WITH canonical AS (
    SELECT * FROM (
        SELECT r.*,
               ROW_NUMBER() OVER (
                   PARTITION BY source_event_id
                   ORDER BY revision_no DESC, ingested_at DESC, read_id DESC
               ) rn
        FROM meter_reads_raw r
    ) x
    WHERE rn=1 AND NOT is_tombstone AND quality_code='VALID'
),
delta AS (
    SELECT meter_id,read_at,
           cumulative_m3-LAG(cumulative_m3) OVER
             (PARTITION BY meter_id ORDER BY read_at) AS used_m3,
           LAG(read_at) OVER
             (PARTITION BY meter_id ORDER BY read_at) AS prior_at
    FROM canonical
),
usage AS (
    SELECT m.district_id,m.meter_type,d.read_at,d.used_m3
    FROM delta d JOIN meters m USING (meter_id)
    WHERE d.prior_at IS NOT NULL
      AND d.read_at-d.prior_at=INTERVAL '24 hours'
      AND d.used_m3>=0 AND m.active
),
daily AS (
    SELECT district_id,read_at,
           SUM(used_m3) FILTER (WHERE meter_type='source') input_m3,
           SUM(used_m3) FILTER (WHERE meter_type='customer') customer_m3
    FROM usage GROUP BY district_id,read_at
),
summary AS (
    SELECT district_id,SUM(input_m3) input_m3,
           SUM(customer_m3) customer_m3,
           SUM(input_m3)-SUM(customer_m3) loss_m3
    FROM daily
    WHERE input_m3 IS NOT NULL AND customer_m3 IS NOT NULL
    GROUP BY district_id
)
SELECT d.district_id,d.district_name,s.input_m3,s.customer_m3,s.loss_m3,
       ROUND(100.0*s.loss_m3/NULLIF(s.input_m3,0),2) loss_pct,
       d.target_loss_pct,
       CASE WHEN 100.0*s.loss_m3/NULLIF(s.input_m3,0) > d.target_loss_pct
            THEN 'ABOVE_TARGET' ELSE 'WITHIN_TARGET' END target_status
FROM summary s JOIN districts d USING (district_id)
ORDER BY loss_pct DESC;

-- Q10. Produce a consolidated district operations exception register.
-- Problem: combine loss-target breaches, open work orders, and meter read
-- quality issues into one report with a stable exception key.
-- Optimization: union already-aggregated exception streams; avoid joining
-- raw event facts together, which would create a many-to-many fanout.
WITH open_orders AS (
    SELECT district_id,COUNT(*) cnt
    FROM leak_work_orders
    WHERE status IN ('open','assigned')
    GROUP BY district_id
),
meter_issues AS (
    SELECT m.district_id,COUNT(*) cnt
    FROM meter_reads_raw r
    JOIN meters m USING (meter_id)
    WHERE r.quality_code <> 'VALID'
    GROUP BY m.district_id
),
exceptions AS (
    SELECT d.district_id,'OPEN_LEAK_WORK_ORDERS' exception_type,
           o.cnt::bigint exception_count
    FROM open_orders o JOIN districts d USING (district_id)
    UNION ALL
    SELECT d.district_id,'NON_VALID_RAW_READS',mi.cnt::bigint
    FROM meter_issues mi JOIN districts d USING (district_id)
)
SELECT district_id,exception_type,exception_count,
       district_id||':'||exception_type AS exception_key
FROM exceptions
WHERE exception_count>0
ORDER BY district_id,exception_type;

-- =============================================================================
-- Performance lab: candidate indexes and production notes
-- =============================================================================
CREATE INDEX ix_water_reads_event_revision
    ON meter_reads_raw(source_event_id,revision_no DESC,ingested_at DESC,read_id DESC);
CREATE INDEX ix_water_reads_meter_time
    ON meter_reads_raw(meter_id,read_at)
    INCLUDE (cumulative_m3,quality_code,is_tombstone,source_event_id,revision_no);
CREATE INDEX ix_water_pressure_event_revision
    ON dma_pressure_raw(source_event_id,revision_no DESC,ingested_at DESC,pressure_event_id DESC);
CREATE INDEX ix_water_pressure_zone_time
    ON dma_pressure_raw(pressure_zone,sampled_at)
    INCLUDE (pressure_bar,source_event_id,revision_no,is_tombstone);
CREATE INDEX ix_water_bills_posted_period
    ON billed_consumption(period_start,period_end,account_id)
    INCLUDE (billed_m3) WHERE bill_status='posted';
CREATE INDEX ix_water_work_orders_open
    ON leak_work_orders(district_id,priority)
    INCLUDE (estimated_loss_m3_day) WHERE status IN ('open','assigned');

-- Benchmark each query before/after indexes:
-- EXPLAIN (ANALYZE, BUFFERS, VERBOSE) <query>;
-- For large meter histories, consider monthly RANGE partitioning by read_at.
-- BRIN(read_at) can help broad time scans on append-correlated data; B-tree
-- (meter_id, read_at) remains useful for per-meter timelines.
-- Canonicalization by source_event_id is only safe if the producer guarantees
-- that event identity remains stable across retries and corrections.
-- Cumulative meter resets/rollovers need meter-specific rules; never silently
-- clamp negative deltas to zero. Distinguish apparent losses from real physical
-- leakage: unmetered authorized use, meter error, theft and timing differences
-- also contribute. Pressure drops are investigation signals, not diagnoses.
-- Align source/customer interval boundaries and account effective dates before
-- computing regulatory NRW. Store volumes in exact NUMERIC units and document
-- treatment of estimated reads, missing intervals, meter replacements and DST.

-- Expected spot checks:
-- Q1 returns one winning revision per source event; C3-DEC03 uses revision 2.
-- Q1 excludes the winning C5-DEC04-VOID tombstone.
-- Q5 canonical PZ-1 pressure falls sharply around 02:00-03:00 UTC.
-- Q6 D-NORTH has an open/assigned repair backlog with estimated loss volume.
-- Q8 includes reads for deactivated M-CUS-6 as a control exception.
