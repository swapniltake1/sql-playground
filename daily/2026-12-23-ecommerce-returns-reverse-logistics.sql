-- =============================================================================
-- Daily SQL Practice — 2026-12-23
-- E-commerce Returns, Refund Controls & Reverse Logistics Analytics
-- PostgreSQL 14+
--
-- Run in a disposable database. The script recreates only its own schema.
-- Dataset includes partial returns, replayed/corrected events, inspection
-- outcomes, delayed refunds, restock decisions, and intentionally bad records.
-- =============================================================================

DROP SCHEMA IF EXISTS returns_practice CASCADE;
CREATE SCHEMA returns_practice;
SET search_path = returns_practice, public;

-- 0. Setup and realistic synthetic data
CREATE TABLE customers (
    customer_id bigint PRIMARY KEY,
    customer_segment text NOT NULL
);
CREATE TABLE orders (
    order_id bigint PRIMARY KEY,
    customer_id bigint NOT NULL REFERENCES customers,
    ordered_at timestamptz NOT NULL,
    currency char(3) NOT NULL,
    order_status text NOT NULL
);
CREATE TABLE order_lines (
    order_line_id bigint PRIMARY KEY,
    order_id bigint NOT NULL REFERENCES orders,
    sku text NOT NULL,
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price numeric(12,2) NOT NULL CHECK (unit_price >= 0),
    warehouse_id text NOT NULL
);
CREATE TABLE return_events (
    event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_event_id text NOT NULL,
    return_id text NOT NULL,
    order_line_id bigint NOT NULL REFERENCES order_lines,
    event_type text NOT NULL CHECK (event_type IN
       ('REQUESTED','APPROVED','RECEIVED','INSPECTED','REFUND_ISSUED','CANCELLED')),
    event_at timestamptz NOT NULL,
    revision_no integer NOT NULL DEFAULT 1,
    is_tombstone boolean NOT NULL DEFAULT false,
    reason_code text,
    ingested_at timestamptz NOT NULL
);
CREATE TABLE inspections (
    inspection_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    return_id text NOT NULL,
    inspected_at timestamptz NOT NULL,
    disposition text NOT NULL CHECK (disposition IN
       ('RESTOCK','REPAIR','REFURBISH','SCRAP','QUARANTINE')),
    condition_code text NOT NULL,
    revision_no integer NOT NULL DEFAULT 1,
    ingested_at timestamptz NOT NULL
);
CREATE TABLE refunds (
    refund_id text PRIMARY KEY,
    return_id text NOT NULL,
    amount numeric(12,2) NOT NULL CHECK (amount >= 0),
    currency char(3) NOT NULL,
    issued_at timestamptz,
    refund_status text NOT NULL CHECK (refund_status IN
       ('PENDING','SUBMITTED','SETTLED','FAILED','VOIDED'))
);
CREATE TABLE warehouse_inventory (
    warehouse_id text NOT NULL,
    sku text NOT NULL,
    on_hand integer NOT NULL,
    reserved integer NOT NULL DEFAULT 0,
    PRIMARY KEY (warehouse_id,sku),
    CHECK (on_hand >= 0 AND reserved >= 0 AND reserved <= on_hand)
);

INSERT INTO customers VALUES
(1,'LOYAL'),(2,'STANDARD'),(3,'MARKETPLACE'),(4,'LOYAL');
INSERT INTO orders VALUES
(1001,1,'2026-12-01 10:00+00','USD','DELIVERED'),
(1002,2,'2026-12-02 12:00+00','USD','DELIVERED'),
(1003,3,'2026-12-03 09:00+00','USD','DELIVERED'),
(1004,4,'2026-12-04 15:00+00','USD','DELIVERED');
INSERT INTO order_lines VALUES
(11,1001,'HEADSET-X',2,80.00,'WH-EAST'),
(12,1001,'CABLE-C',1,15.00,'WH-EAST'),
(21,1002,'CAMERA-M',1,420.00,'WH-WEST'),
(31,1003,'SHOES-R',1,95.00,'WH-EAST'),
(41,1004,'WATCH-Q',1,160.00,'WH-WEST');

-- Event revisions: source event R11-REQ is replayed; R21-REC is corrected;
-- R31-CANCEL is a tombstone and must suppress its prior version.
INSERT INTO return_events
(source_event_id,return_id,order_line_id,event_type,event_at,revision_no,is_tombstone,reason_code,ingested_at)
VALUES
('R11-REQ','R-11',11,'REQUESTED','2026-12-05 08:00+00',1,false,'DAMAGED','2026-12-05 08:01+00'),
('R11-REQ','R-11',11,'REQUESTED','2026-12-05 08:00+00',1,false,'DAMAGED','2026-12-05 08:04+00'),
('R11-APP','R-11',11,'APPROVED','2026-12-05 12:00+00',1,false,'DAMAGED','2026-12-05 12:01+00'),
('R11-REC','R-11',11,'RECEIVED','2026-12-08 09:00+00',1,false,NULL,'2026-12-08 09:01+00'),
('R21-REQ','R-21',21,'REQUESTED','2026-12-06 10:00+00',1,false,'CHANGED_MIND','2026-12-06 10:01+00'),
('R21-APP','R-21',21,'APPROVED','2026-12-06 13:00+00',1,false,'CHANGED_MIND','2026-12-06 13:01+00'),
('R21-REC','R-21',21,'RECEIVED','2026-12-10 11:00+00',1,false,NULL,'2026-12-10 11:01+00'),
('R21-REC','R-21',21,'RECEIVED','2026-12-10 10:30+00',2,false,NULL,'2026-12-10 12:00+00'),
('R31-REQ','R-31',31,'REQUESTED','2026-12-07 08:00+00',1,false,'SIZE','2026-12-07 08:01+00'),
('R31-CANCEL','R-31',31,'CANCELLED','2026-12-07 10:00+00',1,false,NULL,'2026-12-07 10:01+00'),
('R31-CANCEL','R-31',31,'CANCELLED','2026-12-07 10:00+00',2,true,NULL,'2026-12-07 10:05+00'),
('R41-REQ','R-41',41,'REQUESTED','2026-12-08 08:00+00',1,false,'NOT_AS_DESCRIBED','2026-12-08 08:01+00'),
('R41-APP','R-41',41,'APPROVED','2026-12-08 09:00+00',1,false,'NOT_AS_DESCRIBED','2026-12-08 09:01+00'),
('R41-REC','R-41',41,'RECEIVED','2026-12-12 09:00+00',1,false,NULL,'2026-12-12 09:01+00'),
('R41-INSP','R-41',41,'INSPECTED','2026-12-12 14:00+00',1,false,NULL,'2026-12-12 14:01+00');

INSERT INTO inspections(return_id,inspected_at,disposition,condition_code,revision_no,ingested_at) VALUES
('R-11','2026-12-08 12:00+00','SCRAP','BROKEN',1,'2026-12-08 12:01+00'),
('R-21','2026-12-10 14:00+00','RESTOCK','SEALED',1,'2026-12-10 14:01+00'),
('R-41','2026-12-12 14:00+00','REPAIR','MINOR_FAULT',1,'2026-12-12 14:01+00'),
('R-41','2026-12-12 14:00+00','RESTOCK','SEALED',2,'2026-12-12 15:00+00');

INSERT INTO refunds VALUES
('RF-11','R-11',160.00,'USD','2026-12-09 10:00+00','SETTLED'),
('RF-21','R-21',420.00,'USD',NULL,'PENDING'),
('RF-41','R-41',160.00,'USD','2026-12-13 10:00+00','FAILED');
INSERT INTO warehouse_inventory VALUES
('WH-EAST','HEADSET-X',4,1),('WH-EAST','SHOES-R',8,2),
('WH-WEST','CAMERA-M',3,1),('WH-WEST','WATCH-Q',2,0);

-- Q1. Canonicalize return events by source_event_id.
-- Problem: choose highest revision, then latest ingestion and event_id; only
-- after selecting the winning revision should tombstones be excluded.
-- Optimization: deterministic ROW_NUMBER removes replay fanout in one pass.
WITH ranked AS (
  SELECT e.*,
         ROW_NUMBER() OVER (
           PARTITION BY source_event_id
           ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
         ) AS rn
  FROM return_events e
)
SELECT source_event_id,return_id,order_line_id,event_type,event_at,reason_code
FROM ranked
WHERE rn=1 AND NOT is_tombstone
ORDER BY return_id,event_at;

-- Q2. Build one lifecycle summary per return.
-- Problem: report first request, latest approved/received/inspected milestones,
-- and cancellation state from canonical events.
-- Optimization: conditional aggregation avoids repeated correlated subqueries.
WITH ranked AS (
  SELECT e.*, ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone)
SELECT return_id, order_line_id,
       MIN(event_at) FILTER (WHERE event_type='REQUESTED') AS requested_at,
       MAX(event_at) FILTER (WHERE event_type='APPROVED') AS approved_at,
       MAX(event_at) FILTER (WHERE event_type='RECEIVED') AS received_at,
       MAX(event_at) FILTER (WHERE event_type='INSPECTED') AS inspected_at,
       BOOL_OR(event_type='CANCELLED') AS is_cancelled
FROM canonical
GROUP BY return_id,order_line_id
ORDER BY return_id;

-- Q3. Calculate return rate by SKU and customer segment.
-- Problem: compare returned units with shipped units. A return counts only
-- when its canonical lifecycle contains an active RECEIVED event; avoid
-- multiplying order-line quantities when multiple event rows exist.
-- Optimization: reduce events to one row per return before joining to lines.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
active_events AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone),
received_returns AS (
  SELECT DISTINCT return_id,order_line_id
  FROM active_events
  WHERE event_type='RECEIVED'
),
returned AS (
  SELECT order_line_id,COUNT(*) AS received_return_count
  FROM received_returns GROUP BY order_line_id
)
SELECT ol.sku,c.customer_segment,
       SUM(ol.quantity) AS shipped_units,
       SUM(LEAST(COALESCE(r.received_return_count,0),ol.quantity)) AS returned_units,
       ROUND(100.0*SUM(LEAST(COALESCE(r.received_return_count,0),ol.quantity))
             / NULLIF(SUM(ol.quantity),0),2) AS return_rate_pct
FROM order_lines ol
JOIN orders o USING(order_id)
JOIN customers c USING(customer_id)
LEFT JOIN returned r USING(order_line_id)
GROUP BY ol.sku,c.customer_segment
ORDER BY return_rate_pct DESC,ol.sku;

-- Q4. Calculate reverse-logistics cycle time.
-- Problem: measure request-to-receipt and receipt-to-inspection hours.
-- Optimization: use one lifecycle aggregation and timestamp subtraction;
-- retain NULL when a milestone is missing instead of inventing zero duration.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone),
milestones AS (
  SELECT return_id,
    MIN(event_at) FILTER(WHERE event_type='REQUESTED') requested_at,
    MAX(event_at) FILTER(WHERE event_type='RECEIVED') received_at,
    MAX(event_at) FILTER(WHERE event_type='INSPECTED') inspected_at
  FROM canonical GROUP BY return_id
)
SELECT return_id,requested_at,received_at,inspected_at,
       ROUND((EXTRACT(EPOCH FROM(received_at-requested_at))/3600)::numeric,2)
         AS request_to_receipt_hours,
       ROUND((EXTRACT(EPOCH FROM(inspected_at-received_at))/3600)::numeric,2)
         AS receipt_to_inspection_hours
FROM milestones
WHERE requested_at IS NOT NULL
ORDER BY return_id;

-- Q5. Select the latest inspection disposition and estimate recoverable stock.
-- Problem: one current inspection per return; RESTOCK disposition adds units
-- back to available stock for the SKU/warehouse.
-- Optimization: rank inspections once and aggregate recovery before inventory
-- join so inventory rows cannot be duplicated by inspection history.
WITH latest_inspection AS (
  SELECT DISTINCT ON(return_id)
         return_id,disposition,condition_code,inspected_at
  FROM inspections
  ORDER BY return_id,revision_no DESC,ingested_at DESC,inspection_id DESC
),
return_lines AS (
  SELECT DISTINCT return_id,order_line_id
  FROM return_events
),
restock AS (
  SELECT ol.warehouse_id,ol.sku,SUM(ol.quantity) AS recoverable_units
  FROM latest_inspection i
  JOIN return_lines e USING(return_id)
  JOIN order_lines ol ON ol.order_line_id=e.order_line_id
  WHERE i.disposition='RESTOCK'
  GROUP BY ol.warehouse_id,ol.sku
)
SELECT wi.warehouse_id,wi.sku,wi.on_hand,wi.reserved,
       COALESCE(r.recoverable_units,0) AS recoverable_units,
       wi.on_hand-wi.reserved+COALESCE(r.recoverable_units,0) AS projected_available
FROM warehouse_inventory wi
LEFT JOIN restock r USING(warehouse_id,sku)
ORDER BY wi.warehouse_id,wi.sku;

-- Q6. Detect refund SLA breaches.
-- Problem: approved returns should have a settled/failed/voided refund outcome
-- within 5 calendar days of receipt. Flag missing or late settlement.
-- Optimization: aggregate receipt milestone once; join refund by return_id.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone),
received AS (
  SELECT return_id,MAX(event_at) received_at
  FROM canonical WHERE event_type='RECEIVED' GROUP BY return_id
)
SELECT r.return_id,r.received_at,f.refund_status,f.issued_at,
       CASE
         WHEN f.refund_id IS NULL THEN 'MISSING_REFUND'
         WHEN f.refund_status='PENDING' OR f.issued_at IS NULL THEN 'UNRESOLVED'
         WHEN f.issued_at > r.received_at+INTERVAL '5 days' THEN 'SLA_BREACH'
         ELSE 'WITHIN_SLA'
       END AS refund_sla_status
FROM received r
LEFT JOIN refunds f USING(return_id)
ORDER BY r.received_at;

-- Q7. Reconcile refund amounts to eligible returned merchandise value.
-- Problem: compare refund amount with received quantity * unit price, preserving
-- currency. This simple sample assumes one refund per return and no tax/shipping.
-- Optimization: compute expected value at return grain before joining refunds.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
received AS (
  SELECT DISTINCT return_id,order_line_id
  FROM ranked WHERE rn=1 AND NOT is_tombstone AND event_type='RECEIVED'
),
expected AS (
  SELECT rr.return_id,ol.unit_price AS expected_amount,o.currency
  FROM received rr
  JOIN order_lines ol USING(order_line_id)
  JOIN orders o USING(order_id)
)
SELECT COALESCE(e.return_id,f.return_id) AS return_id,
       e.expected_amount,f.amount AS refunded_amount,
       e.currency,f.currency AS refund_currency,
       CASE
         WHEN e.return_id IS NULL THEN 'REFUND_WITHOUT_RECEIVED_RETURN'
         WHEN f.refund_id IS NULL THEN 'MISSING_REFUND'
         WHEN e.currency<>f.currency THEN 'CURRENCY_MISMATCH'
         WHEN e.expected_amount<>f.amount THEN 'AMOUNT_MISMATCH'
         ELSE 'MATCH'
       END AS reconciliation_status
FROM expected e
FULL JOIN refunds f USING(return_id)
ORDER BY return_id;

-- Q8. Rank return reasons by financial impact with a Pareto contribution.
-- Problem: rank reason codes by gross received merchandise value and compute
-- cumulative share. Reason is taken from the canonical request event.
-- Optimization: aggregate to reason first; window calculations operate on the
-- small grouped result rather than the event-level fact table.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone),
requests AS (
  SELECT DISTINCT ON(return_id) return_id,order_line_id,reason_code
  FROM canonical WHERE event_type='REQUESTED'
  ORDER BY return_id,event_at,source_event_id
),
received AS (
  SELECT DISTINCT return_id FROM canonical WHERE event_type='RECEIVED'
),
reason_value AS (
  SELECT COALESCE(q.reason_code,'UNKNOWN') reason_code,
         SUM(ol.quantity*ol.unit_price) gross_value
  FROM requests q JOIN received r USING(return_id)
  JOIN order_lines ol USING(order_line_id)
  GROUP BY COALESCE(q.reason_code,'UNKNOWN')
),
ranked_reasons AS (
  SELECT *,SUM(gross_value) OVER(ORDER BY gross_value DESC,reason_code) running_value,
         SUM(gross_value) OVER() total_value
  FROM reason_value
)
SELECT reason_code,gross_value,
       ROUND(100.0*gross_value/NULLIF(total_value,0),2) share_pct,
       ROUND(100.0*running_value/NULLIF(total_value,0),2) cumulative_share_pct
FROM ranked_reasons
ORDER BY gross_value DESC,reason_code;

-- Q9. Identify operational data-quality exceptions.
-- Problem: flag returns received without approval, inspections before receipt,
-- and returns linked to a line whose ordered quantity is inconsistent with
-- the number of distinct received return IDs.
-- Optimization: use grouped milestone and count CTEs; avoid row-by-row lookups.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone),
life AS (
  SELECT return_id,order_line_id,
    BOOL_OR(event_type='APPROVED') approved,
    BOOL_OR(event_type='RECEIVED') received,
    MAX(event_at) FILTER(WHERE event_type='RECEIVED') received_at,
    MAX(event_at) FILTER(WHERE event_type='INSPECTED') inspected_at
  FROM canonical GROUP BY return_id,order_line_id
),
line_returns AS (
  SELECT order_line_id,COUNT(*) received_returns
  FROM life WHERE received GROUP BY order_line_id
)
SELECT l.return_id,l.order_line_id,
       CASE
         WHEN l.received AND NOT l.approved THEN 'RECEIVED_WITHOUT_APPROVAL'
         WHEN l.inspected_at<l.received_at THEN 'INSPECTION_BEFORE_RECEIPT'
         WHEN COALESCE(lr.received_returns,0)>ol.quantity THEN 'RETURN_QTY_EXCEEDS_ORDER'
       END AS exception_code
FROM life l
JOIN order_lines ol USING(order_line_id)
LEFT JOIN line_returns lr USING(order_line_id)
WHERE (l.received AND NOT l.approved)
   OR l.inspected_at<l.received_at
   OR COALESCE(lr.received_returns,0)>ol.quantity
ORDER BY l.return_id;

-- Q10. Produce a daily reverse-logistics operations dashboard.
-- Problem: by request date, report requests, received units, settled refunds,
-- and average request-to-receipt hours.
-- Optimization: reduce event history to return grain before joining orders,
-- lines, and refunds; aggregate each metric at a consistent grain.
WITH ranked AS (
  SELECT e.*,ROW_NUMBER() OVER (
    PARTITION BY source_event_id
    ORDER BY revision_no DESC,ingested_at DESC,event_id DESC) rn
  FROM return_events e
),
canonical AS (SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone),
per_return AS (
  SELECT return_id,order_line_id,
    MIN(event_at) FILTER(WHERE event_type='REQUESTED') requested_at,
    MAX(event_at) FILTER(WHERE event_type='RECEIVED') received_at
  FROM canonical GROUP BY return_id,order_line_id
)
SELECT date_trunc('day',p.requested_at)::date request_date,
       COUNT(*) FILTER(WHERE p.requested_at IS NOT NULL) requested_returns,
       COUNT(*) FILTER(WHERE p.received_at IS NOT NULL) received_returns,
       COUNT(*) FILTER(WHERE f.refund_status='SETTLED') settled_refunds,
       ROUND(AVG(EXTRACT(EPOCH FROM(p.received_at-p.requested_at))/3600)
             FILTER(WHERE p.received_at IS NOT NULL),2) avg_cycle_hours,
       SUM(f.amount) FILTER(WHERE f.refund_status='SETTLED') settled_refund_value
FROM per_return p
LEFT JOIN refunds f USING(return_id)
GROUP BY date_trunc('day',p.requested_at)::date
ORDER BY request_date;

-- Performance lab: candidate indexes (validate with real cardinalities)
CREATE INDEX ix_return_events_source_revision
  ON return_events(source_event_id,revision_no DESC,ingested_at DESC,event_id DESC);
CREATE INDEX ix_return_events_return_type_time
  ON return_events(return_id,event_type,event_at DESC)
  INCLUDE(order_line_id,is_tombstone);
CREATE INDEX ix_return_events_line_type
  ON return_events(order_line_id,event_type,return_id);
CREATE INDEX ix_inspections_latest
  ON inspections(return_id,revision_no DESC,ingested_at DESC,inspection_id DESC)
  INCLUDE(disposition,condition_code);
CREATE INDEX ix_refunds_status_issued
  ON refunds(refund_status,issued_at) INCLUDE(return_id,amount,currency);

-- Benchmark representative queries using:
-- EXPLAIN (ANALYZE, BUFFERS, VERBOSE) <query>;
-- Compare estimated vs actual rows, shared reads/hits, sort spill, and join type.
-- For large append-only event streams, consider RANGE partitioning by event_at
-- (or ingestion date if late-arrival retention is the primary access pattern).
-- BRIN can help broad time-range scans on physically time-correlated data.
-- Keep monetary values NUMERIC; do not round per line before final aggregation.
-- Model multiple refunds, tax, shipping, restocking fees, and FX rates explicitly
-- before adapting the sample reconciliation to production.
-- Use transaction isolation / row locks for inventory restock posting so that
-- concurrent returns cannot over-credit available stock.
-- Keep source_event_id immutable across replay and correction deliveries.

-- Expected spot checks:
-- Q1: R11-REQ occurs once; R21-REC uses revision 2; R31-CANCEL tombstone wins.
-- Q2: R-31 cancellation is absent from canonical active events after tombstone.
-- Q5: R-21 latest inspection is RESTOCK (revision 1 in its own inspection stream
--     for R-21); R-41 latest inspection is RESTOCK (revision 2).
-- Q6: R-21 remains unresolved while its refund is PENDING.
-- Q7: RF-41 is FAILED but still has a recorded amount; status policy is explicit.
-- The examples are teaching queries, not a complete accounting policy.
