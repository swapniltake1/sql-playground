-- Daily SQL Practice — 2026-12-10
-- Topic: Pipeline SLA Attribution, Retry-Aware Metrics & Percentile Diagnostics
-- Dialect: PostgreSQL 14+
-- Run this file independently in a disposable practice database.

DROP TABLE IF EXISTS pipeline_attempts;
DROP TABLE IF EXISTS pipeline_runs;
DROP TABLE IF EXISTS pipeline_sla;

CREATE TABLE pipeline_sla (
    pipeline_name text PRIMARY KEY,
    target_minutes integer NOT NULL CHECK (target_minutes > 0)
);

CREATE TABLE pipeline_runs (
    run_id bigint PRIMARY KEY,
    pipeline_name text NOT NULL REFERENCES pipeline_sla(pipeline_name),
    logical_date date NOT NULL,
    scheduled_at timestamptz NOT NULL,
    first_started_at timestamptz,
    completed_at timestamptz,
    final_status text NOT NULL CHECK (final_status IN ('SUCCEEDED','FAILED','RUNNING')),
    source_watermark timestamptz,
    UNIQUE (pipeline_name, logical_date)
);

CREATE TABLE pipeline_attempts (
    attempt_id bigint PRIMARY KEY,
    run_id bigint NOT NULL REFERENCES pipeline_runs(run_id),
    attempt_no integer NOT NULL CHECK (attempt_no > 0),
    started_at timestamptz NOT NULL,
    finished_at timestamptz,
    status text NOT NULL CHECK (status IN ('SUCCEEDED','FAILED','RUNNING')),
    error_class text,
    UNIQUE (run_id, attempt_no)
);

INSERT INTO pipeline_sla VALUES
 ('orders_bronze', 30), ('payments_silver', 45), ('customer_gold', 60);

INSERT INTO pipeline_runs VALUES
 (101,'orders_bronze','2026-12-08','2026-12-08 01:00+00','2026-12-08 01:04+00','2026-12-08 01:19+00','SUCCEEDED','2026-12-08 01:18+00'),
 (102,'orders_bronze','2026-12-09','2026-12-09 01:00+00','2026-12-09 01:12+00','2026-12-09 01:52+00','SUCCEEDED','2026-12-09 01:49+00'),
 (103,'orders_bronze','2026-12-10','2026-12-10 01:00+00','2026-12-10 01:02+00','2026-12-10 01:18+00','SUCCEEDED','2026-12-10 01:17+00'),
 (201,'payments_silver','2026-12-08','2026-12-08 02:00+00','2026-12-08 02:03+00','2026-12-08 02:24+00','SUCCEEDED','2026-12-08 02:23+00'),
 (202,'payments_silver','2026-12-09','2026-12-09 02:00+00','2026-12-09 02:18+00','2026-12-09 03:15+00','SUCCEEDED','2026-12-09 03:12+00'),
 (203,'payments_silver','2026-12-10','2026-12-10 02:00+00','2026-12-10 02:04+00','2026-12-10 02:20+00','FAILED','2026-12-10 02:19+00'),
 (301,'customer_gold','2026-12-08','2026-12-08 04:00+00','2026-12-08 04:05+00','2026-12-08 04:44+00','SUCCEEDED','2026-12-08 04:40+00'),
 (302,'customer_gold','2026-12-09','2026-12-09 04:00+00','2026-12-09 04:02+00','2026-12-09 05:22+00','SUCCEEDED','2026-12-09 05:20+00'),
 (303,'customer_gold','2026-12-10','2026-12-10 04:00+00','2026-12-10 04:06+00',NULL,'RUNNING','2026-12-10 04:05+00');

INSERT INTO pipeline_attempts VALUES
 (1001,101,1,'2026-12-08 01:04+00','2026-12-08 01:19+00','SUCCEEDED',NULL),
 (1002,102,1,'2026-12-09 01:12+00','2026-12-09 01:28+00','FAILED','SOURCE_TIMEOUT'),
 (1003,102,2,'2026-12-09 01:31+00','2026-12-09 01:52+00','SUCCEEDED',NULL),
 (1004,103,1,'2026-12-10 01:02+00','2026-12-10 01:18+00','SUCCEEDED',NULL),
 (2001,201,1,'2026-12-08 02:03+00','2026-12-08 02:24+00','SUCCEEDED',NULL),
 (2002,202,1,'2026-12-09 02:18+00','2026-12-09 02:41+00','FAILED','API_THROTTLE'),
 (2003,202,2,'2026-12-09 02:45+00','2026-12-09 03:15+00','SUCCEEDED',NULL),
 (2004,203,1,'2026-12-10 02:04+00','2026-12-10 02:20+00','FAILED','SCHEMA_MISMATCH'),
 (3001,301,1,'2026-12-08 04:05+00','2026-12-08 04:44+00','SUCCEEDED',NULL),
 (3002,302,1,'2026-12-09 04:02+00','2026-12-09 04:30+00','FAILED','EXECUTOR_LOST'),
 (3003,302,2,'2026-12-09 04:35+00','2026-12-09 05:22+00','SUCCEEDED',NULL),
 (3004,303,1,'2026-12-10 04:06+00',NULL,'RUNNING',NULL);

-- Q1. Calculate end-to-end duration and schedule delay for each logical run.
-- Focus: avoid counting retry duration as the end-to-end run duration.
-- SELECT ... FROM pipeline_runs ...

-- Q2. Return the latest attempt per run, including its error class.
-- Baseline: correlated MAX(attempt_no).
-- Optimized: ROW_NUMBER() OVER (PARTITION BY run_id ORDER BY attempt_no DESC).

-- Q3. Calculate successful-run SLA compliance by pipeline and logical date.
-- Measure scheduled_at -> completed_at, not first_started_at -> completed_at.
-- Keep RUNNING and FAILED runs visible in a separate status column.

-- Q4. For each pipeline, calculate P50, P95 and maximum successful duration.
-- Use percentile_cont and explain why small samples make percentiles unstable.

-- Q5. Attribute failed attempts by error_class, with retry recovery rate.
-- A run is recovered when final_status = 'SUCCEEDED' and at least one attempt failed.

-- Q6. Detect schedule-to-start delays above 10 minutes and rank the worst pipelines.
-- Use first_started_at - scheduled_at; preserve null starts.

-- Q7. Find stale source watermarks: watermark lag greater than 20 minutes at completion.
-- Compare completed_at with source_watermark; do not compare timestamps as strings.

-- Q8. Build a daily operations summary with run count, success rate, SLA breach count,
-- recovered-run count and P95 duration. Ensure one row per pipeline/date.

-- Q9. Identify the top error class per pipeline using DENSE_RANK, retaining ties.

-- Q10. Produce a single exception feed using UNION ALL for SLA breaches, failed final
-- runs, long scheduler delays and stale watermarks. Include exception_type and run_id.

-- Reference solution Q1
SELECT run_id, pipeline_name, logical_date, final_status,
       ROUND(EXTRACT(EPOCH FROM (completed_at - scheduled_at)) / 60.0, 1) AS end_to_end_minutes,
       ROUND(EXTRACT(EPOCH FROM (first_started_at - scheduled_at)) / 60.0, 1) AS scheduler_delay_minutes
FROM pipeline_runs
ORDER BY logical_date, pipeline_name;

-- Reference solution Q2
WITH ranked AS (
  SELECT a.*, ROW_NUMBER() OVER (
    PARTITION BY run_id ORDER BY attempt_no DESC, attempt_id DESC
  ) AS rn
  FROM pipeline_attempts a
)
SELECT run_id, attempt_no, status, error_class
FROM ranked WHERE rn = 1 ORDER BY run_id;

-- Reference solution Q3
SELECT r.run_id, r.pipeline_name, r.logical_date, r.final_status,
       ROUND(EXTRACT(EPOCH FROM (r.completed_at-r.scheduled_at))/60.0,1) AS duration_minutes,
       s.target_minutes,
       CASE WHEN r.final_status <> 'SUCCEEDED' OR r.completed_at IS NULL THEN NULL
            ELSE r.completed_at-r.scheduled_at <= s.target_minutes * INTERVAL '1 minute'
       END AS met_sla
FROM pipeline_runs r
JOIN pipeline_sla s USING (pipeline_name)
ORDER BY r.logical_date, r.pipeline_name;

-- Reference solution Q4
SELECT r.pipeline_name,
       percentile_cont(0.50) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (completed_at-scheduled_at))/60.0) AS p50_minutes,
       percentile_cont(0.95) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (completed_at-scheduled_at))/60.0) AS p95_minutes,
       MAX(EXTRACT(EPOCH FROM (completed_at-scheduled_at))/60.0) AS max_minutes
FROM pipeline_runs r
WHERE final_status='SUCCEEDED' AND completed_at IS NOT NULL
GROUP BY r.pipeline_name;

-- Reference solution Q5
WITH attempt_flags AS (
  SELECT run_id, COUNT(*) FILTER (WHERE status='FAILED') AS failed_attempts
  FROM pipeline_attempts GROUP BY run_id
)
SELECT r.pipeline_name,
       COUNT(*) FILTER (WHERE f.failed_attempts > 0) AS runs_with_retry_failure,
       COUNT(*) FILTER (WHERE f.failed_attempts > 0 AND r.final_status='SUCCEEDED') AS recovered_runs,
       ROUND(100.0 * COUNT(*) FILTER (WHERE f.failed_attempts > 0 AND r.final_status='SUCCEEDED')
         / NULLIF(COUNT(*) FILTER (WHERE f.failed_attempts > 0),0), 1) AS recovery_pct
FROM pipeline_runs r JOIN attempt_flags f USING (run_id)
GROUP BY r.pipeline_name;

-- Reference solution Q6
SELECT run_id, pipeline_name, first_started_at-scheduled_at AS start_delay
FROM pipeline_runs
WHERE first_started_at IS NOT NULL
  AND first_started_at > scheduled_at + INTERVAL '10 minutes'
ORDER BY start_delay DESC;

-- Reference solution Q7
SELECT run_id, pipeline_name, completed_at-source_watermark AS watermark_lag
FROM pipeline_runs
WHERE completed_at IS NOT NULL AND source_watermark IS NOT NULL
  AND source_watermark < completed_at - INTERVAL '20 minutes'
ORDER BY watermark_lag DESC;

-- Reference solution Q8
WITH attempt_flags AS (
  SELECT run_id, BOOL_OR(status='FAILED') AS had_failed_attempt
  FROM pipeline_attempts GROUP BY run_id
), measured AS (
  SELECT r.*, s.target_minutes,
         EXTRACT(EPOCH FROM (r.completed_at-r.scheduled_at))/60.0 AS duration_minutes,
         COALESCE(a.had_failed_attempt,FALSE) AS had_failed_attempt
  FROM pipeline_runs r JOIN pipeline_sla s USING (pipeline_name)
  LEFT JOIN attempt_flags a USING (run_id)
)
SELECT pipeline_name, logical_date, COUNT(*) AS run_count,
       ROUND(100.0*COUNT(*) FILTER (WHERE final_status='SUCCEEDED')/COUNT(*),1) AS success_pct,
       COUNT(*) FILTER (WHERE final_status='SUCCEEDED' AND duration_minutes > target_minutes) AS sla_breaches,
       COUNT(*) FILTER (WHERE had_failed_attempt AND final_status='SUCCEEDED') AS recovered_runs,
       percentile_cont(0.95) WITHIN GROUP (ORDER BY duration_minutes)
         FILTER (WHERE final_status='SUCCEEDED') AS p95_minutes
FROM measured
GROUP BY pipeline_name, logical_date
ORDER BY logical_date, pipeline_name;

-- Reference solution Q9
WITH errors AS (
  SELECT r.pipeline_name, a.error_class, COUNT(*) AS occurrences,
         DENSE_RANK() OVER (PARTITION BY r.pipeline_name ORDER BY COUNT(*) DESC) AS rnk
  FROM pipeline_attempts a JOIN pipeline_runs r USING (run_id)
  WHERE a.status='FAILED' AND a.error_class IS NOT NULL
  GROUP BY r.pipeline_name, a.error_class
)
SELECT pipeline_name, error_class, occurrences FROM errors WHERE rnk=1;

-- Reference solution Q10
WITH run_metrics AS (
 SELECT r.*, s.target_minutes,
        EXTRACT(EPOCH FROM (r.completed_at-r.scheduled_at))/60.0 AS duration_min,
        EXTRACT(EPOCH FROM (r.first_started_at-r.scheduled_at))/60.0 AS delay_min
 FROM pipeline_runs r JOIN pipeline_sla s USING (pipeline_name)
)
SELECT run_id, pipeline_name, 'SLA_BREACH' AS exception_type
FROM run_metrics WHERE final_status='SUCCEEDED' AND duration_min > target_minutes
UNION ALL
SELECT run_id, pipeline_name, 'FINAL_FAILURE'
FROM run_metrics WHERE final_status='FAILED'
UNION ALL
SELECT run_id, pipeline_name, 'SCHEDULER_DELAY'
FROM run_metrics WHERE delay_min > 10
UNION ALL
SELECT run_id, pipeline_name, 'STALE_WATERMARK'
FROM run_metrics WHERE completed_at IS NOT NULL AND source_watermark < completed_at-INTERVAL '20 minutes'
ORDER BY pipeline_name, run_id, exception_type;

-- Performance notes:
-- 1) Candidate indexes for larger histories:
--    CREATE INDEX ON pipeline_runs (pipeline_name, logical_date);
--    CREATE INDEX ON pipeline_attempts (run_id, attempt_no DESC);
--    CREATE INDEX ON pipeline_runs (scheduled_at) WHERE final_status='SUCCEEDED';
-- 2) Keep timestamp predicates typed and range-based; avoid DATE(timestamp_column) in filters.
-- 3) A covering index may help latest-attempt lookups, but validate with EXPLAIN (ANALYZE, BUFFERS).
-- 4) For high-volume history, partition by logical_date and retain a compact daily aggregate.
-- 5) Percentiles and multi-metric dashboards may scan substantial history; pre-aggregate by pipeline/day
--    when freshness requirements permit, and compare plans using representative data.
--
-- Expected spot checks:
-- - orders_bronze on 2026-12-09 breaches its 30-minute SLA (52 minutes).
-- - payments_silver on 2026-12-09 breaches its 45-minute SLA (75 minutes) but recovers after a retry.
-- - customer_gold on 2026-12-09 breaches its 60-minute SLA (82 minutes) and recovers after a retry.
-- - payments_silver on 2026-12-10 has a failed final run; customer_gold is still running.
