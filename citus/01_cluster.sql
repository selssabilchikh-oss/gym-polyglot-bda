-- =====================================================================
--  BONUS Citus — step 1: build the cluster
--  File: citus/01_cluster.sql   (run on citus-coordinator, database gym)
--  Tells the coordinator who it is and who its 2 workers are.
--  Safe to run again (a node that is already there is not added twice).
-- =====================================================================

-- The coordinator's own name inside the Docker network
SELECT citus_set_coordinator_host('coordinator', 5432);

-- Add the 2 workers (their names come from docker-compose.yml)
SELECT citus_add_node('worker1', 5432);
SELECT citus_add_node('worker2', 5432);

-- Check: we must see worker1 and worker2
SELECT * FROM citus_get_active_worker_nodes() ORDER BY node_name;
