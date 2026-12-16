-- =====================================================================
--  BONUS Citus — the queries we compare. Not run alone: 03_compare.sql
--  includes this file twice, once with :tbl = checkin_single and
--  :mtbl = member_single (one node), once with :tbl = checkin and
--  :mtbl = member (distributed + reference), so the SQL is IDENTICAL.
--  Q1-Q3 are the 3 queries of performance/queries.sql.
--  Q4 is a new one: a big report that must read EVERY row.
-- =====================================================================

\echo
\echo '===== Q1 (' :tbl '): history of ONE member since 1 Nov 2026 ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT checkin_at, meta->>'gate' AS gate
FROM   :tbl
WHERE  member_id = 42
  AND  checkin_at >= TIMESTAMP '2026-11-01'
ORDER  BY checkin_at DESC;

\echo
\echo '===== Q2 (' :tbl '): busiest hours during one week ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT extract(hour FROM checkin_at) AS hour, count(*) AS visits
FROM   :tbl
WHERE  checkin_at >= TIMESTAMP '2026-12-01'
  AND  checkin_at <  TIMESTAMP '2026-12-08'
GROUP  BY 1
ORDER  BY 1;

\echo
\echo '===== Q3 (' :tbl '): sauna visits per month in 2026 (JSONB @>) ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('month', checkin_at) AS month, count(*) AS sauna_visits
FROM   :tbl
WHERE  meta @> '{"zones": ["sauna"]}'
  AND  checkin_at >= TIMESTAMP '2026-01-01'
GROUP  BY 1
ORDER  BY 1;

\echo
\echo '===== Q4 (' :tbl '): top 10 members, visits per gate, ALL rows (join with member) ====='
EXPLAIN (ANALYZE, BUFFERS)
SELECT m.person_id, m.first_name, m.last_name,
       count(*)                                    AS visits,
       count(*) FILTER (WHERE c.meta->>'gate' = 'G1') AS via_g1
FROM   :tbl c
JOIN   :mtbl m ON m.person_id = c.member_id
GROUP  BY m.person_id, m.first_name, m.last_name
ORDER  BY visits DESC
LIMIT  10;
