-- =============================================================================
-- Daily SQL Practice — 2026-12-25
-- Renewable Energy Dispatch, Battery Storage & Grid Imbalance Analytics
-- PostgreSQL 15+
--
-- Run independently in a disposable database. This script creates its own
-- energy_dispatch_practice schema with synthetic wind/solar forecasts, actual
-- generation, battery telemetry, market prices, dispatch instructions and
-- imbalance settlement data.
--
-- All timestamps are UTC. Power is MW, energy is MWh, price is currency/MWh.
-- =============================================================================

DROP SCHEMA IF EXISTS energy_dispatch_practice CASCADE;
CREATE SCHEMA energy_dispatch_practice;
SET search_path = energy_dispatch_practice, public;

CREATE TABLE assets (
    asset_id text PRIMARY KEY,
    asset_type text NOT NULL CHECK (asset_type IN ('wind','solar','battery')),
    region text NOT NULL,
    rated_mw numeric(10,2) NOT NULL CHECK (rated_mw > 0),
    efficiency numeric(6,4) NOT NULL DEFAULT 1 CHECK (efficiency > 0 AND efficiency <= 1)
);

CREATE TABLE generation_forecast (
    forecast_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    asset_id text NOT NULL REFERENCES assets(asset_id),
    interval_start timestamptz NOT NULL,
    forecast_version integer NOT NULL,
    forecast_mw numeric(12,3) NOT NULL CHECK (forecast_mw >= 0),
    issued_at timestamptz NOT NULL
);

CREATE TABLE generation_actual_raw (
    event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_event_id text NOT NULL,
    asset_id text NOT NULL REFERENCES assets(asset_id),
    interval_start timestamptz NOT NULL,
    revision_no integer NOT NULL,
    actual_mw numeric(12,3) NOT NULL,
    is_tombstone boolean NOT NULL DEFAULT false,
    ingested_at timestamptz NOT NULL
);

CREATE TABLE battery_reading_raw (
    reading_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_event_id text NOT NULL,
    asset_id text NOT NULL REFERENCES assets(asset_id),
    sampled_at timestamptz NOT NULL,
    revision_no integer NOT NULL,
    state_of_charge_pct numeric(6,3) NOT NULL CHECK (state_of_charge_pct BETWEEN 0 AND 100),
    charge_mw numeric(10,3) NOT NULL DEFAULT 0,
    discharge_mw numeric(10,3) NOT NULL DEFAULT 0,
    is_tombstone boolean NOT NULL DEFAULT false,
    ingested_at timestamptz NOT NULL
);

CREATE TABLE market_price (
    region text NOT NULL,
    interval_start timestamptz NOT NULL,
    price_version integer NOT NULL,
    price_per_mwh numeric(12,3) NOT NULL,
    published_at timestamptz NOT NULL,
    PRIMARY KEY(region, interval_start, price_version)
);

CREATE TABLE dispatch_instruction (
    instruction_id text PRIMARY KEY,
    asset_id text NOT NULL REFERENCES assets(asset_id),
    interval_start timestamptz NOT NULL,
    instruction_version integer NOT NULL,
    target_mw numeric(12,3) NOT NULL,
    status text NOT NULL CHECK (status IN ('issued','cancelled','superseded')),
    issued_at timestamptz NOT NULL
);

CREATE TABLE imbalance_settlement (
    settlement_id text PRIMARY KEY,
    region text NOT NULL,
    interval_start timestamptz NOT NULL,
    metered_mwh numeric(12,3) NOT NULL,
    contracted_mwh numeric(12,3) NOT NULL,
    settlement_price numeric(12,3) NOT NULL,
    settlement_status text NOT NULL CHECK (settlement_status IN ('provisional','final','reversed'))
);

INSERT INTO assets VALUES
('WIND-N1','wind','NORTH',120,1.0),
('WIND-N2','wind','NORTH',80,1.0),
('SOLAR-S1','solar','SOUTH',100,1.0),
('BESS-N1','battery','NORTH',50,0.92),
('BESS-S1','battery','SOUTH',40,0.90);

INSERT INTO generation_forecast(asset_id,interval_start,forecast_version,forecast_mw,issued_at) VALUES
('WIND-N1','2026-12-25 08:00+00',1,85,'2026-12-25 06:00+00'),
('WIND-N1','2026-12-25 08:00+00',2,92,'2026-12-25 07:00+00'),
('WIND-N2','2026-12-25 08:00+00',1,58,'2026-12-25 06:00+00'),
('SOLAR-S1','2026-12-25 08:00+00',1,40,'2026-12-25 06:00+00'),
('WIND-N1','2026-12-25 09:00+00',1,88,'2026-12-25 07:00+00'),
('WIND-N2','2026-12-25 09:00+00',1,60,'2026-12-25 07:00+00'),
('SOLAR-S1','2026-12-25 09:00+00',1,55,'2026-12-25 07:00+00'),
('WIND-N1','2026-12-25 10:00+00',1,90,'2026-12-25 08:00+00'),
('WIND-N2','2026-12-25 10:00+00',1,62,'2026-12-25 08:00+00'),
('SOLAR-S1','2026-12-25 10:00+00',1,70,'2026-12-25 08:00+00');

INSERT INTO generation_actual_raw
(source_event_id,asset_id,interval_start,revision_no,actual_mw,is_tombstone,ingested_at) VALUES
('N1-08','WIND-N1','2026-12-25 08:00+00',1,89,false,'2026-12-25 08:05+00'),
('N1-08','WIND-N1','2026-12-25 08:00+00',1,89,false,'2026-12-25 08:07+00'), -- replay
('N1-08','WIND-N1','2026-12-25 08:00+00',2,94,false,'2026-12-25 08:15+00'), -- correction
('N2-08','WIND-N2','2026-12-25 08:00+00',1,54,false,'2026-12-25 08:06+00'),
('S1-08','SOLAR-S1','2026-12-25 08:00+00',1,36,false,'2026-12-25 08:06+00'),
('N1-09','WIND-N1','2026-12-25 09:00+00',1,80,false,'2026-12-25 09:05+00'),
('N2-09','WIND-N2','2026-12-25 09:00+00',1,65,false,'2026-12-25 09:05+00'),
('S1-09','SOLAR-S1','2026-12-25 09:00+00',1,52,false,'2026-12-25 09:05+00'),
('N1-10','WIND-N1','2026-12-25 10:00+00',1,0,true,'2026-12-25 10:10+00'); -- winning tombstone

INSERT INTO battery_reading_raw
(source_event_id,asset_id,sampled_at,revision_no,state_of_charge_pct,charge_mw,discharge_mw,is_tombstone,ingested_at) VALUES
('BN1-08','BESS-N1','2026-12-25 08:00+00',1,42,0,10,false,'2026-12-25 08:01+00'),
('BN1-09','BESS-N1','2026-12-25 09:00+00',1,35,0,8,false,'2026-12-25 09:01+00'),
('BN1-10','BESS-N1','2026-12-25 10:00+00',1,30,4,0,false,'2026-12-25 10:01+00'),
('BS1-08','BESS-S1','2026-12-25 08:00+00',1,88,0,0,false,'2026-12-25 08:01+00'),
('BS1-09','BESS-S1','2026-12-25 09:00+00',1,92,5,0,false,'2026-12-25 09:01+00'),
('BS1-10','BESS-S1','2026-12-25 10:00+00',1,96,0,0,false,'2026-12-25 10:01+00');

INSERT INTO market_price VALUES
('NORTH','2026-12-25 08:00+00',1,72,'2026-12-25 07:00+00'),
('NORTH','2026-12-25 08:00+00',2,78,'2026-12-25 07:30+00'),
('SOUTH','2026-12-25 08:00+00',1,65,'2026-12-25 07:00+00'),
('NORTH','2026-12-25 09:00+00',1,110,'2026-12-25 08:00+00'),
('SOUTH','2026-12-25 09:00+00',1,42,'2026-12-25 08:00+00'),
('NORTH','2026-12-25 10:00+00',1,35,'2026-12-25 09:00+00'),
('SOUTH','2026-12-25 10:00+00',1,28,'2026-12-25 09:00+00');

INSERT INTO dispatch_instruction VALUES
('D-01','WIND-N1','2026-12-25 08:00+00',1,90,'superseded','2026-12-25 07:00+00'),
('D-02','WIND-N1','2026-12-25 08:00+00',2,95,'issued','2026-12-25 07:30+00'),
('D-03','WIND-N2','2026-12-25 08:00+00',1,55,'issued','2026-12-25 07:30+00'),
('D-04','SOLAR-S1','2026-12-25 08:00+00',1,38,'issued','2026-12-25 07:30+00');

INSERT INTO imbalance_settlement VALUES
('SET-N-08','NORTH','2026-12-25 08:00+00',148,145,78,'final'),
('SET-S-08','SOUTH','2026-12-25 08:00+00',36,40,65,'final'),
('SET-N-09','NORTH','2026-12-25 09:00+00',137,150,110,'provisional'),
('SET-S-09','SOUTH','2026-12-25 09:00+00',52,48,42,'final');

-- =============================================================================
-- Problems and optimized reference solutions
-- =============================================================================

-- Q1. Canonicalize generation telemetry.
-- Problem: keep the highest revision per source event, break ties by latest
-- ingestion, and remove a winning tombstone rather than reviving old data.
-- Optimization: rank narrow event rows once; apply tombstone filtering after
-- ranking. Filtering tombstones before ranking can resurrect superseded data.
WITH ranked AS (
    SELECT g.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
           ) AS rn
    FROM generation_actual_raw g
)
SELECT source_event_id, asset_id, interval_start, actual_mw
FROM ranked
WHERE rn=1 AND NOT is_tombstone
ORDER BY interval_start, asset_id;

-- Q2. Calculate forecast accuracy by asset and interval.
-- Problem: compare latest forecast version with canonical actual generation;
-- report absolute error and signed bias.
-- Optimization: independently reduce each source to one row per asset/interval
-- before joining, preventing replay/version fanout.
WITH forecast_ranked AS (
    SELECT f.*,
           ROW_NUMBER() OVER (
               PARTITION BY asset_id, interval_start
               ORDER BY forecast_version DESC, issued_at DESC
           ) rn
    FROM generation_forecast f
),
forecast_latest AS (
    SELECT * FROM forecast_ranked WHERE rn=1
),
actual_ranked AS (
    SELECT a.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
           ) rn
    FROM generation_actual_raw a
),
actual_latest AS (
    SELECT * FROM actual_ranked WHERE rn=1 AND NOT is_tombstone
)
SELECT f.asset_id, f.interval_start, f.forecast_mw, a.actual_mw,
       ROUND(ABS(a.actual_mw-f.forecast_mw),3) AS absolute_error_mw,
       ROUND(a.actual_mw-f.forecast_mw,3) AS signed_bias_mw
FROM forecast_latest f
LEFT JOIN actual_latest a
  ON a.asset_id=f.asset_id AND a.interval_start=f.interval_start
ORDER BY f.asset_id, f.interval_start;

-- Q3. Compute regional renewable generation and forecast shortfall.
-- Problem: aggregate canonical actual generation by region/interval and compare
-- with the latest forecast total. Missing actuals must remain visible.
-- Optimization: aggregate each fact stream to the same region/interval grain
-- before joining; never join raw asset rows directly to other raw facts.
WITH fr AS (
    SELECT f.*,
           ROW_NUMBER() OVER (
               PARTITION BY asset_id, interval_start
               ORDER BY forecast_version DESC, issued_at DESC
           ) rn
    FROM generation_forecast f
),
ar AS (
    SELECT a.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
           ) rn
    FROM generation_actual_raw a
),
forecast_region AS (
    SELECT a.region, f.interval_start, SUM(f.forecast_mw) forecast_mw
    FROM fr f JOIN assets a USING(asset_id)
    WHERE f.rn=1 AND a.asset_type IN ('wind','solar')
    GROUP BY a.region, f.interval_start
),
actual_region AS (
    SELECT a.region, g.interval_start, SUM(g.actual_mw) actual_mw
    FROM ar g JOIN assets a USING(asset_id)
    WHERE g.rn=1 AND NOT g.is_tombstone
      AND a.asset_type IN ('wind','solar')
    GROUP BY a.region, g.interval_start
)
SELECT f.region, f.interval_start, f.forecast_mw,
       COALESCE(a.actual_mw,0) actual_mw,
       ROUND(COALESCE(a.actual_mw,0)-f.forecast_mw,3) variance_mw
FROM forecast_region f
LEFT JOIN actual_region a USING(region,interval_start)
ORDER BY f.region,f.interval_start;

-- Q4. Derive battery charge/discharge energy and state-of-charge movement.
-- Problem: calculate interval energy using consecutive readings one hour apart;
-- flag apparent SoC jumps greater than 20 percentage points.
-- Optimization: use LAG once in a window; enforce expected interval duration
-- before treating MW as MWh. A telemetry gap must not be silently interpolated.
WITH ranked AS (
    SELECT b.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, reading_id DESC
           ) rn
    FROM battery_reading_raw b
),
canonical AS (
    SELECT * FROM ranked WHERE rn=1 AND NOT is_tombstone
),
ordered AS (
    SELECT c.*,
           LAG(sampled_at) OVER w prior_at,
           LAG(state_of_charge_pct) OVER w prior_soc
    FROM canonical c
    WINDOW w AS (PARTITION BY asset_id ORDER BY sampled_at)
)
SELECT asset_id, sampled_at,
       ROUND(charge_mw * EXTRACT(EPOCH FROM (sampled_at-prior_at))/3600.0,3) charge_mwh,
       ROUND(discharge_mw * EXTRACT(EPOCH FROM (sampled_at-prior_at))/3600.0,3) discharge_mwh,
       ROUND(state_of_charge_pct-prior_soc,3) soc_change_pct,
       CASE WHEN ABS(state_of_charge_pct-prior_soc)>20 THEN 'SOC_JUMP' END exception
FROM ordered
WHERE prior_at IS NOT NULL
  AND sampled_at-prior_at=INTERVAL '1 hour'
ORDER BY asset_id,sampled_at;

-- Q5. Identify dispatch instruction non-compliance.
-- Problem: select the highest issued instruction version and compare target MW
-- with canonical actual MW; ignore cancelled and superseded instructions.
-- Optimization: filter status and rank per asset/interval before joining to
-- canonical actuals, avoiding multiple instruction rows per interval.
WITH dr AS (
    SELECT d.*,
           ROW_NUMBER() OVER (
               PARTITION BY asset_id, interval_start
               ORDER BY instruction_version DESC, issued_at DESC
           ) rn
    FROM dispatch_instruction d
    WHERE status='issued'
),
ar AS (
    SELECT a.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, event_id DESC
           ) rn
    FROM generation_actual_raw a
)
SELECT d.asset_id,d.interval_start,d.target_mw,a.actual_mw,
       ROUND(a.actual_mw-d.target_mw,3) deviation_mw,
       CASE WHEN ABS(a.actual_mw-d.target_mw)>5 THEN 'NON_COMPLIANT'
            ELSE 'WITHIN_TOLERANCE' END compliance_status
FROM dr d
LEFT JOIN ar a
  ON a.asset_id=d.asset_id AND a.interval_start=d.interval_start
 AND a.rn=1 AND NOT a.is_tombstone
WHERE d.rn=1
ORDER BY d.asset_id,d.interval_start;

-- Q6. Estimate imbalance settlement exposure.
-- Problem: calculate signed and absolute MWh imbalance, then multiply by the
-- settlement price. Exclude reversed settlements and separate provisional rows.
-- Optimization: derive all measures in one pass over the settlement grain;
-- avoid joining generation events because settlement already carries region totals.
SELECT region, interval_start, settlement_status,
       metered_mwh-contracted_mwh AS signed_imbalance_mwh,
       ABS(metered_mwh-contracted_mwh) AS absolute_imbalance_mwh,
       ROUND((metered_mwh-contracted_mwh)*settlement_price,2) AS signed_exposure,
       ROUND(ABS(metered_mwh-contracted_mwh)*settlement_price,2) AS gross_exposure
FROM imbalance_settlement
WHERE settlement_status<>'reversed'
ORDER BY gross_exposure DESC;

-- Q7. Rank charge opportunities by market price and available battery headroom.
-- Problem: find battery intervals where SoC is below 90%, and rank by cheapest
-- regional price. Use asset efficiency to estimate grid energy required.
-- Optimization: canonicalize readings and prices independently, then join on
-- region/time. No correlated scalar subquery is needed for price versioning.
WITH br AS (
    SELECT b.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC, ingested_at DESC, reading_id DESC
           ) rn
    FROM battery_reading_raw b
),
battery_latest AS (
    SELECT * FROM br WHERE rn=1 AND NOT is_tombstone
),
pr AS (
    SELECT p.*,
           ROW_NUMBER() OVER (
               PARTITION BY region,interval_start
               ORDER BY price_version DESC,published_at DESC
           ) rn
    FROM market_price p
)
SELECT b.asset_id,b.sampled_at,b.state_of_charge_pct,
       p.price_per_mwh,
       a.rated_mw,
       ROUND((100-b.state_of_charge_pct)/100.0*a.rated_mw,3) storage_headroom_mwh,
       ROUND(p.price_per_mwh/a.efficiency,3) efficiency_adjusted_cost
FROM battery_latest b
JOIN assets a USING(asset_id)
JOIN pr p ON p.region=a.region AND p.interval_start=b.sampled_at AND p.rn=1
WHERE b.state_of_charge_pct<90
ORDER BY p.price_per_mwh/a.efficiency,b.sampled_at;

-- Q8. Detect renewable curtailment candidates.
-- Problem: compare latest dispatch target to latest forecast and flag intervals
-- where forecast exceeds target by more than 10 MW.
-- Optimization: select one dispatch and one forecast row per asset/interval
-- before comparison; use an explicit threshold predicate.
WITH d AS (
    SELECT x.*,
           ROW_NUMBER() OVER (
               PARTITION BY asset_id,interval_start
               ORDER BY instruction_version DESC,issued_at DESC
           ) rn
    FROM dispatch_instruction x
    WHERE status='issued'
),
f AS (
    SELECT x.*,
           ROW_NUMBER() OVER (
               PARTITION BY asset_id,interval_start
               ORDER BY forecast_version DESC,issued_at DESC
           ) rn
    FROM generation_forecast x
)
SELECT d.asset_id,d.interval_start,d.target_mw,f.forecast_mw,
       f.forecast_mw-d.target_mw potential_curtailment_mw
FROM d JOIN f USING(asset_id,interval_start)
WHERE d.rn=1 AND f.rn=1
  AND f.forecast_mw-d.target_mw>10
ORDER BY potential_curtailment_mw DESC;

-- Q9. Produce a regional renewable availability and price dashboard.
-- Problem: combine renewable forecast, canonical actual generation and latest
-- market price into one row per region/interval.
-- Optimization: pre-aggregate each source to region/interval before joining;
-- use FILTER for wind/solar splits without separate scans of the same aggregate.
WITH fr AS (
    SELECT f.*,
           ROW_NUMBER() OVER (
               PARTITION BY asset_id,interval_start
               ORDER BY forecast_version DESC,issued_at DESC
           ) rn
    FROM generation_forecast f
),
ar AS (
    SELECT g.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
           ) rn
    FROM generation_actual_raw g
),
gen AS (
    SELECT a.region,g.interval_start,
           SUM(g.actual_mw) FILTER (WHERE a.asset_type='wind') wind_mw,
           SUM(g.actual_mw) FILTER (WHERE a.asset_type='solar') solar_mw,
           SUM(g.actual_mw) total_renewable_mw
    FROM ar g JOIN assets a USING(asset_id)
    WHERE g.rn=1 AND NOT g.is_tombstone
    GROUP BY a.region,g.interval_start
),
price_ranked AS (
    SELECT p.*,
           ROW_NUMBER() OVER (
               PARTITION BY region,interval_start
               ORDER BY price_version DESC,published_at DESC
           ) rn
    FROM market_price p
)
SELECT g.region,g.interval_start,g.wind_mw,g.solar_mw,
       g.total_renewable_mw,p.price_per_mwh
FROM gen g
LEFT JOIN price_ranked p
  ON p.region=g.region AND p.interval_start=g.interval_start AND p.rn=1
ORDER BY g.region,g.interval_start;

-- Q10. Find source-data and operational control exceptions.
-- Problem: report missing generation actuals for forecasted intervals, actual
-- generation above asset rating, invalid instruction targets, and provisional
-- settlements older than one hour relative to a supplied fixed audit cutoff.
-- Optimization: use anti-join NOT EXISTS for missing facts and UNION ALL for
-- independent exception streams; avoid a large outer join that multiplies rows.
WITH canonical AS (
    SELECT a.*,
           ROW_NUMBER() OVER (
               PARTITION BY source_event_id
               ORDER BY revision_no DESC,ingested_at DESC,event_id DESC
           ) rn
    FROM generation_actual_raw a
),
actuals AS (
    SELECT * FROM canonical WHERE rn=1 AND NOT is_tombstone
),
forecast_latest AS (
    SELECT DISTINCT ON (asset_id,interval_start) *
    FROM generation_forecast
    ORDER BY asset_id,interval_start,forecast_version DESC,issued_at DESC
)
SELECT 'MISSING_ACTUAL' exception_type,f.asset_id,f.interval_start,
       'Forecast interval has no canonical actual' details
FROM forecast_latest f
WHERE NOT EXISTS (
    SELECT 1 FROM actuals a
    WHERE a.asset_id=f.asset_id AND a.interval_start=f.interval_start
)
UNION ALL
SELECT 'ABOVE_RATED_CAPACITY',a.asset_id,a.interval_start,
       'Actual MW exceeds rated MW'
FROM actuals a JOIN assets x USING(asset_id)
WHERE a.actual_mw>x.rated_mw
UNION ALL
SELECT 'INVALID_DISPATCH_TARGET',d.asset_id,d.interval_start,
       'Target outside [0, rated MW]'
FROM dispatch_instruction d JOIN assets x USING(asset_id)
WHERE d.status='issued'
  AND (d.target_mw<0 OR d.target_mw>x.rated_mw)
UNION ALL
SELECT 'STALE_PROVISIONAL_SETTLEMENT',s.region,s.interval_start,
       'Provisional settlement older than audit cutoff'
FROM imbalance_settlement s
WHERE s.settlement_status='provisional'
  AND s.interval_start < TIMESTAMPTZ '2026-12-25 08:00+00' - INTERVAL '1 hour'
ORDER BY 1,2,3;

-- =============================================================================
-- Performance lab: candidate indexes (benchmark with representative volumes)
-- =============================================================================

CREATE INDEX ix_energy_actual_source_revision
    ON generation_actual_raw
       (source_event_id,revision_no DESC,ingested_at DESC,event_id DESC);

CREATE INDEX ix_energy_actual_asset_interval
    ON generation_actual_raw (asset_id,interval_start)
    INCLUDE (actual_mw,source_event_id,revision_no,is_tombstone);

CREATE INDEX ix_energy_forecast_asset_interval_version
    ON generation_forecast
       (asset_id,interval_start,forecast_version DESC,issued_at DESC)
    INCLUDE (forecast_mw);

CREATE INDEX ix_energy_battery_asset_time
    ON battery_reading_raw
       (asset_id,sampled_at DESC,source_event_id,revision_no DESC)
    INCLUDE (state_of_charge_pct,charge_mw,discharge_mw,is_tombstone);

CREATE INDEX ix_energy_price_region_interval_version
    ON market_price (region,interval_start,price_version DESC)
    INCLUDE (price_per_mwh);

CREATE INDEX ix_energy_dispatch_issued
    ON dispatch_instruction (asset_id,interval_start,instruction_version DESC)
    INCLUDE (target_mw,issued_at)
    WHERE status='issued';

-- Performance notes:
-- * Run EXPLAIN (ANALYZE, BUFFERS) before and after candidate indexes.
-- * For large telemetry, consider RANGE partitioning by interval_start and
--   BRIN on time-ordered ingestion; retain B-tree indexes for selective lookups.
-- * Persist canonical events or hourly aggregates when many dashboards repeat
--   the same revision-ranking work; make the materialization watermark explicit.
-- * Keep all joins at a declared grain (asset/interval or region/interval).
--   Pre-aggregate independent facts before combining them to prevent fanout.
-- * Validate units, interval duration, meter boundaries, timezone and efficiency
--   assumptions before turning power observations into energy or settlement.
-- * Production dispatch must also enforce ramp rates, reserve margins, network
--   constraints, state-of-charge bounds, degradation cost and market rules.
-- * Forecast version is not the same as forecast issue time; define the
--   operational cut-off when evaluating historical forecast accuracy.
--
-- Expected spot checks:
-- Q1: N1-08 appears once with revision 2; N1-10 is excluded by its tombstone.
-- Q2: WIND-N1 at 08:00 compares latest forecast 92 MW with actual 94 MW.
-- Q4: battery interval energy is only calculated for adjacent one-hour samples.
-- Q5: WIND-N1 uses the issued instruction version 2 (95 MW).
-- Q6: NORTH 08:00 has a +3 MWh signed imbalance; SOUTH has -4 MWh.
-- Q8: a forecast-to-target gap above 10 MW is surfaced as curtailment potential.
