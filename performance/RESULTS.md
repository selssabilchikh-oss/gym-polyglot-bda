# Part C — Performance & tuning study (results)

Measured on PostgreSQL 18.7 (`postgres:18` image, same as the course lab), one CPU core per query
(`max_parallel_workers_per_gather = 0`), warm cache, 2nd run kept.
**Re-run `02_before.sql` / `04_after.sql` on your own PC and replace the numbers with yours before the oral:
the plans will be the same, the milliseconds will differ.**

## Volume (generate_series, `01_volume.sql`)

| Table | Role | Rows |
|---|---|---|
| `room`, `gym_class` | lookup | 3, 4 |
| `member` (ids 4..1003, same ids as MongoDB) | entity | 1,000 |
| `subscription`, `payment` | entity | 1,000 each |
| `checkin` (+ new JSONB column `meta`) | **event table, tuned** | **1,000,006** (≈120 MB) |

`meta` example: `{"gate": "G3", "method": "card", "zones": ["cardio", "sauna"]}`.
`pool` appears in ~5 % of rows, `sauna` in ~2 %.

## The three queries (`queries.sql`)

| # | Business question | Filter |
|---|---|---|
| Q1 | One member's visit history since 1 Nov 2026 (member app) | `member_id = 42 AND checkin_at >= …  ORDER BY checkin_at DESC` |
| Q2 | Busiest hours over one week (manager dashboard) | `checkin_at` range of 7 days, `GROUP BY hour` |
| Q3 | Sauna visits per month in 2026 | `meta @> '{"zones":["sauna"]}'` (JSONB containment) |

## Indexes (`03_indexes.sql`)

| Index | Type | For | Why this one |
|---|---|---|---|
| `idx_checkin_member_at (member_id, checkin_at)` | B-tree, composite | Q1 | equality column first, range/sort column second |
| `idx_checkin_at (checkin_at)` | B-tree | Q2 | date range = contiguous slice of the index; Q1's index can't serve it (leading column is `member_id`) |
| `idx_checkin_meta USING GIN (meta jsonb_path_ops)` | GIN | Q3 | B-tree cannot look inside a JSONB document; GIN is an inverted index on its keys/values; `jsonb_path_ops` is smaller and supports `@>` |

## Before / after

| Query | Plan before | Time before | Pages before | Plan after | Time after | Pages after | Speed-up |
|---|---|---|---|---|---|---|---|
| Q1 | Seq Scan + Sort | 35.1 ms | 15,404 | Bitmap Index Scan on `idx_checkin_member_at` | 0.55 ms | 66 | ≈ 64× |
| Q2 | Seq Scan + Sort | 37.1 ms | 15,404 | **Index Only Scan** on `idx_checkin_at` (Heap Fetches: 0) | 5.7 ms | 29 | ≈ 6.5× |
| Q3 | Seq Scan (JSONB filter on every row) | 194.1 ms | 15,404 | Bitmap Index Scan on `idx_checkin_meta` + Bitmap Heap Scan | 32.9 ms | 11,273 | ≈ 6× |

"Pages" = `Buffers: shared hit + read` (8 KB pages) of the scan node.

Reading the results:
* **Q1** wins most: it needs ~60 rows out of 1M, and the composite index goes straight to them.
* **Q2** becomes an *index-only scan*: the index holds `checkin_at`, which is all the query needs, so the table is not even read.
* **Q3** still reads ~11,000 table pages: the ~20,000 sauna visits are scattered over the whole table (random dates), so almost every page holds one. The GIN index removes the expensive part (parsing 1M JSONB documents) but not the page reads. It also cannot filter on `checkin_at` (that is done after, "Rows Removed by Filter").

## Trade-off (`05_tradeoff.sql`)

| Measure | Without the 3 indexes | With them |
|---|---|---|
| Disk | table 120 MB (+ 21 MB primary key) | + 51 MB (30 MB + 17 MB + 3.6 MB) → indexes ≈ 60 % of the table size |
| Insert 100,000 check-ins | ≈ 0.6 s | ≈ 1.1 s (≈ 1.8× slower) |

Every new check-in now updates the table **and** 3 extra structures. For a gym this is the right choice:
check-ins arrive a few per minute but are read constantly (app, dashboard, reports), so we trade a slower
write and ~50 MB of disk for reads 6–60× faster. On a write-heavy stream (sensors, logs) we would keep
fewer indexes, or create them only after a bulk load (`01_volume.sql` loads the data **before** creating
indexes for exactly this reason). GIN has an extra write cost; PostgreSQL softens it with its *fastupdate*
pending list, which is merged later (by VACUUM).
