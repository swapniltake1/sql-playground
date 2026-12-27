-- =============================================================================
-- Daily SQL Practice — 2026-12-27
-- Cloud FinOps: Cost Allocation, Budget Burn & Spend Anomaly Detection
-- PostgreSQL 15+
--
-- Run in a disposable database. This script creates an isolated finops_practice
-- schema. Amounts are USD; timestamps are UTC. Sample data intentionally
-- includes invoice revisions, shared resources, missing tags, credits and spikes.
--
-- Practice approach: attempt each numbered problem before reading its solution.
-- Indexes at the end are candidates; validate with representative volumes.
-- =============================================================================

DROP SCHEMA IF EXISTS finops_practice CASCADE;
CREATE SCHEMA finops_practice;
SET search_path = finops_practice, public;

-- -----------------------------------------------------------------------------
-- 0. Setup and realistic sample data
-- -----------------------------------------------------------------------------

CREATE TABLE cloud_accounts (
    account_id text PRIMARY KEY,
    account_name text NOT NULL,
    environment text NOT NULL CHECK (environment IN ('prod','stage','dev','shared'))
);

CREATE TABLE teams (
    team_id text PRIMARY KEY,
    team_name text NOT NULL
);

CREATE TABLE resources (
    resource_id text PRIMARY KEY,
    account_id text NOT NULL REFERENCES cloud_accounts(account_id),
    service_name text NOT NULL,
    region text NOT NULL,
    owner_team_id text REFERENCES teams(team_id),
    is_shared boolean NOT NULL DEFAULT false
);

CREATE TABLE cost_line_items (
    line_item_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_line_id text NOT NULL,
    invoice_month date NOT NULL,
    usage_start timestamptz NOT NULL,
    resource_id text REFERENCES resources(resource_id),
    charge_type text NOT NULL CHECK
      (charge_type IN ('usage','credit','tax','support','commitment_fee')),
    amount_usd numeric(14,4) NOT NULL,
    currency_code char(3) NOT NULL DEFAULT 'USD',
    revision_no integer NOT NULL DEFAULT 1,
    ingested_at timestamptz NOT NULL,
    is_void boolean NOT NULL DEFAULT false
);

CREATE TABLE resource_tags (
    resource_id text NOT NULL REFERENCES resources(resource_id),
    tag_key text NOT NULL,
    tag_value text NOT NULL,
    valid_from date NOT NULL,
    valid_to date,
    PRIMARY KEY (resource_id, tag_key, valid_from),
    CHECK (valid_to IS NULL OR valid_to > valid_from)
);

CREATE TABLE allocation_weights (
    resource_id text NOT NULL REFERENCES resources(resource_id),
    team_id text NOT NULL REFERENCES teams(team_id),
    valid_from date NOT NULL,
    valid_to date,
    allocation_pct numeric(7,4) NOT NULL CHECK
      (allocation_pct > 0 AND allocation_pct <= 100),
    PRIMARY KEY (resource_id, team_id, valid_from),
    CHECK (valid_to IS NULL OR valid_to > valid_from)
);

CREATE TABLE monthly_budgets (
    team_id text NOT NULL REFERENCES teams(team_id),
    budget_month date NOT NULL,
    budget_usd numeric(14,2) NOT NULL CHECK (budget_usd >= 0),
    alert_pct numeric(5,2) NOT NULL DEFAULT 80,
    PRIMARY KEY (team_id, budget_month)
);

CREATE TABLE daily_resource_cost (
    cost_date date NOT NULL,
    resource_id text NOT NULL REFERENCES resources(resource_id),
    net_cost_usd numeric(14,4) NOT NULL,
    PRIMARY KEY (cost_date, resource_id)
);

INSERT INTO cloud_accounts VALUES
('A-PROD','Production Platform','prod'),
('A-DATA','Data Platform','prod'),
('A-SHARED','Shared Services','shared');

INSERT INTO teams VALUES
('T-APP','Application Engineering'),
('T-DATA','Data Engineering'),
('T-SEC','Security'),
('T-PLAT','Platform Engineering');

INSERT INTO resources VALUES
('vm-api-01','A-PROD','Compute','us-east-1','T-APP',false),
('db-core-01','A-PROD','Managed Database','us-east-1','T-APP',false),
('wh-etl-01','A-DATA','Cloud Warehouse','ap-south-1','T-DATA',false),
('obj-logs-01','A-SHARED','Object Storage','ap-south-1',NULL,true),
('nat-shared-01','A-SHARED','Network Egress','us-east-1',NULL,true),
('sec-scan-01','A-SHARED','Security Scanner','global',NULL,true);

INSERT INTO cost_line_items
(source_line_id,invoice_month,usage_start,resource_id,charge_type,amount_usd,currency_code,revision_no,ingested_at,is_void)
VALUES
('L-001','2026-12-01','2026-12-01 01:00+00','vm-api-01','usage',120,'USD',1,'2026-12-02 03:00+00',false),
('L-001','2026-12-01','2026-12-01 01:00+00','vm-api-01','usage',118,'USD',2,'2026-12-03 03:00+00',false),
('L-002','2026-12-01','2026-12-01 02:00+00','db-core-01','usage',210,'USD',1,'2026-12-02 03:00+00',false),
('L-003','2026-12-01','2026-12-02 02:00+00','wh-etl-01','usage',95,'USD',1,'2026-12-03 03:00+00',false),
('L-004','2026-12-01','2026-12-02 04:00+00','obj-logs-01','usage',60,'USD',1,'2026-12-03 03:00+00',false),
('L-005','2026-12-01','2026-12-02 05:00+00','nat-shared-01','usage',80,'USD',1,'2026-12-03 03:00+00',false),
('L-006','2026-12-01','2026-12-03 02:00+00','sec-scan-01','usage',45,'USD',1,'2026-12-04 03:00+00',false),
('L-007','2026-12-01','2026-12-03 02:00+00','vm-api-01','credit',-15,'USD',1,'2026-12-04 03:00+00',false),
('L-008','2026-12-01','2026-12-04 02:00+00','wh-etl-01','usage',310,'USD',1,'2026-12-05 03:00+00',false),
('L-009','2026-12-01','2026-12-04 02:00+00',NULL,'support',25,'USD',1,'2026-12-05 03:00+00',false),
('L-010','2026-12-01','2026-12-05 02:00+00','db-core-01','usage',210,'USD',1,'2026-12-06 03:00+00',true),
('L-011','2026-12-01','2026-12-05 02:00+00','db-core-01','usage',205,'USD',2,'2026-12-07 03:00+00',false),
('L-012','2026-12-01','2026-12-06 02:00+00','nat-shared-01','usage',75,'USD',1,'2026-12-07 03:00+00',false),
('L-013','2026-12-01','2026-12-07 02:00+00','obj-logs-01','usage',58,'USD',1,'2026-12-08 03:00+00',false),
('L-014','2026-12-01','2026-12-08 02:00+00','vm-api-01','usage',125,'USD',1,'2026-12-09 03:00+00',false),
('L-015','2026-12-01','2026-12-09 02:00+00','wh-etl-01','usage',102,'USD',1,'2026-12-10 03:00+00',false);

INSERT INTO resource_tags VALUES
('vm-api-01','cost_center','CC-APP','2026-01-01',NULL),
('db-core-01','cost_center','CC-APP','2026-01-01',NULL),
('wh-etl-01','cost_center','CC-DATA','2026-01-01',NULL),
('obj-logs-01','data_class','observability','2026-01-01',NULL),
('nat-shared-01','service_owner','platform','2026-01-01',NULL);

INSERT INTO allocation_weights VALUES
('obj-logs-01','T-APP','2026-01-01',NULL,50),
('obj-logs-01','T-DATA','2026-01-01',NULL,30),
('obj-logs-01','T-SEC','2026-01-01',NULL,20),
('nat-shared-01','T-APP','2026-01-01',NULL,40),
('nat-shared-01','T-DATA','2026-01-01',NULL,40),
('nat-shared-01','T-SEC','2026-01-01',NULL,20),
('sec-scan-01','T-APP','2026-01-01',NULL,25),
('sec-scan-01','T-DATA','2026-01-01',NULL,25),
('sec-scan-01','T-SEC','2026-01-01',NULL,50);

INSERT INTO monthly_budgets VALUES
('T-APP','2026-12-01',900,80),
('T-DATA','2026-12-01',700,80),
('T-SEC','2026-12-01',300,80),
('T-PLAT','2026-12-01',500,80);

-- Daily resource totals used by the anomaly exercise. The spike on Dec 4
-- is intentional; this table represents a curated daily aggregate.
INSERT INTO daily_resource_cost VALUES
('2026-12-01','vm-api-01',38),('2026-12-02','vm-api-01',40),
('2026-12-03','vm-api-01',39),('2026-12-04','vm-api-01',41),
('2026-12-05','vm-api-01',40),('2026-12-06','vm-api-01',39),
('2026-12-07','vm-api-01',42),('2026-12-08','vm-api-01',40),
('2026-12-09','vm-api-01',39),('2026-12-10','vm-api-01',125),
('2026-12-01','wh-etl-01',30),('2026-12-02','wh-etl-01',32),
('2026-12-03','wh-etl-01',31),('2026-12-04','wh-etl-01',33),
('2026-12-05','wh-etl-01',31),('2026-12-06','wh-etl-01',32),
('2026-12-07','wh-etl-01',34),('2026-12-08','wh-etl-01',33),
('2026-12-09','wh-etl-01',32),('2026-12-10','wh-etl-01',35);

-- -----------------------------------------------------------------------------
-- Problems and optimized reference solutions
-- -----------------------------------------------------------------------------

-- Q1. Canonicalize invoice line items.
-- Problem: retain the latest revision for each source_line_id. A winning void
-- removes the logical line; an older active revision must not reappear.
-- Optimization: rank narrow source keys and revisions once, then filter voids.
WITH ranked AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) AS rn
    FROM cost_line_items c
)
SELECT source_line_id, invoice_month, usage_start, resource_id,
       charge_type, amount_usd
FROM ranked
WHERE rn=1 AND NOT is_void
ORDER BY usage_start, source_line_id;

-- Q2. Produce net spend by service and account.
-- Problem: calculate canonical net spend, retaining credits and separating
-- unlinked charges instead of silently dropping them.
-- Optimization: canonicalize before aggregation; LEFT JOIN preserves charges
-- without a resource mapping.
WITH ranked AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) rn
    FROM cost_line_items c
),
canonical AS (
    SELECT * FROM ranked WHERE rn=1 AND NOT is_void
)
SELECT a.account_name,
       COALESCE(r.service_name,'UNMAPPED') AS service_name,
       SUM(c.amount_usd) AS net_cost_usd,
       COUNT(*) AS line_count
FROM canonical c
LEFT JOIN resources r USING (resource_id)
LEFT JOIN cloud_accounts a ON a.account_id=r.account_id
GROUP BY a.account_name, COALESCE(r.service_name,'UNMAPPED')
ORDER BY net_cost_usd DESC;

-- Q3. Allocate shared-resource spend to teams.
-- Problem: distribute shared-resource charges using effective-dated allocation
-- weights, and report any amount not fully allocated.
-- Optimization: aggregate resource spend to one row per resource first. This
-- prevents multiplying invoice rows by multiple allocation-weight rows.
WITH ranked AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) rn
    FROM cost_line_items c
),
resource_spend AS (
    SELECT resource_id, SUM(amount_usd) AS spend_usd
    FROM ranked
    WHERE rn=1 AND NOT is_void AND resource_id IS NOT NULL
    GROUP BY resource_id
),
allocated AS (
    SELECT s.resource_id, w.team_id,
           s.spend_usd*w.allocation_pct/100.0 AS allocated_usd,
           w.allocation_pct
    FROM resource_spend s
    JOIN resources r USING (resource_id)
    JOIN allocation_weights w
      ON w.resource_id=s.resource_id
     AND DATE '2026-12-27' >= w.valid_from
     AND (w.valid_to IS NULL OR DATE '2026-12-27' < w.valid_to)
    WHERE r.is_shared
)
SELECT t.team_name, ROUND(SUM(a.allocated_usd),2) AS allocated_usd,
       ROUND(SUM(a.allocation_pct),2) AS allocation_pct
FROM allocated a
JOIN teams t USING (team_id)
GROUP BY t.team_name
ORDER BY allocated_usd DESC;

-- Q4. Find resources with missing ownership or cost-allocation metadata.
-- Problem: list active resources without an owner, and resources missing a
-- current cost_center tag. Shared resources are allowed to have no direct owner
-- only when a valid allocation rule exists.
-- Optimization: NOT EXISTS is an anti-semi join and avoids duplicate rows that
-- a LEFT JOIN to multiple tag versions could produce.
SELECT r.resource_id, r.service_name, r.is_shared,
       CASE
         WHEN r.owner_team_id IS NULL AND NOT EXISTS (
           SELECT 1 FROM allocation_weights w
           WHERE w.resource_id=r.resource_id
             AND DATE '2026-12-27' >= w.valid_from
             AND (w.valid_to IS NULL OR DATE '2026-12-27' < w.valid_to)
         ) THEN 'MISSING_OWNER_AND_ALLOCATION'
         WHEN NOT EXISTS (
           SELECT 1 FROM resource_tags t
           WHERE t.resource_id=r.resource_id
             AND t.tag_key='cost_center'
             AND DATE '2026-12-27' >= t.valid_from
             AND (t.valid_to IS NULL OR DATE '2026-12-27' < t.valid_to)
         ) THEN 'MISSING_COST_CENTER'
         ELSE 'REVIEW'
       END AS control_status
FROM resources r
WHERE r.owner_team_id IS NULL
   OR NOT EXISTS (
       SELECT 1 FROM resource_tags t
       WHERE t.resource_id=r.resource_id
         AND t.tag_key='cost_center'
         AND DATE '2026-12-27' >= t.valid_from
         AND (t.valid_to IS NULL OR DATE '2026-12-27' < t.valid_to)
   )
ORDER BY r.resource_id;

-- Q5. Calculate month-to-date team spend against budget.
-- Problem: assign direct-resource spend to its owner and shared-resource spend
-- by allocation percentage, then calculate budget utilization.
-- Optimization: reduce canonical billing lines to resource grain, apply the
-- effective allocation once, and join one budget row per team/month.
WITH ranked AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) rn
    FROM cost_line_items c
),
resource_spend AS (
    SELECT resource_id, SUM(amount_usd) AS amount_usd
    FROM ranked
    WHERE rn=1 AND NOT is_void AND resource_id IS NOT NULL
    GROUP BY resource_id
),
team_cost AS (
    SELECT r.owner_team_id AS team_id, s.amount_usd AS cost_usd
    FROM resource_spend s JOIN resources r USING (resource_id)
    WHERE NOT r.is_shared AND r.owner_team_id IS NOT NULL
    UNION ALL
    SELECT w.team_id, s.amount_usd*w.allocation_pct/100.0
    FROM resource_spend s
    JOIN resources r USING (resource_id)
    JOIN allocation_weights w
      ON w.resource_id=s.resource_id
     AND DATE '2026-12-27' >= w.valid_from
     AND (w.valid_to IS NULL OR DATE '2026-12-27' < w.valid_to)
    WHERE r.is_shared
),
team_month AS (
    SELECT team_id, SUM(cost_usd) AS spend_usd
    FROM team_cost GROUP BY team_id
)
SELECT t.team_name, b.budget_usd,
       ROUND(COALESCE(m.spend_usd,0),2) AS mtd_spend_usd,
       ROUND(100*COALESCE(m.spend_usd,0)/NULLIF(b.budget_usd,0),2)
         AS budget_used_pct,
       CASE WHEN COALESCE(m.spend_usd,0) >= b.budget_usd THEN 'OVER_BUDGET'
            WHEN 100*COALESCE(m.spend_usd,0)/NULLIF(b.budget_usd,0) >= b.alert_pct
              THEN 'NEAR_LIMIT'
            ELSE 'ON_TRACK' END AS budget_status
FROM monthly_budgets b
JOIN teams t USING (team_id)
LEFT JOIN team_month m USING (team_id)
WHERE b.budget_month=DATE '2026-12-01'
ORDER BY budget_used_pct DESC NULLS LAST;

-- Q6. Detect daily resource spend anomalies.
-- Problem: flag daily spend above both 2x the trailing seven-observation median
-- and a minimum absolute increase of $40. Use prior observations only.
-- Optimization: a window frame avoids a self-join; the current day is excluded
-- so the spike cannot inflate its own baseline.
SELECT d.resource_id, d.cost_date, d.net_cost_usd,
       ROUND(b.prior_median::numeric,2) AS prior_median_usd,
       ROUND((d.net_cost_usd-b.prior_median)::numeric,2) AS excess_usd
FROM daily_resource_cost d
CROSS JOIN LATERAL (
    SELECT PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY prior.net_cost_usd)
             AS prior_median
    FROM (
        SELECT p.net_cost_usd
        FROM daily_resource_cost p
        WHERE p.resource_id=d.resource_id
          AND p.cost_date<d.cost_date
        ORDER BY p.cost_date DESC
        LIMIT 7
    ) prior
) b
WHERE b.prior_median IS NOT NULL
  AND d.net_cost_usd > 2*b.prior_median
  AND d.net_cost_usd-b.prior_median >= 40
ORDER BY d.cost_date, d.resource_id;

-- Q7. Rank top cost drivers within each account.
-- Problem: rank services by net spend and calculate cumulative share of account
-- spend to identify the small set of dominant cost drivers.
-- Optimization: aggregate first, then apply window totals/ranks to the compact
-- account-service result instead of raw line items.
WITH ranked AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) rn
    FROM cost_line_items c
),
service_cost AS (
    SELECT r.account_id, r.service_name, SUM(c.amount_usd) AS spend_usd
    FROM ranked c
    JOIN resources r USING (resource_id)
    WHERE c.rn=1 AND NOT c.is_void
    GROUP BY r.account_id, r.service_name
),
metrics AS (
    SELECT *,
           SUM(spend_usd) OVER (PARTITION BY account_id) AS account_spend,
           SUM(spend_usd) OVER (
             PARTITION BY account_id ORDER BY spend_usd DESC, service_name
             ROWS UNBOUNDED PRECEDING
           ) AS cumulative_spend,
           DENSE_RANK() OVER (
             PARTITION BY account_id ORDER BY spend_usd DESC
           ) AS spend_rank
    FROM service_cost
)
SELECT account_id, service_name, spend_usd, spend_rank,
       ROUND(100*cumulative_spend/NULLIF(account_spend,0),2)
         AS cumulative_share_pct
FROM metrics
ORDER BY account_id, spend_rank, service_name;

-- Q8. Reconcile shared-resource allocation weights.
-- Problem: identify shared resources whose active allocation weights do not
-- total exactly 100%, and resources with no active allocation rule.
-- Optimization: LEFT JOIN plus one GROUP BY preserves the no-rule case and
-- performs a single pass over effective rows.
SELECT r.resource_id,
       COALESCE(SUM(w.allocation_pct),0) AS total_allocation_pct,
       COUNT(w.team_id) AS allocation_rows,
       CASE WHEN COUNT(w.team_id)=0 THEN 'NO_ALLOCATION'
            WHEN SUM(w.allocation_pct) <> 100 THEN 'WEIGHTS_NOT_100'
            ELSE 'VALID' END AS allocation_status
FROM resources r
LEFT JOIN allocation_weights w
  ON w.resource_id=r.resource_id
 AND DATE '2026-12-27' >= w.valid_from
 AND (w.valid_to IS NULL OR DATE '2026-12-27' < w.valid_to)
WHERE r.is_shared
GROUP BY r.resource_id
ORDER BY r.resource_id;

-- Q9. Estimate month-end spend using observed daily run rate.
-- Problem: for each team, estimate month-end spend from month-to-date allocated
-- cost divided by elapsed calendar days. Make the forecast assumptions visible.
-- Optimization: aggregate once per team, then compute projections; generate
-- month boundaries once in a one-row params CTE.
WITH params AS (
    SELECT DATE '2026-12-01' AS month_start,
           DATE '2026-12-27' AS as_of_date,
           (DATE '2027-01-01' - DATE '2026-12-01')::numeric AS month_days
),
ranked AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) rn
    FROM cost_line_items c
),
resource_spend AS (
    SELECT resource_id, SUM(amount_usd) AS amount_usd
    FROM ranked, params p
    WHERE rn=1 AND NOT is_void
      AND usage_start >= p.month_start
      AND usage_start < p.as_of_date + INTERVAL '1 day'
      AND resource_id IS NOT NULL
    GROUP BY resource_id
),
team_cost AS (
    SELECT r.owner_team_id AS team_id, s.amount_usd AS cost_usd
    FROM resource_spend s JOIN resources r USING (resource_id)
    WHERE NOT r.is_shared AND r.owner_team_id IS NOT NULL
    UNION ALL
    SELECT w.team_id, s.amount_usd*w.allocation_pct/100.0
    FROM resource_spend s
    JOIN resources r USING (resource_id)
    JOIN allocation_weights w
      ON w.resource_id=s.resource_id
     AND DATE '2026-12-27' >= w.valid_from
     AND (w.valid_to IS NULL OR DATE '2026-12-27' < w.valid_to)
    WHERE r.is_shared
),
team_mtd AS (
    SELECT team_id, SUM(cost_usd) AS mtd_cost
    FROM team_cost GROUP BY team_id
)
SELECT t.team_name, ROUND(COALESCE(m.mtd_cost,0),2) AS mtd_cost_usd,
       p.as_of_date,
       ROUND(COALESCE(m.mtd_cost,0) /
             NULLIF((p.as_of_date-p.month_start+1),0)
             * p.month_days,2) AS projected_month_end_usd,
       ROUND(b.budget_usd,2) AS budget_usd
FROM monthly_budgets b
JOIN teams t USING (team_id)
CROSS JOIN params p
LEFT JOIN team_mtd m USING (team_id)
WHERE b.budget_month=p.month_start
ORDER BY projected_month_end_usd DESC;

-- Q10. Build a consolidated FinOps exception queue.
-- Problem: combine over-budget teams, unallocated shared resources, and
-- untagged/unowned resources into a single actionable exception feed.
-- Optimization: normalize each control to the same narrow shape with UNION ALL;
-- UNION ALL avoids an unnecessary distinct sort because controls are independent.
WITH ranked_lines AS (
    SELECT c.*,
           ROW_NUMBER() OVER (
             PARTITION BY source_line_id
             ORDER BY revision_no DESC, ingested_at DESC, line_item_id DESC
           ) AS rn
    FROM cost_line_items c
),
canonical_lines AS (
    SELECT * FROM ranked_lines WHERE rn=1 AND NOT is_void
),
budget_spend AS (
    SELECT b.team_id, b.budget_usd,
           COALESCE(SUM(c.amount_usd),0) AS spend_usd
    FROM monthly_budgets b
    LEFT JOIN resources r ON r.owner_team_id=b.team_id AND NOT r.is_shared
    LEFT JOIN canonical_lines c ON c.resource_id=r.resource_id
      AND c.invoice_month=b.budget_month
    WHERE b.budget_month=DATE '2026-12-01'
    GROUP BY b.team_id,b.budget_usd
),
exceptions AS (
    SELECT 'BUDGET'::text AS exception_type, team_id AS object_id,
           ROUND(spend_usd-budget_usd,2)::numeric AS exposure_usd,
           'Team spend exceeds budget'::text AS detail
    FROM budget_spend WHERE spend_usd>budget_usd
    UNION ALL
    SELECT 'SHARED_ALLOCATION',r.resource_id,0::numeric,
           'Shared resource allocation does not total 100%'
    FROM resources r
    LEFT JOIN allocation_weights w
      ON w.resource_id=r.resource_id
     AND DATE '2026-12-27'>=w.valid_from
     AND (w.valid_to IS NULL OR DATE '2026-12-27'<w.valid_to)
    WHERE r.is_shared
    GROUP BY r.resource_id
    HAVING COALESCE(SUM(w.allocation_pct),0)<>100
    UNION ALL
    SELECT 'TAG_OR_OWNER',r.resource_id,0::numeric,
           'Missing cost center or direct/shared ownership mapping'
    FROM resources r
    WHERE r.owner_team_id IS NULL
       OR NOT EXISTS (
         SELECT 1 FROM resource_tags t
         WHERE t.resource_id=r.resource_id AND t.tag_key='cost_center'
           AND DATE '2026-12-27'>=t.valid_from
           AND (t.valid_to IS NULL OR DATE '2026-12-27'<t.valid_to)
       )
)
SELECT exception_type, object_id, exposure_usd, detail
FROM exceptions
ORDER BY exception_type, exposure_usd DESC, object_id;

-- -----------------------------------------------------------------------------
-- Performance lab: candidate indexes and operational notes
-- -----------------------------------------------------------------------------

-- Revision-aware invoice canonicalization.
CREATE INDEX ix_finops_line_revision
ON cost_line_items (source_line_id, revision_no DESC, ingested_at DESC, line_item_id DESC)
INCLUDE (is_void, amount_usd, resource_id, invoice_month, usage_start);

-- Resource/date cost retrieval and joins.
CREATE INDEX ix_finops_line_resource_month
ON cost_line_items (resource_id, invoice_month)
INCLUDE (amount_usd, source_line_id, revision_no, is_void);

-- Effective-dated tag and allocation lookups.
CREATE INDEX ix_finops_tags_current
ON resource_tags (resource_id, tag_key, valid_from DESC)
INCLUDE (valid_to, tag_value);

CREATE INDEX ix_finops_allocation_current
ON allocation_weights (resource_id, valid_from DESC)
INCLUDE (valid_to, team_id, allocation_pct);

-- Daily anomaly timeline.
CREATE INDEX ix_finops_daily_resource_date
ON daily_resource_cost (resource_id, cost_date)
INCLUDE (net_cost_usd);

-- Suggested experiments:
-- 1. Run EXPLAIN (ANALYZE, BUFFERS) before and after each candidate index.
-- 2. Compare raw-line aggregation with canonicalized, resource-grain aggregation.
-- 3. For large billing histories, RANGE-partition by invoice_month or usage_start;
--    keep partition predicates direct and sargable to enable pruning.
-- 4. Materialize daily resource/team cost facts for repeated dashboards, but
--    retain source_line_id lineage and a reproducible restatement process.
-- 5. Validate allocation weights sum to 100% for every effective interval.
-- 6. Do not mix currencies: convert using an explicit, effective-dated FX policy
--    before aggregation if non-USD line items are introduced.
-- 7. Credits, taxes, support and commitment fees need an agreed allocation policy.
-- 8. Forecasts based on average daily run rate are directional; account for
--    seasonality, month-end batch jobs, one-time purchases and committed spend.
-- 9. Avoid wrapping indexed timestamp columns in DATE() in production filters.
-- 10. Refresh statistics after large loads; benchmark indexes at production scale.

-- -----------------------------------------------------------------------------
-- Expected spot checks
-- -----------------------------------------------------------------------------
-- Q1: L-001 resolves to revision 2 ($118); voided L-010 is excluded.
-- Q2: unlinked support spend remains visible as UNMAPPED.
-- Q3: shared resources are distributed across teams using active percentages.
-- Q6: vm-api-01 on 2026-12-10 is the intentional high-spend anomaly.
-- Q8: each seeded shared resource has 100% allocation; no missing weight set.
-- Q10: the exception feed exposes untagged/shared resources and budget controls.
