-- =====================================================================
--  Part C — step 2: measure BEFORE tuning
--  File: performance/02_before.sql   (run after 01_volume.sql)
--  Removes our indexes (if a previous run created them), then runs the
--  3 queries with EXPLAIN (ANALYZE, BUFFERS).
--  Expect: "Seq Scan on checkin" reading the whole table
--  (~18,000 pages) for every query.
--  Tip: run it twice and keep the 2nd result (the 1st one warms the cache).
-- =====================================================================

DROP INDEX IF EXISTS idx_checkin_member_at, idx_checkin_at, idx_checkin_meta;
ANALYZE checkin;

\echo '########## BEFORE: no index on checkin (only its primary key) ##########'
\ir queries.sql
