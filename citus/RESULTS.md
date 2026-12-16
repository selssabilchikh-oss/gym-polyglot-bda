# Part C bonus — Citus: single-node vs distributed `checkin`

The course lab has no Citus service, so `citus/docker-compose.yml` starts a separate mini-cluster
(official image `citusdata/citus:15.0-pg18`: Citus 15 on PostgreSQL 18, same version as `advdb-postgres`):

| Container | Role | Port on the PC |
|---|---|---|
| `citus-coordinator` | receives the SQL, plans it, sends pieces to the workers, merges the answers | 5433 |
| `citus-worker1` | stores 4 shards of `checkin` + a copy of `member` | – |
| `citus-worker2` | stores 4 shards of `checkin` + a copy of `member` | – |

## What we built (`02_tables.sql`)

Same columns and same generator as `performance/01_volume.sql`: 1,000 members, 1,000,000 check-ins, JSONB `meta`.
The same rows are stored twice:

| Table | Citus type | Where | Purpose |
|---|---|---|---|
| `checkin_single` | plain PostgreSQL table | coordinator only | single-node baseline (= Part C) |
| `checkin` | **distributed** by `member_id` (`create_distributed_table`), 8 shards | 4 shards on each worker (104 MB + 113 MB) | the distributed version |
| `member` | **reference** table (`create_reference_table`) | a full copy on every worker | joins with `checkin` stay local on each worker |
| `member_single` | plain table | coordinator | join partner of `checkin_single` |

Both check-in tables have the same 3 indexes as Part C (`(member_id, checkin_at)`, `(checkin_at)`, GIN `jsonb_path_ops` on `meta`).

Design choices:
* **Distribution column = `member_id`.** It is in the WHERE of the most frequent query (one member's history), it has
  1,000 distinct values spread evenly (shards hold 117k–130k rows each), and every row of one member lands in the
  same shard, so per-member queries touch one shard only.
* **Primary key becomes `(member_id, checkin_id)`.** Citus requires every PRIMARY KEY / UNIQUE to contain the
  distribution column, so each shard can check uniqueness alone, without asking the others.
* **`member` as a reference table.** It is small (1,000 rows) and joined by everyone. Copied to each worker, the join
  `checkin ⋈ member` runs inside each shard, with no data moving between nodes. A distributed table can also keep its
  FOREIGN KEY to a reference table.

## Results (`03_compare.sql`)

Single node: one CPU core (`max_parallel_workers_per_gather = 0`, as in Part C). Distributed: 8 shards on 2 workers.
Warm cache, 3rd run. Measured in our test environment (Docker, **3 containers on the same 4-core machine**).

| Query | Single node: plan | Single | Distributed: plan | Distributed | Winner |
|---|---|---|---|---|---|
| Q1 one member's history | Bitmap Index Scan `(member_id, checkin_at)` | 0.9 ms | **router query**: `Task Count: 1`, only the shard of member 42 | 2.4 ms | single |
| Q2 busiest hours, one week | Index Only Scan `(checkin_at)` | 4.5 ms | `Task Count: 8`, Index Only Scan in each shard, coordinator merges | 7.9 ms | single |
| Q3 sauna visits per month (JSONB `@>`) | Bitmap Index Scan GIN + Bitmap Heap Scan | 42.5 ms | `Task Count: 8`, GIN in each shard, in parallel | 34.1 ms | distributed (1.2×) |
| Q4 top 10 members, ALL 1M rows + join `member` | Seq Scan 1M rows + Hash Join + HashAggregate | 482.6 ms | `Task Count: 8`, each shard scans ~120k rows and joins its local copy of `member` | 173.5 ms | **distributed (2.8×)** |

How to read the distributed plans:
* `Custom Scan (Citus Adaptive)` = Citus is in charge.
* `Task Count: 1` = **router** query: `member_id = 42` lets Citus compute the one shard that holds him
  (`get_shard_id_for_distribution_column('checkin', 42)`), the other 7 shards are not touched.
* `Task Count: 8` = **multi-shard** query: the 8 shards work at the same time, each returns a small partial result
  (Q4: 31 kB in total for 1M rows), and the coordinator does the final `sum` / `ORDER BY` / `LIMIT`.
* `Tasks Shown: One of 8` + `Node: host=worker1` = the plan of one shard, on the worker that holds it.

## What we learn (the trade-off)

* **Distribution pays off on big scans.** Q4 reads all 1M rows: split in 8 pieces processed in parallel, it is about
  3× faster. Q3 still reads thousands of scattered pages, so it gains a little.
* **It costs a bit on small, indexed queries.** Q1 and Q2 were already fast (< 5 ms) thanks to the Part C indexes. On
  the cluster they pay a network round-trip coordinator → worker and planning by Citus (a few ms). Q1 stays a router
  query, which is the best case: it scales to many members without getting slower.
* **On one laptop the gain is limited**: the 2 "workers" share the same CPU, RAM and disk. On real separate machines,
  each worker adds its own CPU, RAM and disk, so Q3/Q4 would keep getting faster as workers are added, and the data
  could grow beyond one server.
* **Constraints to accept:** keys must include `member_id`; a query without `member_id` goes to every shard; joins
  should be on the distribution column or with reference tables; one more system to run (3 containers instead of 1).
* **For our gym**, 1M check-ins fit easily on one PostgreSQL with good indexes (Part C), so a single node is the right
  choice today. Citus becomes worth it if the chain grows to many gyms and hundreds of millions of check-ins, or if
  heavy reports like Q4 must stay fast.
