-- =====================================================================
--  Part C — step 4: measure AFTER tuning
--  File: performance/04_after.sql   (run after 03_indexes.sql)
--  Same 3 queries as 02_before.sql (same file queries.sql).
--  Expect: Q1 Index Scan (Backward) on idx_checkin_member_at,
--          Q2 Bitmap/Index Scan on idx_checkin_at,
--          Q3 Bitmap Index Scan on idx_checkin_meta.
-- =====================================================================

ANALYZE checkin;

\echo '########## AFTER: B-tree x2 + GIN on checkin ##########'
\ir queries.sql
