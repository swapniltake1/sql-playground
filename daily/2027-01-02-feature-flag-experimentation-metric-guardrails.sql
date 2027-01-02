-- =============================================================================
-- Daily SQL Practice — 2027-01-02
-- Feature-Flag Experimentation, Assignment Integrity & Metric Guardrails
-- PostgreSQL 15+
--
-- Run independently in a disposable database. The dataset is intentionally small;
-- indexes are workload candidates to benchmark at production scale.
-- =============================================================================

DROP TABLE IF EXISTS ff_guardrail_events;
DROP TABLE IF EXISTS ff_metric_observations;
DROP TABLE IF EXISTS ff_assignments;
DROP TABLE IF EXISTS ff_experiments;
DROP TABLE IF EXISTS ff_variants;

CREATE TABLE ff_experiments (
    experiment_id bigint PRIMARY KEY,
    experiment_name text NOT NULL,
    starts_at timestamptz NOT NULL,
    ends_at timestamptz NOT NULL,
    primary_metric text NOT NULL,
    CHECK (ends_at > starts_at)
);
CREATE TABLE ff_variants (
    experiment_id bigint NOT NULL REFERENCES ff_experiments,
    variant_key text NOT NULL,
    allocation_pct numeric(5,2) NOT NULL CHECK (allocation_pct BETWEEN 0 AND 100),
    PRIMARY KEY (experiment_id, variant_key)
);
CREATE TABLE ff_assignments (
    assignment_id bigint PRIMARY KEY,
    experiment_id bigint NOT NULL REFERENCES ff_experiments,
    user_id bigint NOT NULL,
    variant_key text NOT NULL,
    assigned_at timestamptz NOT NULL,
    assignment_version integer NOT NULL DEFAULT 1,
    is_deleted boolean NOT NULL DEFAULT false,
    FOREIGN KEY (experiment_id, variant_key)
      REFERENCES ff_variants (experiment_id, variant_key)
);
CREATE TABLE ff_metric_observations (
    observation_id bigint PRIMARY KEY,
    experiment_id bigint NOT NULL,
    user_id bigint NOT NULL,
    metric_key text NOT NULL,
    observed_at timestamptz NOT NULL,
    metric_value numeric(14,4) NOT NULL,
    source_version integer NOT NULL DEFAULT 1,
    is_deleted boolean NOT NULL DEFAULT false
);
CREATE TABLE ff_guardrail_events (
    guardrail_event_id bigint PRIMARY KEY,
    experiment_id bigint NOT NULL,
    user_id bigint NOT NULL,
    event_type text NOT NULL,
    occurred_at timestamptz NOT NULL,
    severity text NOT NULL CHECK (severity IN ('info','warning','critical'))
);

INSERT INTO ff_experiments VALUES
(101,'Checkout redesign', '2026-12-01 00:00+00','2027-01-15 00:00+00','purchase_conversion'),
(102,'Search ranking v2','2026-12-10 00:00+00','2027-01-20 00:00+00','search_success');
INSERT INTO ff_variants VALUES
(101,'control',50),(101,'treatment',50),(102,'control',50),(102,'treatment',50);

INSERT INTO ff_assignments VALUES
(1,101,1001,'control','2026-12-01 09:00+00',1,false),
(2,101,1002,'treatment','2026-12-01 09:05+00',1,false),
(3,101,1003,'treatment','2026-12-02 10:00+00',1,false),
(4,101,1003,'control','2026-12-03 10:00+00',2,false), -- reassignment defect
(5,101,1004,'control','2026-12-04 11:00+00',1,false),
(6,101,1004,'treatment','2026-12-04 11:00+00',2,true), -- winning tombstone
(7,102,1001,'control','2026-12-10 12:00+00',1,false),
(8,102,1005,'treatment','2026-12-11 12:00+00',1,false),
(9,101,1002,'treatment','2026-12-01 09:05+00',2,false); -- replay/correction
INSERT INTO ff_metric_observations VALUES
(11,101,1001,'purchase_conversion','2026-12-02 12:00+00',1,1,false),
(12,101,1001,'purchase_conversion','2026-12-02 12:00+00',2,2,false),
(13,101,1002,'purchase_conversion','2026-12-02 13:00+00',0,1,false),
(14,101,1003,'purchase_conversion','2026-12-04 13:00+00',1,1,false),
(15,101,1004,'purchase_conversion','2026-12-05 13:00+00',1,1,false),
(16,102,1001,'search_success','2026-12-12 14:00+00',1,1,false),
(17,102,1005,'search_success','2026-12-12 15:00+00',0,1,false),
(18,101,1002,'purchase_conversion','2026-12-02 13:00+00',0,2,true);
INSERT INTO ff_guardrail_events VALUES
(201,101,1001,'checkout_error','2026-12-02 12:10+00','warning'),
(202,101,1002,'payment_timeout','2026-12-02 13:10+00','critical'),
(203,101,1003,'checkout_error','2026-12-04 13:10+00','warning'),
(204,102,1005,'search_latency','2026-12-12 15:10+00','critical');

-- -----------------------------------------------------------------------------
-- Q1. Canonicalize assignment revisions and remove winning tombstones.
-- Problem: retain one deterministic latest record per experiment/user.
-- -----------------------------------------------------------------------------
WITH ranked AS (
  SELECT a.*, ROW_NUMBER() OVER (
    PARTITION BY experiment_id,user_id
    ORDER BY assignment_version DESC, assigned_at DESC, assignment_id DESC
  ) AS rn
  FROM ff_assignments a
)
SELECT experiment_id,user_id,variant_key,assigned_at
FROM ranked WHERE rn=1 AND NOT is_deleted
ORDER BY experiment_id,user_id;
-- Optimization: rank only the required partition/order keys; filter tombstones
-- after ranking so a newer delete cannot resurrect an older assignment.
-- Performance: index (experiment_id,user_id,assignment_version DESC,assigned_at DESC).

-- -----------------------------------------------------------------------------
-- Q2. Detect users assigned to more than one active variant over time.
-- -----------------------------------------------------------------------------
WITH latest AS (
  SELECT DISTINCT ON (experiment_id,user_id)
         experiment_id,user_id,variant_key,is_deleted
  FROM ff_assignments
  ORDER BY experiment_id,user_id,assignment_version DESC,assigned_at DESC,assignment_id DESC
)
SELECT experiment_id,user_id,COUNT(DISTINCT variant_key) AS variant_count
FROM latest
WHERE NOT is_deleted
GROUP BY experiment_id,user_id
HAVING COUNT(DISTINCT variant_key)>1;
-- Optimization: canonicalize before counting; do not count replayed rows.
-- Performance: DISTINCT ON can use the same ordered composite index as Q1.

-- -----------------------------------------------------------------------------
-- Q3. Validate configured variant allocations sum to exactly 100%.
-- -----------------------------------------------------------------------------
SELECT e.experiment_id,e.experiment_name,
       COALESCE(SUM(v.allocation_pct),0) AS configured_pct
FROM ff_experiments e
LEFT JOIN ff_variants v USING (experiment_id)
GROUP BY e.experiment_id,e.experiment_name
HAVING COALESCE(SUM(v.allocation_pct),0) <> 100;
-- Optimization: aggregate the small variant dimension once at experiment grain.
-- Performance: the primary key on (experiment_id,variant_key) supports the join.

-- -----------------------------------------------------------------------------
-- Q4. Calculate primary-metric conversion by variant using one row per user.
-- -----------------------------------------------------------------------------
WITH a AS (
  SELECT DISTINCT ON (experiment_id,user_id)
         experiment_id,user_id,variant_key,is_deleted
  FROM ff_assignments
  ORDER BY experiment_id,user_id,assignment_version DESC,assigned_at DESC,assignment_id DESC
), m AS (
  SELECT experiment_id,user_id,
         MAX(metric_value) FILTER (WHERE metric_key='purchase_conversion') AS converted
  FROM ff_metric_observations
  WHERE NOT is_deleted AND observed_at >= '2026-12-01 00:00+00'
  GROUP BY experiment_id,user_id
)
SELECT a.experiment_id,a.variant_key,COUNT(*) AS assigned_users,
       COUNT(*) FILTER (WHERE COALESCE(m.converted,0)>0) AS converting_users,
       ROUND(COUNT(*) FILTER (WHERE COALESCE(m.converted,0)>0)::numeric
             / NULLIF(COUNT(*),0),4) AS conversion_rate
FROM a LEFT JOIN m USING (experiment_id,user_id)
WHERE NOT a.is_deleted AND a.experiment_id=101
GROUP BY a.experiment_id,a.variant_key;
-- Optimization: pre-aggregate metric events to user grain before joining assignments;
-- this prevents multiple observations from inflating denominators.
-- Performance: partial index on metric observations where NOT is_deleted.

-- -----------------------------------------------------------------------------
-- Q5. Find metric observations outside each experiment's active window.
-- -----------------------------------------------------------------------------
SELECT m.observation_id,m.experiment_id,m.user_id,m.observed_at,
       e.starts_at,e.ends_at
FROM ff_metric_observations m
JOIN ff_experiments e USING (experiment_id)
WHERE m.observed_at < e.starts_at OR m.observed_at >= e.ends_at;
-- Optimization: compare timestamps directly; avoid wrapping observed_at in DATE().
-- Performance: for large data, split before/after predicates with UNION ALL only
-- after checking non-overlap and validating plans.

-- -----------------------------------------------------------------------------
-- Q6. Compute critical guardrail-event rate per assigned user and variant.
-- -----------------------------------------------------------------------------
WITH a AS (
  SELECT DISTINCT ON (experiment_id,user_id)
         experiment_id,user_id,variant_key,is_deleted
  FROM ff_assignments
  ORDER BY experiment_id,user_id,assignment_version DESC,assigned_at DESC,assignment_id DESC
), g AS (
  SELECT experiment_id,user_id,
         COUNT(*) FILTER (WHERE severity='critical') AS critical_events
  FROM ff_guardrail_events
  GROUP BY experiment_id,user_id
)
SELECT a.experiment_id,a.variant_key,COUNT(*) AS users,
       COUNT(*) FILTER (WHERE COALESCE(g.critical_events,0)>0) AS users_with_critical,
       ROUND(COUNT(*) FILTER (WHERE COALESCE(g.critical_events,0)>0)::numeric
             / NULLIF(COUNT(*),0),4) AS critical_user_rate
FROM a LEFT JOIN g USING (experiment_id,user_id)
WHERE NOT a.is_deleted
GROUP BY a.experiment_id,a.variant_key;
-- Optimization: reduce guardrail events to user grain before joining.
-- Performance: index (experiment_id,user_id) INCLUDE (severity).

-- -----------------------------------------------------------------------------
-- Q7. Detect assignment imbalance against configured allocation percentages.
-- -----------------------------------------------------------------------------
WITH latest AS (
  SELECT DISTINCT ON (experiment_id,user_id)
         experiment_id,user_id,variant_key,is_deleted
  FROM ff_assignments
  ORDER BY experiment_id,user_id,assignment_version DESC,assigned_at DESC,assignment_id DESC
), counts AS (
  SELECT experiment_id,variant_key,COUNT(*) AS users
  FROM latest WHERE NOT is_deleted
  GROUP BY experiment_id,variant_key
), totals AS (
  SELECT experiment_id,SUM(users) AS total_users FROM counts GROUP BY experiment_id
)
SELECT c.experiment_id,c.variant_key,c.users,v.allocation_pct,
       ROUND(100.0*c.users/NULLIF(t.total_users,0),2) AS observed_pct,
       ROUND(100.0*c.users/NULLIF(t.total_users,0)-v.allocation_pct,2) AS pp_delta
FROM counts c JOIN totals t USING (experiment_id)
JOIN ff_variants v USING (experiment_id,variant_key)
ORDER BY c.experiment_id,c.variant_key;
-- Optimization: compute experiment totals once, not via a correlated subquery.
-- Performance: materialize daily assignment aggregates if this is a frequent dashboard.

-- -----------------------------------------------------------------------------
-- Q8. Build a guardrail exception feed with normalized columns.
-- -----------------------------------------------------------------------------
SELECT experiment_id,user_id,'critical_guardrail'::text AS exception_type,
       MAX(occurred_at) AS detected_at,COUNT(*) AS evidence_count
FROM ff_guardrail_events
WHERE severity='critical'
GROUP BY experiment_id,user_id
UNION ALL
SELECT experiment_id,user_id,'deleted_metric'::text,
       MAX(observed_at),COUNT(*)
FROM ff_metric_observations
WHERE is_deleted
GROUP BY experiment_id,user_id;
-- Optimization: UNION ALL avoids unnecessary global deduplication; source branches
-- are independently aggregated before concatenation.
-- Performance: partial indexes on critical guardrails and deleted metric rows.

-- -----------------------------------------------------------------------------
-- Q9. Identify experiments with insufficient sample size per variant.
-- -----------------------------------------------------------------------------
WITH latest AS (
  SELECT DISTINCT ON (experiment_id,user_id)
         experiment_id,user_id,variant_key,is_deleted
  FROM ff_assignments
  ORDER BY experiment_id,user_id,assignment_version DESC,assigned_at DESC,assignment_id DESC
)
SELECT experiment_id,variant_key,COUNT(*) AS sample_users
FROM latest WHERE NOT is_deleted
GROUP BY experiment_id,variant_key
HAVING COUNT(*) < 100;
-- Optimization: aggregate once at the exact reporting grain.
-- Performance: for large experiments, maintain incremental daily distinct-user
-- aggregates; exact distinct counts across days require care to avoid double counts.

-- -----------------------------------------------------------------------------
-- Q10. Produce an experiment readiness checklist.
-- -----------------------------------------------------------------------------
WITH alloc AS (
  SELECT experiment_id,SUM(allocation_pct) AS allocation_pct
  FROM ff_variants GROUP BY experiment_id
), assigned AS (
  SELECT experiment_id,COUNT(DISTINCT user_id) AS users
  FROM ff_assignments WHERE NOT is_deleted GROUP BY experiment_id
), critical AS (
  SELECT experiment_id,COUNT(*) AS critical_events
  FROM ff_guardrail_events WHERE severity='critical' GROUP BY experiment_id
)
SELECT e.experiment_id,e.experiment_name,
       COALESCE(alloc.allocation_pct,0) AS allocation_pct,
       COALESCE(assigned.users,0) AS assigned_users,
       COALESCE(critical.critical_events,0) AS critical_events,
       CASE WHEN COALESCE(alloc.allocation_pct,0)<>100 THEN 'FIX_ALLOCATION'
            WHEN COALESCE(assigned.users,0)<200 THEN 'INSUFFICIENT_SAMPLE'
            WHEN COALESCE(critical.critical_events,0)>0 THEN 'REVIEW_GUARDRAIL'
            ELSE 'READY_FOR_REVIEW' END AS readiness_status
FROM ff_experiments e
LEFT JOIN alloc USING (experiment_id)
LEFT JOIN assigned USING (experiment_id)
LEFT JOIN critical USING (experiment_id)
ORDER BY e.experiment_id;
-- Optimization: aggregate each one-to-many source independently to experiment grain
-- before joining, preventing fanout between assignments and guardrail events.
-- Performance: use partial indexes for active assignments/critical events and
-- refresh ANALYZE after bulk loads. Readiness is a diagnostic, not statistical approval.

-- -----------------------------------------------------------------------------
-- Index candidates (benchmark with representative volumes; do not blindly deploy).
-- -----------------------------------------------------------------------------
CREATE INDEX ff_assignments_latest_idx
 ON ff_assignments (experiment_id,user_id,assignment_version DESC,assigned_at DESC,assignment_id DESC);
CREATE INDEX ff_metrics_active_idx
 ON ff_metric_observations (experiment_id,user_id,metric_key,observed_at)
 INCLUDE (metric_value) WHERE NOT is_deleted;
CREATE INDEX ff_guardrails_critical_idx
 ON ff_guardrail_events (experiment_id,user_id,occurred_at)
 WHERE severity='critical';
ANALYZE ff_assignments;
ANALYZE ff_metric_observations;
ANALYZE ff_guardrail_events;

-- Performance notes:
-- 1) Use EXPLAIN (ANALYZE, BUFFERS) with production-like cardinality and skew.
-- 2) Keep assignment identity stable (experiment_id,user_id); a user should not
--    silently switch variants during an experiment. Flag contamination explicitly.
-- 3) Define metric attribution windows and exposure eligibility before comparing arms.
-- 4) Avoid joining raw assignment, metric, and guardrail event tables together:
--    pre-aggregate each source to user/experiment grain first.
-- 5) Allocation balance is a diagnostic, not a substitute for randomization checks.
-- 6) Conversion/guardrail rates need confidence intervals and multiple-testing controls;
--    these SQL outputs are descriptive and are not causal conclusions.
-- 7) For high-volume telemetry, partition observations by observed_at and retain
--    experiment_id in leading indexes when queries are experiment-scoped.
