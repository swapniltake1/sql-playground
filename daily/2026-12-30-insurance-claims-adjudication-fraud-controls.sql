-- =============================================================================
-- Daily SQL Practice | 2026-12-30
-- Topic: Insurance Claims Adjudication, Leakage Controls & Fraud Triage
-- PostgreSQL 15+
--
-- Run in a disposable database. All data is synthetic.
-- Grain contracts:
--   claim_events: one delivered event; duplicates/revisions are expected
--   claims: one submitted claim
--   policy_terms: one effective-dated policy version
--   claim_lines: one claimed service/item per claim
--   payments: one payment attempt or reversal
--   provider_history: one effective-dated provider status
-- =============================================================================

DROP SCHEMA IF EXISTS claims_practice CASCADE;
CREATE SCHEMA claims_practice;
SET search_path = claims_practice, public;

CREATE TABLE policy_terms (
  policy_id text NOT NULL,
  version_no integer NOT NULL,
  effective_from date NOT NULL,
  effective_to date,
  coverage_limit numeric(12,2) NOT NULL,
  deductible numeric(12,2) NOT NULL,
  status text NOT NULL CHECK (status IN ('active','cancelled')),
  PRIMARY KEY (policy_id, version_no),
  CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

CREATE TABLE claims (
  claim_id text PRIMARY KEY,
  policy_id text NOT NULL,
  member_id text NOT NULL,
  provider_id text NOT NULL,
  loss_date date NOT NULL,
  submitted_at timestamptz NOT NULL,
  claim_type text NOT NULL,
  currency char(3) NOT NULL DEFAULT 'USD'
);

CREATE TABLE claim_events (
  event_id text NOT NULL,
  claim_id text NOT NULL,
  event_version integer NOT NULL,
  event_type text NOT NULL,
  event_at timestamptz NOT NULL,
  is_deleted boolean NOT NULL DEFAULT false,
  source_received_at timestamptz NOT NULL,
  PRIMARY KEY (event_id, event_version)
);

CREATE TABLE claim_lines (
  line_id text PRIMARY KEY,
  claim_id text NOT NULL REFERENCES claims,
  service_code text NOT NULL,
  service_date date NOT NULL,
  quantity numeric(10,2) NOT NULL,
  billed_amount numeric(12,2) NOT NULL,
  allowed_amount numeric(12,2),
  diagnosis_code text
);

CREATE TABLE provider_history (
  provider_id text NOT NULL,
  version_no integer NOT NULL,
  effective_from date NOT NULL,
  effective_to date,
  network_status text NOT NULL,
  risk_tier text NOT NULL,
  PRIMARY KEY (provider_id, version_no)
);

CREATE TABLE payments (
  payment_id text NOT NULL,
  claim_id text NOT NULL REFERENCES claims,
  revision_no integer NOT NULL,
  payment_status text NOT NULL,
  amount numeric(12,2) NOT NULL,
  posted_at timestamptz NOT NULL,
  is_void boolean NOT NULL DEFAULT false,
  PRIMARY KEY (payment_id, revision_no)
);

CREATE TABLE service_benchmarks (
  service_code text PRIMARY KEY,
  median_allowed numeric(12,2) NOT NULL,
  p95_allowed numeric(12,2) NOT NULL
);

INSERT INTO policy_terms VALUES
('POL-100',1,'2026-01-01','2026-06-30',10000,500,'active'),
('POL-100',2,'2026-07-01',NULL,12000,750,'active'),
('POL-200',1,'2026-01-01',NULL,5000,250,'active'),
('POL-300',1,'2026-01-01','2026-03-31',8000,500,'cancelled');

INSERT INTO claims VALUES
('CL-001','POL-100','MEM-01','PR-10','2026-12-01','2026-12-02 09:00+00','medical','USD'),
('CL-002','POL-100','MEM-01','PR-10','2026-12-03','2026-12-04 10:00+00','medical','USD'),
('CL-003','POL-200','MEM-02','PR-20','2026-12-05','2026-12-05 11:00+00','dental','USD'),
('CL-004','POL-300','MEM-03','PR-30','2026-04-02','2026-12-06 08:00+00','medical','USD'),
('CL-005','POL-200','MEM-04','PR-20','2026-12-07','2026-12-07 12:00+00','dental','USD'),
('CL-006','POL-100','MEM-05','PR-99','2026-12-08','2026-12-08 13:00+00','medical','USD');

INSERT INTO claim_events VALUES
('EV-1','CL-001',1,'submitted','2026-12-02 09:00+00',false,'2026-12-02 09:01+00'),
('EV-1','CL-001',2,'review','2026-12-03 09:00+00',false,'2026-12-03 09:01+00'),
('EV-1','CL-001',3,'review','2026-12-03 09:00+00',false,'2026-12-03 09:05+00'),
('EV-2','CL-001',1,'approved','2026-12-04 15:00+00',false,'2026-12-04 15:01+00'),
('EV-3','CL-002',1,'submitted','2026-12-04 10:00+00',false,'2026-12-04 10:01+00'),
('EV-4','CL-002',1,'denied','2026-12-06 10:00+00',false,'2026-12-06 10:01+00'),
('EV-5','CL-003',1,'submitted','2026-12-05 11:00+00',false,'2026-12-05 11:01+00'),
('EV-6','CL-003',1,'approved','2026-12-08 11:00+00',false,'2026-12-08 11:01+00'),
('EV-7','CL-004',1,'submitted','2026-12-06 08:00+00',false,'2026-12-06 08:01+00'),
('EV-8','CL-005',1,'submitted','2026-12-07 12:00+00',false,'2026-12-07 12:01+00'),
('EV-9','CL-005',1,'review','2026-12-10 12:00+00',false,'2026-12-10 12:01+00'),
('EV-10','CL-006',1,'submitted','2026-12-08 13:00+00',false,'2026-12-08 13:01+00'),
('EV-10','CL-006',2,'submitted','2026-12-08 13:00+00',true,'2026-12-09 08:00+00');

INSERT INTO claim_lines VALUES
('L-1','CL-001','MRI', '2026-12-01',1,2400,1800,'M54'),
('L-2','CL-001','LAB', '2026-12-01',2,300,220,'M54'),
('L-3','CL-002','MRI', '2026-12-01',1,2400,1800,'M54'),
('L-4','CL-003','DENT', '2026-12-05',1,900,650,'K02'),
('L-5','CL-004','MRI', '2026-04-02',1,2100,1600,'M54'),
('L-6','CL-005','DENT', '2026-12-07',4,3600,2400,'K02'),
('L-7','CL-006','MRI', '2026-12-08',1,7000,5200,'M54');

INSERT INTO provider_history VALUES
('PR-10',1,'2025-01-01',NULL,'in_network','standard'),
('PR-20',1,'2025-01-01',NULL,'in_network','elevated'),
('PR-30',1,'2025-01-01','2026-03-31','suspended','high'),
('PR-99',1,'2025-01-01',NULL,'out_of_network','high');

INSERT INTO payments VALUES
('PAY-1','CL-001',1,'paid',2020,'2026-12-05 10:00+00',false),
('PAY-1','CL-001',2,'paid',2020,'2026-12-05 10:00+00',false),
('PAY-2','CL-003',1,'pending',650,'2026-12-09 10:00+00',false),
('PAY-3','CL-005',1,'paid',2400,'2026-12-11 10:00+00',false),
('PAY-4','CL-006',1,'paid',5200,'2026-12-12 10:00+00',false),
('PAY-4','CL-006',2,'paid',5200,'2026-12-12 10:00+00',true);

INSERT INTO service_benchmarks VALUES
('MRI',1800,2600),('LAB',200,400),('DENT',650,1200);

-- =============================================================================
-- Problems and optimized reference solutions
-- Attempt each problem before reading its solution.
-- =============================================================================

-- Q1. Canonicalize claim events, keeping the latest revision per event_id.
--     A winning tombstone must suppress the event entirely.
WITH ranked AS (
  SELECT e.*,
         ROW_NUMBER() OVER (
           PARTITION BY event_id
           ORDER BY event_version DESC, source_received_at DESC
         ) AS rn
  FROM claim_events e
)
SELECT event_id, claim_id, event_type, event_at
FROM ranked
WHERE rn = 1 AND NOT is_deleted
ORDER BY claim_id, event_at;
-- Optimization: rank once at the event grain, then filter the winner.
-- Do not filter tombstones before ranking; that would resurrect old versions.

-- Q2. Find the policy version effective on each claim's loss date and flag
--     uncovered claims, including cancelled terms.
SELECT c.claim_id, c.policy_id, c.loss_date,
       p.version_no, p.status,
       CASE WHEN p.policy_id IS NULL OR p.status <> 'active'
            THEN 'NOT_COVERED' ELSE 'COVERED' END AS coverage_result
FROM claims c
LEFT JOIN LATERAL (
  SELECT pt.*
  FROM policy_terms pt
  WHERE pt.policy_id = c.policy_id
    AND c.loss_date >= pt.effective_from
    AND (pt.effective_to IS NULL OR c.loss_date <= pt.effective_to)
  ORDER BY pt.effective_from DESC, pt.version_no DESC
  LIMIT 1
) p ON true
ORDER BY c.claim_id;
-- Optimization: LATERAL performs a bounded top-1 lookup per claim.
-- Enforce non-overlapping policy periods in production to remove ambiguity.

-- Q3. Reconstruct the latest visible lifecycle state for each claim.
WITH canonical AS (
  SELECT e.*,
         ROW_NUMBER() OVER (
           PARTITION BY event_id
           ORDER BY event_version DESC, source_received_at DESC
         ) rn
  FROM claim_events e
), visible AS (
  SELECT * FROM canonical WHERE rn=1 AND NOT is_deleted
), latest_state AS (
  SELECT DISTINCT ON (claim_id)
         claim_id, event_type, event_at
  FROM visible
  ORDER BY claim_id, event_at DESC, event_id DESC
)
SELECT c.claim_id, COALESCE(s.event_type,'NO_EVENT') AS current_state,
       s.event_at
FROM claims c
LEFT JOIN latest_state s USING (claim_id)
ORDER BY c.claim_id;
-- Optimization: DISTINCT ON selects one state per claim after event revisions
-- are resolved; avoid joining raw event deliveries to claim lines.

-- Q4. Detect likely duplicate claims by member, provider, service code,
--     service date and near-identical billed amount.
WITH line_keys AS (
  SELECT c.member_id, c.provider_id, l.service_code, l.service_date,
         l.billed_amount, l.claim_id, l.line_id,
         COUNT(*) OVER (
           PARTITION BY c.member_id, c.provider_id, l.service_code,
                        l.service_date, l.billed_amount
         ) AS matching_lines
  FROM claims c
  JOIN claim_lines l USING (claim_id)
)
SELECT *
FROM line_keys
WHERE matching_lines > 1
ORDER BY member_id, service_date, claim_id;
-- Optimization: compute duplicate groups at line grain with one window pass.
-- For fuzzy amount matching, use a normalized bucket or explicit tolerance
-- strategy; do not wrap indexed amount columns in arbitrary functions.

-- Q5. Calculate claim-level billed, allowed and estimated member liability.
WITH line_totals AS (
  SELECT claim_id,
         SUM(billed_amount) AS billed_total,
         SUM(COALESCE(allowed_amount,0)) AS allowed_total
  FROM claim_lines
  GROUP BY claim_id
), covered AS (
  SELECT c.claim_id, p.coverage_limit, p.deductible
  FROM claims c
  LEFT JOIN LATERAL (
    SELECT coverage_limit, deductible
    FROM policy_terms pt
    WHERE pt.policy_id=c.policy_id
      AND c.loss_date >= pt.effective_from
      AND (pt.effective_to IS NULL OR c.loss_date <= pt.effective_to)
      AND pt.status='active'
    ORDER BY effective_from DESC, version_no DESC
    LIMIT 1
  ) p ON true
)
SELECT c.claim_id, COALESCE(t.billed_total,0) billed_total,
       COALESCE(t.allowed_total,0) allowed_total,
       CASE WHEN p.coverage_limit IS NULL THEN NULL
            ELSE LEAST(p.coverage_limit,
                       GREATEST(COALESCE(t.allowed_total,0)-p.deductible,0))
       END AS estimated_plan_liability
FROM claims c
LEFT JOIN line_totals t USING (claim_id)
LEFT JOIN covered p USING (claim_id)
ORDER BY c.claim_id;
-- Optimization: aggregate claim lines before joining policy data.
-- This prevents policy rows from multiplying financial amounts.

-- Q6. Flag service lines above the benchmark P95 and provider risk tier.
SELECT c.claim_id, c.provider_id, l.line_id, l.service_code,
       l.allowed_amount, b.p95_allowed, ph.risk_tier,
       CASE WHEN l.allowed_amount > b.p95_allowed AND ph.risk_tier='high'
            THEN 'HIGH_PRIORITY' ELSE 'REVIEW' END AS triage
FROM claims c
JOIN claim_lines l USING (claim_id)
JOIN service_benchmarks b USING (service_code)
LEFT JOIN LATERAL (
  SELECT risk_tier
  FROM provider_history h
  WHERE h.provider_id=c.provider_id
    AND c.loss_date >= h.effective_from
    AND (h.effective_to IS NULL OR c.loss_date <= h.effective_to)
  ORDER BY effective_from DESC, version_no DESC
  LIMIT 1
) ph ON true
WHERE l.allowed_amount > b.p95_allowed
ORDER BY l.allowed_amount DESC NULLS LAST;
-- Optimization: benchmark is a small dimension join; provider history uses
-- an indexed top-1 effective-date lookup. Thresholds are triage signals only.

-- Q7. Canonicalize payment revisions and reconcile paid amounts to estimated
--     plan liability, retaining voided winners as suppression records.
WITH ranked AS (
  SELECT p.*,
         ROW_NUMBER() OVER (
           PARTITION BY payment_id
           ORDER BY revision_no DESC, posted_at DESC
         ) rn
  FROM payments p
), payment_totals AS (
  SELECT claim_id,
         SUM(amount) FILTER (WHERE payment_status='paid') AS paid_amount
  FROM ranked
  WHERE rn=1 AND NOT is_void
  GROUP BY claim_id
), allowed AS (
  SELECT claim_id, SUM(COALESCE(allowed_amount,0)) allowed_amount
  FROM claim_lines GROUP BY claim_id
)
SELECT c.claim_id, COALESCE(pt.paid_amount,0) paid_amount,
       COALESCE(a.allowed_amount,0) allowed_amount,
       COALESCE(pt.paid_amount,0)-COALESCE(a.allowed_amount,0) AS paid_vs_allowed
FROM claims c
LEFT JOIN payment_totals pt USING (claim_id)
LEFT JOIN allowed a USING (claim_id)
ORDER BY c.claim_id;
-- Optimization: canonicalize payment attempts and aggregate each fact table
-- independently before joining. This prevents payment x line fanout.

-- Q8. Measure adjudication turnaround from first submission to latest state.
WITH canonical AS (
  SELECT e.*,
         ROW_NUMBER() OVER (
           PARTITION BY event_id
           ORDER BY event_version DESC, source_received_at DESC
         ) rn
  FROM claim_events e
), visible AS (
  SELECT * FROM canonical WHERE rn=1 AND NOT is_deleted
), spans AS (
  SELECT claim_id,
         MIN(event_at) FILTER (WHERE event_type='submitted') first_submitted,
         MAX(event_at) FILTER (WHERE event_type IN ('approved','denied')) decided_at
  FROM visible GROUP BY claim_id
)
SELECT claim_id, first_submitted, decided_at,
       EXTRACT(EPOCH FROM (decided_at-first_submitted))/3600 AS hours_to_decision,
       CASE WHEN decided_at IS NULL THEN 'OPEN'
            WHEN decided_at-first_submitted > INTERVAL '72 hours'
              THEN 'SLA_BREACH' ELSE 'WITHIN_SLA' END AS sla_status
FROM spans
ORDER BY claim_id;
-- Optimization: conditional aggregation computes milestones in one grouped scan.
-- Use business calendars and pause rules when implementing contractual SLAs.

-- Q9. Identify providers with unusually high average allowed amount versus
--     service benchmarks, requiring at least two lines for stability.
WITH provider_service AS (
  SELECT c.provider_id, l.service_code,
         COUNT(*) line_count,
         AVG(l.allowed_amount) avg_allowed,
         MAX(b.p95_allowed) benchmark_p95
  FROM claims c
  JOIN claim_lines l USING (claim_id)
  JOIN service_benchmarks b USING (service_code)
  GROUP BY c.provider_id, l.service_code
)
SELECT *, ROUND(avg_allowed/NULLIF(benchmark_p95,0),2) AS p95_multiple
FROM provider_service
WHERE line_count >= 2 AND avg_allowed > benchmark_p95
ORDER BY p95_multiple DESC;
-- Optimization: aggregate to provider/service grain before applying thresholds.
-- Production benchmarks should be risk-adjusted and based on comparable cohorts.

-- Q10. Build a prioritized exception queue for uncovered claims, open claims,
--      high-cost lines and paid-over-allowed cases.
WITH coverage AS (
  SELECT c.claim_id,
         CASE WHEN EXISTS (
           SELECT 1 FROM policy_terms p
           WHERE p.policy_id=c.policy_id AND p.status='active'
             AND c.loss_date >= p.effective_from
             AND (p.effective_to IS NULL OR c.loss_date <= p.effective_to)
         ) THEN true ELSE false END covered
  FROM claims c
), state AS (
  SELECT claim_id, MAX(event_at) FILTER (
           WHERE event_type IN ('approved','denied')
         ) decision_at
  FROM (
    SELECT e.*,
           ROW_NUMBER() OVER (
             PARTITION BY event_id
             ORDER BY event_version DESC, source_received_at DESC
           ) rn
    FROM claim_events e
  ) x
  WHERE rn=1 AND NOT is_deleted
  GROUP BY claim_id
), paid AS (
  SELECT claim_id, SUM(amount) paid_amount
  FROM (
    SELECT p.*,
           ROW_NUMBER() OVER (
             PARTITION BY payment_id
             ORDER BY revision_no DESC, posted_at DESC
           ) rn
    FROM payments p
  ) x
  WHERE rn=1 AND NOT is_void AND payment_status='paid'
  GROUP BY claim_id
), allowed AS (
  SELECT claim_id, SUM(COALESCE(allowed_amount,0)) allowed_amount
  FROM claim_lines GROUP BY claim_id
), exceptions AS (
  SELECT claim_id, 'COVERAGE' exception_type, 100 priority
  FROM coverage WHERE NOT covered
  UNION ALL
  SELECT claim_id, 'OPEN_OVER_72H', 70
  FROM state s JOIN claims c USING (claim_id)
  WHERE decision_at IS NULL
    AND c.submitted_at < now()-INTERVAL '72 hours'
  UNION ALL
  SELECT a.claim_id, 'PAYMENT_OVER_ALLOWED', 90
  FROM paid p JOIN allowed a USING (claim_id)
  WHERE p.paid_amount > a.allowed_amount
  UNION ALL
  SELECT DISTINCT claim_id, 'HIGH_ALLOWED_LINE', 50
  FROM claim_lines l JOIN service_benchmarks b USING (service_code)
  WHERE l.allowed_amount > b.p95_allowed
)
SELECT claim_id, exception_type, priority
FROM exceptions
ORDER BY priority DESC, claim_id, exception_type;
-- Optimization: UNION ALL preserves independent exception reasons without
-- expensive global deduplication; DISTINCT is used only for line-level repeats.
-- EXISTS avoids multiplying claims when testing policy coverage.

-- =============================================================================
-- Performance notes
-- =============================================================================
-- 1. Candidate indexes (validate against real cardinality and write overhead):
CREATE INDEX ix_events_event_revision
  ON claim_events (event_id, event_version DESC, source_received_at DESC);
CREATE INDEX ix_events_claim_time
  ON claim_events (claim_id, event_at DESC);
CREATE INDEX ix_policy_effective
  ON policy_terms (policy_id, effective_from DESC, version_no DESC)
  INCLUDE (effective_to, status, coverage_limit, deductible);
CREATE INDEX ix_lines_claim_service
  ON claim_lines (claim_id, service_code)
  INCLUDE (service_date, billed_amount, allowed_amount);
CREATE INDEX ix_provider_effective
  ON provider_history (provider_id, effective_from DESC, version_no DESC)
  INCLUDE (effective_to, network_status, risk_tier);
CREATE INDEX ix_payments_revision
  ON payments (payment_id, revision_no DESC, posted_at DESC)
  INCLUDE (claim_id, payment_status, amount, is_void);

-- 2. Run ANALYZE after bulk loading synthetic or production-scale data.
-- 3. Compare plans with:
--    EXPLAIN (ANALYZE, BUFFERS, VERBOSE) <query>;
-- 4. Inspect estimated vs actual rows, sort spills, heap fetches, buffer reads,
--    nested-loop iteration counts and rows removed by filters.
-- 5. For large event/payment facts, consider monthly range partitioning on
--    event_at/posted_at only when retention and pruning justify the complexity.
-- 6. Keep timestamps in UTC; apply jurisdiction-specific business calendars
--    only in reporting layers.
-- 7. Fraud indicators are investigation leads, not proof. Apply explainable
--    rules, cohort normalization, human review and auditable decisions.
-- =============================================================================
