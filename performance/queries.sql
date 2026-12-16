-- =====================================================================
--  Part C — the 3 representative queries, measured with
--  EXPLAIN (ANALYZE, BUFFERS).  This file is not run alone:
--  02_before.sql and 04_after.sql both include it (\ir), so the
--  "before" and "after" run EXACTLY the same SQL.
--  Read in each plan:  Seq Scan / Index Scan / Bitmap Heap Scan,
--  "Buffers: shared hit=.. read=.." (pages touched), "Execution Time".
-- =====================================================================

-- Measure on ONE CPU core (no parallel workers). Parallel workers hide
-- the cost of a full scan on a fast PC and change from run to run;
-- one core gives a fair, repeatable before/after comparison.
SET max_parallel_workers_per_gather = 0;

\echo
\echo '===== Q1: history of ONE member since 1 Nov 2026 (member app screen) ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT checkin_at, meta->>'gate' AS gate
FROM   checkin
WHERE  member_id = 42
  AND  checkin_at >= TIMESTAMP '2026-11-01'
ORDER  BY checkin_at DESC;

\echo
\echo '===== Q2: busiest hours during one week (manager dashboard) ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT extract(hour FROM checkin_at) AS hour, count(*) AS visits
FROM   checkin
WHERE  checkin_at >= TIMESTAMP '2026-12-01'
  AND  checkin_at <  TIMESTAMP '2026-12-08'
GROUP  BY 1
ORDER  BY 1;

\echo
\echo '===== Q3: sauna visits per month in 2026 (JSONB containment @>) ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('month', checkin_at) AS month, count(*) AS sauna_visits
FROM   checkin
WHERE  meta @> '{"zones": ["sauna"]}'
  AND  checkin_at >= TIMESTAMP '2026-01-01'
GROUP  BY 1
ORDER  BY 1;
