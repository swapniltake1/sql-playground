-- =============================================================================
-- Daily SQL Practice | 2026-12-29
-- Topic: EV Charging Network Operations, Session Billing & Grid Load
-- PostgreSQL 15+
--
-- Run in a disposable database. All data is synthetic.
-- Grain contracts:
--   charger_events: one raw event delivery (replays/revisions are expected)
--   charging_sessions: one commercial charging session
--   meter_samples: one cumulative energy sample per connector
--   tariffs: one effective-dated tariff version per site/time window
--   invoices: one invoice revision per session
-- =============================================================================

DROP SCHEMA IF EXISTS ev_ops CASCADE;
CREATE SCHEMA ev_ops;
SET search_path = ev_ops, public;

CREATE TABLE sites (
  site_id integer PRIMARY KEY, site_name text NOT NULL, region text NOT NULL,
  grid_limit_kw numeric(10,2) NOT NULL CHECK (grid_limit_kw > 0)
);
CREATE TABLE chargers (
  charger_id integer PRIMARY KEY, site_id integer NOT NULL REFERENCES sites,
  connector_no integer NOT NULL, rated_kw numeric(8,2) NOT NULL,
  commissioned_on date NOT NULL, active boolean NOT NULL DEFAULT true,
  UNIQUE(site_id, connector_no)
);
CREATE TABLE charging_sessions (
  session_id text PRIMARY KEY, charger_id integer NOT NULL REFERENCES chargers,
  vehicle_token text NOT NULL, started_at timestamptz NOT NULL,
  ended_at timestamptz, start_soc numeric(5,2), end_soc numeric(5,2),
  status text NOT NULL CHECK(status IN ('completed','active','failed','cancelled'))
);
CREATE TABLE charger_events (
  event_id text NOT NULL, session_id text NOT NULL REFERENCES charging_sessions,
  event_type text NOT NULL, event_ts timestamptz NOT NULL,
  revision integer NOT NULL, is_deleted boolean NOT NULL DEFAULT false,
  received_at timestamptz NOT NULL, payload jsonb NOT NULL DEFAULT '{}',
  PRIMARY KEY(event_id, revision)
);
CREATE TABLE meter_samples (
  sample_id text NOT NULL, session_id text NOT NULL REFERENCES charging_sessions,
  sampled_at timestamptz NOT NULL, cumulative_kwh numeric(10,3) NOT NULL,
  revision integer NOT NULL, is_deleted boolean NOT NULL DEFAULT false,
  received_at timestamptz NOT NULL, PRIMARY KEY(sample_id, revision)
);
CREATE TABLE tariffs (
  tariff_id integer NOT NULL, site_id integer NOT NULL REFERENCES sites,
  valid_from timestamptz NOT NULL, valid_to timestamptz NOT NULL,
  version integer NOT NULL, energy_rate numeric(10,4) NOT NULL,
  session_fee numeric(10,2) NOT NULL DEFAULT 0,
  PRIMARY KEY(tariff_id, version), CHECK(valid_to > valid_from)
);
CREATE TABLE invoices (
  invoice_id text NOT NULL, session_id text NOT NULL REFERENCES charging_sessions,
  revision integer NOT NULL, issued_at timestamptz NOT NULL,
  energy_kwh numeric(10,3) NOT NULL, amount numeric(12,2) NOT NULL,
  status text NOT NULL, is_void boolean NOT NULL DEFAULT false,
  PRIMARY KEY(invoice_id, revision)
);
CREATE TABLE grid_intervals (
  site_id integer NOT NULL REFERENCES sites, interval_start timestamptz NOT NULL,
  interval_end timestamptz NOT NULL, measured_kw numeric(10,2) NOT NULL,
  renewable_share numeric(5,2) NOT NULL,
  PRIMARY KEY(site_id, interval_start), CHECK(interval_end > interval_start)
);
CREATE TABLE maintenance_tickets (
  ticket_id integer PRIMARY KEY, charger_id integer NOT NULL REFERENCES chargers,
  opened_at timestamptz NOT NULL, resolved_at timestamptz,
  severity text NOT NULL, reason text NOT NULL
);

INSERT INTO sites VALUES
 (1,'Pune Central Hub','west',420),(2,'Mumbai Coastal Hub','west',300),
 (3,'Nashik Highway Hub','west',180);
INSERT INTO chargers VALUES
 (101,1,1,150,'2024-01-10',true),(102,1,2,150,'2024-03-15',true),
 (201,2,1,120,'2023-11-01',true),(202,2,2,60,'2024-07-20',true),
 (301,3,1,90,'2025-02-01',true);
INSERT INTO charging_sessions VALUES
 ('S100','101','veh-a','2026-12-28 08:00+05:30','2026-12-28 08:32+05:30',20,82,'completed'),
 ('S101','101','veh-b','2026-12-28 09:00+05:30','2026-12-28 09:18+05:30',35,68,'completed'),
 ('S102','102','veh-c','2026-12-28 08:10+05:30','2026-12-28 08:55+05:30',12,91,'completed'),
 ('S103','201','veh-d','2026-12-28 10:00+05:30','2026-12-28 10:40+05:30',18,75,'completed'),
 ('S104','202','veh-e','2026-12-28 11:00+05:30',NULL,40,NULL,'active'),
 ('S105','301','veh-f','2026-12-28 07:00+05:30','2026-12-28 07:04+05:30',55,56,'failed');
INSERT INTO charger_events VALUES
 ('E1','S100','plugged','2026-12-28 08:00+05:30',1,false,'2026-12-28 08:00:02+05:30','{}'),
 ('E2','S100','charging','2026-12-28 08:02+05:30',1,false,'2026-12-28 08:02:01+05:30','{}'),
 ('E2','S100','charging','2026-12-28 08:02+05:30',1,false,'2026-12-28 08:03:00+05:30','{"replay":true}'),
 ('E3','S100','unplugged','2026-12-28 08:32+05:30',1,false,'2026-12-28 08:32:02+05:30','{}'),
 ('E4','S101','charging','2026-12-28 09:01+05:30',1,false,'2026-12-28 09:01:02+05:30','{}'),
 ('E4','S101','charging','2026-12-28 09:01+05:30',2,true,'2026-12-28 09:05:00+05:30','{"correction":"invalid event"}'),
 ('E5','S102','charging','2026-12-28 08:12+05:30',1,false,'2026-12-28 08:12:00+05:30','{}');
INSERT INTO meter_samples VALUES
 ('M1','S100','2026-12-28 08:00+05:30',10,1,false,'2026-12-28 08:00:01+05:30'),
 ('M2','S100','2026-12-28 08:15+05:30',35,1,false,'2026-12-28 08:15:01+05:30'),
 ('M3','S100','2026-12-28 08:30+05:30',58,1,false,'2026-12-28 08:30:01+05:30'),
 ('M3','S100','2026-12-28 08:30+05:30',58,2,true,'2026-12-28 08:35:00+05:30'),
 ('M4','S101','2026-12-28 09:00+05:30',5,1,false,'2026-12-28 09:00:01+05:30'),
 ('M5','S101','2026-12-28 09:15+05:30',22,1,false,'2026-12-28 09:15:01+05:30'),
 ('M6','S102','2026-12-28 08:10+05:30',2,1,false,'2026-12-28 08:10:01+05:30'),
 ('M7','S102','2026-12-28 08:40+05:30',42,1,false,'2026-12-28 08:40:01+05:30'),
 ('M8','S103','2026-12-28 10:00+05:30',0,1,false,'2026-12-28 10:00:01+05:30'),
 ('M9','S103','2026-12-28 10:30+05:30',31,1,false,'2026-12-28 10:30:01+05:30');
INSERT INTO tariffs VALUES
 (1,1,'2026-01-01+05:30','2027-01-01+05:30',1,18.50,10),
 (2,2,'2026-01-01+05:30','2027-01-01+05:30',1,20.00,12),
 (3,3,'2026-01-01+05:30','2027-01-01+05:30',1,17.00,8);
INSERT INTO invoices VALUES
 ('I100','S100',1,'2026-12-28 08:40+05:30',48,898,'issued',false),
 ('I100','S100',2,'2026-12-28 08:45+05:30',48,898,'paid',false),
 ('I101','S101',1,'2026-12-28 09:30+05:30',17,324.50,'issued',false),
 ('I102','S102',1,'2026-12-28 09:00+05:30',40,752,'void',true),
 ('I103','S103',1,'2026-12-28 10:50+05:30',31,632,'paid',false);
INSERT INTO grid_intervals VALUES
 (1,'2026-12-28 08:00+05:30','2026-12-28 09:00+05:30',390,32),
 (1,'2026-12-28 09:00+05:30','2026-12-28 10:00+05:30',435,25),
 (2,'2026-12-28 10:00+05:30','2026-12-28 11:00+05:30',245,18),
 (3,'2026-12-28 07:00+05:30','2026-12-28 08:00+05:30',120,44);
INSERT INTO maintenance_tickets VALUES
 (1,101,'2026-12-20 10:00+05:30','2026-12-20 13:00+05:30','medium','connector inspection'),
 (2,202,'2026-12-28 10:30+05:30',NULL,'high','communication failure'),
 (3,301,'2026-12-28 07:02+05:30','2026-12-28 09:00+05:30','critical','power module fault');

-- -----------------------------------------------------------------------------
-- Q1. Canonicalize charger events, keeping the highest revision per event_id.
-- Problem: replayed deliveries and a corrected tombstone must not double-count.
-- -----------------------------------------------------------------------------
WITH ranked AS (
  SELECT e.*, row_number() OVER
    (PARTITION BY event_id ORDER BY revision DESC, received_at DESC) AS rn
  FROM charger_events e
)
SELECT event_id, session_id, event_type, event_ts
FROM ranked WHERE rn=1 AND NOT is_deleted
ORDER BY session_id,event_ts;
-- Optimization: rank once at event grain; filter tombstones only after ranking,
-- otherwise an older live revision could incorrectly resurrect a deleted event.

-- Q2. Derive delivered kWh per session from canonical cumulative meter samples.
WITH ranked AS (
  SELECT m.*, row_number() OVER
    (PARTITION BY sample_id ORDER BY revision DESC,received_at DESC) rn
  FROM meter_samples m
), live AS (
  SELECT * FROM ranked WHERE rn=1 AND NOT is_deleted
), bounds AS (
  SELECT session_id, min(cumulative_kwh) FILTER
      (WHERE sampled_at = first_value(sampled_at) OVER w) AS first_read,
         max(cumulative_kwh) FILTER
      (WHERE sampled_at = last_value(sampled_at) OVER w) AS last_read
  FROM live
  WINDOW w AS (PARTITION BY session_id ORDER BY sampled_at
               ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
  GROUP BY session_id
)
SELECT session_id, max(cumulative_kwh)-min(cumulative_kwh) AS delivered_kwh
FROM live GROUP BY session_id ORDER BY session_id;
-- Optimization: canonicalize before aggregation; for real meters, use LAG()
-- to detect resets/rollovers rather than blindly subtracting MIN from MAX.
-- The query above assumes a monotonic cumulative register per session.

-- Q3. Calculate session duration, average kW and energy per minute.
WITH energy AS (
 SELECT session_id, max(cumulative_kwh)-min(cumulative_kwh) kwh
 FROM (
   SELECT m.*, row_number() OVER
     (PARTITION BY sample_id ORDER BY revision DESC,received_at DESC) rn
   FROM meter_samples m
 ) x WHERE rn=1 AND NOT is_deleted GROUP BY session_id
)
SELECT s.session_id, s.started_at, s.ended_at, e.kwh,
       round((e.kwh / nullif(extract(epoch FROM (s.ended_at-s.started_at))/3600,0))::numeric,2) avg_kw
FROM charging_sessions s JOIN energy e USING(session_id)
WHERE s.status='completed' AND s.ended_at>s.started_at;
-- Optimization: aggregate meter samples to session grain before joining sessions;
-- this avoids multiplying session rows by every telemetry observation.

-- Q4. Find charger utilization by site and hour.
WITH occupied AS (
 SELECT c.site_id, date_trunc('hour',s.started_at) hr,
        sum(extract(epoch FROM (least(coalesce(s.ended_at,now()),
          date_trunc('hour',s.started_at)+interval '1 hour') -
          greatest(s.started_at,date_trunc('hour',s.started_at)))))/3600 hours_used
 FROM charging_sessions s JOIN chargers c USING(charger_id)
 WHERE s.started_at < date_trunc('hour',now()) + interval '1 hour'
   AND coalesce(s.ended_at,now()) > date_trunc('hour',s.started_at)
 GROUP BY c.site_id, date_trunc('hour',s.started_at)
)
SELECT site_id,hr,round(100*hours_used/(count(*) OVER (PARTITION BY site_id)*1.0),2) AS occupied_connector_hours_pct
FROM occupied;
-- Optimization: clip each session to its reporting hour and aggregate before
-- presentation. For multi-hour sessions, expand to an hour calendar first.

-- Q5. Select the applicable tariff for each completed session and estimate bill.
SELECT s.session_id, t.energy_rate, t.session_fee,
       round((coalesce(x.kwh,0)*t.energy_rate+t.session_fee)::numeric,2) estimated_amount
FROM charging_sessions s JOIN chargers c USING(charger_id)
JOIN LATERAL (
 SELECT t.* FROM tariffs t
 WHERE t.site_id=c.site_id AND s.started_at>=t.valid_from
   AND s.started_at<t.valid_to
 ORDER BY t.version DESC LIMIT 1
) t ON true
LEFT JOIN LATERAL (
 SELECT max(cumulative_kwh)-min(cumulative_kwh) kwh
 FROM meter_samples m
 WHERE m.session_id=s.session_id AND NOT m.is_deleted
) x ON true
WHERE s.status='completed';
-- Optimization: LATERAL performs a bounded tariff lookup per session. Add an
-- index on (site_id, valid_from DESC); canonicalize tariff versions in production.

-- Q6. Reconcile latest non-void invoice with meter-derived energy and tariff.
WITH inv AS (
 SELECT DISTINCT ON(invoice_id) *
 FROM invoices ORDER BY invoice_id,revision DESC,issued_at DESC
), metered AS (
 SELECT session_id,max(cumulative_kwh)-min(cumulative_kwh) kwh
 FROM meter_samples WHERE NOT is_deleted GROUP BY session_id
)
SELECT i.invoice_id,i.session_id,i.status,i.energy_kwh,m.kwh,
       i.energy_kwh-m.kwh energy_variance
FROM inv i LEFT JOIN metered m USING(session_id)
WHERE NOT i.is_void AND abs(i.energy_kwh-coalesce(m.kwh,0))>1.0;
-- Optimization: DISTINCT ON reduces invoice revisions to one row per invoice;
-- meter aggregation is performed independently to prevent join fanout.

-- Q7. Detect site grid-limit breaches using interval-level demand.
SELECT g.site_id,g.interval_start,g.measured_kw,s.grid_limit_kw,
       g.measured_kw-s.grid_limit_kw excess_kw,
       g.renewable_share
FROM grid_intervals g JOIN sites s USING(site_id)
WHERE g.measured_kw>s.grid_limit_kw
ORDER BY excess_kw DESC;
-- Optimization: filter directly on the measured interval and join the small
-- site dimension. A date/site index supports large interval fact tables.

-- Q8. Rank chargers by failure and maintenance burden.
WITH ticket AS (
 SELECT charger_id,count(*) ticket_count,
        sum(extract(epoch FROM (coalesce(resolved_at,now())-opened_at))/3600) downtime_hours
 FROM maintenance_tickets GROUP BY charger_id
), sessions AS (
 SELECT charger_id,count(*) FILTER(WHERE status='failed') failures,count(*) total_sessions
 FROM charging_sessions GROUP BY charger_id
)
SELECT c.charger_id,c.site_id,coalesce(t.ticket_count,0) tickets,
       round(coalesce(t.downtime_hours,0)::numeric,2) downtime_hours,
       coalesce(s.failures,0) failures,coalesce(s.total_sessions,0) sessions,
       round(100.0*coalesce(s.failures,0)/nullif(s.total_sessions,0),2) failure_pct
FROM chargers c LEFT JOIN ticket t USING(charger_id)
LEFT JOIN sessions s USING(charger_id)
ORDER BY downtime_hours DESC,failure_pct DESC;
-- Optimization: aggregate each one-to-many fact independently before joining;
-- joining raw tickets and sessions would create a multiplicative row explosion.

-- Q9. Find active sessions with no recent meter sample (stale telemetry).
SELECT s.session_id,s.charger_id,s.started_at,max(m.sampled_at) last_sample_at
FROM charging_sessions s LEFT JOIN meter_samples m
  ON m.session_id=s.session_id AND NOT m.is_deleted
WHERE s.status='active'
GROUP BY s.session_id,s.charger_id,s.started_at
HAVING max(m.sampled_at) < now()-interval '10 minutes'
    OR max(m.sampled_at) IS NULL;
-- Optimization: use a partial index on active sessions and an index on
-- (session_id, sampled_at DESC) for the latest-sample lookup.

-- Q10. Build a site-hour operating scorecard without mixing grains.
WITH sess AS (
 SELECT c.site_id,date_trunc('hour',s.started_at) hr,count(*) sessions,
        count(*) FILTER(WHERE s.status='failed') failures
 FROM charging_sessions s JOIN chargers c USING(charger_id)
 GROUP BY c.site_id,date_trunc('hour',s.started_at)
), grid AS (
 SELECT site_id,date_trunc('hour',interval_start) hr,
        max(measured_kw) peak_kw,avg(renewable_share) renewable_share
 FROM grid_intervals GROUP BY site_id,date_trunc('hour',interval_start)
)
SELECT coalesce(a.site_id,b.site_id) site_id,coalesce(a.hr,b.hr) hr,
       coalesce(a.sessions,0) sessions,coalesce(a.failures,0) failures,
       b.peak_kw,b.renewable_share
FROM sess a FULL JOIN grid b USING(site_id,hr)
ORDER BY site_id,hr;
-- Optimization: aggregate session and grid facts to the same site-hour grain
-- before joining. FULL JOIN retains intervals with no charging sessions.

-- =============================================================================
-- PERFORMANCE LAB
-- =============================================================================
CREATE INDEX ix_sessions_charger_started
  ON charging_sessions(charger_id,started_at DESC) INCLUDE(status,ended_at);
CREATE INDEX ix_events_event_revision
  ON charger_events(event_id,revision DESC,received_at DESC);
CREATE INDEX ix_meter_session_sample
  ON meter_samples(session_id,sampled_at DESC) INCLUDE(cumulative_kwh,revision);
CREATE INDEX ix_tariffs_site_from
  ON tariffs(site_id,valid_from DESC) INCLUDE(valid_to,version,energy_rate,session_fee);
CREATE INDEX ix_grid_site_interval
  ON grid_intervals(site_id,interval_start) INCLUDE(measured_kw,renewable_share);
CREATE INDEX ix_open_maintenance
  ON maintenance_tickets(charger_id,opened_at) WHERE resolved_at IS NULL;
CREATE INDEX ix_active_sessions
  ON charging_sessions(charger_id,started_at) WHERE status='active';

ANALYZE;
-- Compare before/after plans with:
-- EXPLAIN (ANALYZE, BUFFERS, VERBOSE) SELECT ...
-- Performance notes:
-- 1. Keep timestamp predicates sargable; avoid wrapping indexed columns in DATE().
-- 2. Partition high-volume telemetry by sampled_at/event_ts when retention and
--    pruning justify the operational overhead.
-- 3. For append-only event streams, retain raw deliveries and materialize a
--    canonical latest-revision view only after defining tombstone semantics.
-- 4. Meter resets require LAG() and reset policy; MAX-MIN is valid only for
--    monotonic registers within a session.
-- 5. Align interval boundaries and time zones before comparing grid load,
--    session power, and renewable share.
-- 6. Validate estimates with production-like cardinality; tiny sample data may
--    correctly favor sequential scans even when indexes exist.
-- 7. Avoid joining raw sessions, meter samples, invoices and tickets together:
--    pre-aggregate each fact to the intended reporting grain first.
-- =============================================================================
