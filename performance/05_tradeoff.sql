-- =====================================================================
--  Part C — step 5: the TRADE-OFF (what the indexes cost us)
--  File: performance/05_tradeoff.sql   (run after 03_indexes.sql)
--  An index makes READS faster but every INSERT/UPDATE must now also
--  update 3 more structures, and the indexes take disk space.
--  We measure both. Everything is inside BEGIN ... ROLLBACK,
--  so this file changes NOTHING in the database.
-- =====================================================================

-- (a) STORAGE: table vs its indexes
SELECT pg_size_pretty(pg_relation_size('checkin'))        AS table_only,
       pg_size_pretty(pg_indexes_size('checkin'))         AS all_indexes,
       pg_size_pretty(pg_total_relation_size('checkin'))  AS total,
       round(100.0 * pg_indexes_size('checkin')
                   / pg_relation_size('checkin'))         AS indexes_pct_of_table;

\timing on

-- (b) WRITE COST: insert 100,000 new check-ins WITH our 3 indexes
\echo '--- insert 100,000 rows WITH the 3 Part C indexes ---'
BEGIN;
INSERT INTO checkin (member_id, checkin_at, meta)
SELECT 4 + (random() * 999)::int,
       TIMESTAMP '2026-12-10 06:00' + make_interval(mins => (random() * 960)::int),
       jsonb_build_object('gate', 'G1', 'method', 'card', 'zones', '["cardio"]'::jsonb)
FROM generate_series(1, 100000);
ROLLBACK;

-- (c) Same insert WITHOUT them (dropped inside the transaction,
--     ROLLBACK puts them back, nothing is lost)
\echo '--- insert 100,000 rows WITHOUT the 3 Part C indexes ---'
BEGIN;
DROP INDEX idx_checkin_member_at, idx_checkin_at, idx_checkin_meta;
INSERT INTO checkin (member_id, checkin_at, meta)
SELECT 4 + (random() * 999)::int,
       TIMESTAMP '2026-12-10 06:00' + make_interval(mins => (random() * 960)::int),
       jsonb_build_object('gate', 'G1', 'method', 'card', 'zones', '["cardio"]'::jsonb)
FROM generate_series(1, 100000);
ROLLBACK;

\timing off

-- The indexes are still here:
SELECT indexname FROM pg_indexes WHERE tablename = 'checkin' ORDER BY 1;

-- The rolled-back rows left "dead" space in the table; VACUUM marks it
-- reusable (it does not change our data).
VACUUM ANALYZE checkin;
