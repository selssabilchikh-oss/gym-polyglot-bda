-- =====================================================================
--  BONUS Citus — step 3: single-node vs distributed
--  File: citus/03_compare.sql   (run after 02_tables.sql)
--  Runs the SAME 4 queries with EXPLAIN (ANALYZE, BUFFERS) on
--     A) checkin_single : 1 table, 1 node, 1 CPU core (as in Part C)
--     B) checkin        : 8 shards on 2 workers (Citus)
--  Tip: run it twice and keep the 2nd result (the 1st warms the cache).
--
--  What to look for in the plans:
--   A) Seq Scan / Index Scan / Bitmap Heap Scan ... like Part C.
--   B) "Custom Scan (Citus Adaptive)" then
--        "Task Count: 1"  -> router query: Citus sent it to ONE shard
--                            (Q1: member_id = 42 -> only his shard)
--        "Task Count: 8"  -> sent to all 8 shards, they work at the same
--                            time, the coordinator merges the 8 answers
--      Under "Distributed Subplan / Task" you see the plan of one shard,
--      on worker1 or worker2 ("Node: host=worker1 ...").
-- =====================================================================

-- Single node: one core, like performance/queries.sql (fair baseline)
SET max_parallel_workers_per_gather = 0;

\echo '##########  A) SINGLE NODE: checkin_single (one table, one node)  ##########'
\set tbl checkin_single
\set mtbl member_single
\ir queries.sql

\echo
\echo '##########  B) DISTRIBUTED: checkin (8 shards on worker1 + worker2)  ##########'
\set tbl checkin
\set mtbl member

-- Warm-up (not measured): the first distributed query of a session
-- opens the connections coordinator -> workers (~10 ms). We open them
-- now so that Q1 measures the query, not the connection.
\o /dev/null
SELECT count(*) FROM checkin WHERE checkin_at >= TIMESTAMP '2026-12-09';
\o

\ir queries.sql

-- Bonus proof for Q1: which shard and which worker hold member 42?
\echo
\echo '===== Where does member 42 live? ====='
SELECT get_shard_id_for_distribution_column('checkin', 42) AS shard_id,
       nodename
FROM   citus_shards
WHERE  shardid = get_shard_id_for_distribution_column('checkin', 42);
