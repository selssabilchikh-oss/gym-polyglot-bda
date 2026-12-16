# Gym & Class Booking — Polyglot Persistence Capstone

Advanced Databases (UEF11) · Université Constantine 2 · 2026/2027
Team: Selssabil & Nada

A gym where members subscribe, book seats in scheduled classes and check in.

* **PostgreSQL** (object-relational core): people, subscriptions, payments, classes, sessions, bookings, check-ins.
* **MongoDB** (document store): workout programs and members' progress logs, two deeply nested, variable-shape structures.

The same ids link both engines: `trainer_id` and `member_id` in MongoDB are `person_id` in PostgreSQL.

---

## Repository layout

```
postgres/
  schema.sql     types, inheritance, 10 tables, PK / FK / CHECK / UNIQUE
  seed.sql       hand-written reference data (3 trainers, 6 members, 5 sessions, ...)
  logic.sql      2 functions, 1 trigger, 1 procedure
  booking.sql    concurrency-safe booking book_seat() (SELECT ... FOR UPDATE) + two-window demo
  views.sql      1 view + 1 materialized view
  security.sql   3 roles, GRANT / REVOKE, row-level security   (run LAST of Part A)
performance/                   Part C: performance & tuning study
  01_volume.sql    generate_series: 1,000 members, 1,000,000 check-ins (+ JSONB column meta)
  queries.sql      the 3 measured queries (included by 02 and 04)
  02_before.sql    EXPLAIN (ANALYZE, BUFFERS) with no index
  03_indexes.sql   2 B-tree indexes + 1 GIN index (jsonb_path_ops)
  04_after.sql     same 3 queries, after the indexes
  05_tradeoff.sql  index size + insert cost with / without indexes (rolled back)
  RESULTS.md       before / after table and the trade-off discussion
citus/                         Part C BONUS: distributed checkin with Citus (separate cluster)
  docker-compose.yml   1 coordinator + 2 workers (citusdata/citus:15.0-pg18, port 5433)
  01_cluster.sql       register the 2 workers
  02_tables.sql        member (reference table), checkin_single (1 node), checkin (create_distributed_table)
  queries.sql          Q1-Q3 of Part C + Q4 (full scan + join), included by 03
  03_compare.sql       same queries, EXPLAIN (ANALYZE, BUFFERS), single-node vs distributed
  RESULTS.md           results and trade-off
mongo/
  workout_programs_seed.js     2,002 program documents (program > weeks > days > exercises)
  workout_programs_queries.js  6 queries, incl. 2 aggregations and an idempotent arrayFilters update
  progress_logs_seed.js        ~12,000 training-session documents for 1,000 members
  progress_logs_queries.js     3 aggregation queries
  JUSTIFICATION.md             why MongoDB for this slice (access pattern, fit, what PostgreSQL would lose)
```

---

## How to run (course Docker lab)

Tested on the course lab (`advdb-lab` compose file): **PostgreSQL 18** (`advdb-postgres`, user `student`)
and **MongoDB 8** (`advdb-mongo`, user `student`). Every script drops and recreates its own objects,
so everything can be run again at any time.

### 1. Start the lab (in the lab folder, the one with `docker-compose.yml`)

```bash
docker compose --profile sql --profile doc up -d
docker compose ps          # advdb-postgres and advdb-mongo must be "Up"
```

### 2. Copy our scripts into the containers (in THIS repository's folder)

```bash
docker cp postgres/. advdb-postgres:/tmp/gym-postgres
docker cp mongo/.    advdb-mongo:/tmp/gym-mongo
```

### 3. PostgreSQL: create the `gym` database and run the files **in this order**

```bash
docker exec advdb-postgres psql -U student -d advdb -c "DROP DATABASE IF EXISTS gym" -c "CREATE DATABASE gym"
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-postgres/schema.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-postgres/seed.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-postgres/logic.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-postgres/booking.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-postgres/views.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-postgres/security.sql
```

`security.sql` must be last: it grants and revokes rights on the tables, views and functions created by the other files.

### 4. MongoDB: load and query (database `gym`)

```bash
docker exec advdb-mongo mongosh "mongodb://student:student@localhost:27017/gym?authSource=admin" /tmp/gym-mongo/workout_programs_seed.js
docker exec advdb-mongo mongosh "mongodb://student:student@localhost:27017/gym?authSource=admin" /tmp/gym-mongo/progress_logs_seed.js
docker exec advdb-mongo mongosh "mongodb://student:student@localhost:27017/gym?authSource=admin" /tmp/gym-mongo/workout_programs_queries.js
docker exec advdb-mongo mongosh "mongodb://student:student@localhost:27017/gym?authSource=admin" /tmp/gym-mongo/progress_logs_queries.js
```

### 5. Part C: performance study (after step 3)

```bash
docker cp performance/. advdb-postgres:/tmp/gym-perf
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-perf/01_volume.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-perf/02_before.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-perf/03_indexes.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-perf/04_after.sql
docker exec advdb-postgres psql -U student -d gym -v ON_ERROR_STOP=1 -f /tmp/gym-perf/05_tradeoff.sql
```

`01_volume.sql` takes about 10 to 30 seconds. Run `02_before.sql` twice and keep the second output (warm cache).
Results and discussion: `performance/RESULTS.md`.

### 5b. Part C bonus: Citus (single-node vs distributed)

The course lab has no Citus, so `citus/docker-compose.yml` starts its own small cluster
(1 coordinator + 2 workers, PostgreSQL 18 + Citus 15). It does not touch the lab: other container names,
port **5433** (the lab uses 5432). It needs about 1 GB of free RAM; the first `up` downloads the image (~170 MB).
Commands for Windows PowerShell (they also work in any terminal):

```bash
cd citus                       # the citus/ folder of THIS repository
docker compose up -d           # start coordinator + worker1 + worker2
docker compose ps              # the 3 must be "Up ... (healthy)"

docker exec citus-coordinator psql -U student -d gym -v ON_ERROR_STOP=1 -f /work/01_cluster.sql
docker exec citus-coordinator psql -U student -d gym -v ON_ERROR_STOP=1 -f /work/02_tables.sql
docker exec citus-coordinator psql -U student -d gym -f /work/03_compare.sql
docker exec citus-coordinator psql -U student -d gym -f /work/03_compare.sql > citus_results.txt
```

The `citus/` folder is mounted at `/work` in the coordinator, so no `docker cp` is needed.
If `/work` is empty (Docker Desktop file sharing off), copy the files instead and use `/tmp/citus/...`:
`docker cp . citus-coordinator:/tmp/citus`.
`02_tables.sql` takes about 30 to 60 seconds. Run `03_compare.sql` twice and keep the second output
(`citus_results.txt`). Results and discussion: `citus/RESULTS.md`.
Stop: `docker compose stop` (keep data) or `docker compose down -v` (wipe). Shell: `docker exec -it citus-coordinator psql -U student -d gym`.

### 6. Interactive shells

```bash
docker exec -it advdb-postgres psql -U student -d gym
docker exec -it advdb-mongo mongosh "mongodb://student:student@localhost:27017/gym?authSource=admin"
```

### Rebuild from scratch

```bash
docker compose down -v     # in the lab folder: stops AND wipes all data
docker compose --profile sql --profile doc up -d
```
then repeat steps 2 to 5.

---

## What each requirement maps to

| Requirement | Where |
|---|---|
| ≥ 6 tables in 3NF with PK, FK, CHECK, UNIQUE | `schema.sql`: 10 tables, e.g. `UNIQUE (member_id, session_id)`, `CHECK (end_date > start_date)` |
| Composite type | `address_t (street, city, wilaya)`, column `person.address` |
| Array column | `trainer.specialties TEXT[]` |
| Inheritance | `person` → `member`, `trainer` (PK / UNIQUE re-declared in each child, since they are not inherited) |
| ≥ 2 functions | `is_subscription_active()`, `remaining_seats()`, `book_seat()` |
| Trigger | `booking_check_subscription`: BEFORE INSERT/UPDATE on `booking`, refuses an expired subscription |
| Procedure | `renew_subscription()`: subscription + payment in one transaction |
| Concurrency-safe operation | `book_seat()`: `SELECT ... FOR UPDATE` on the session row prevents overbooking the last seat (write skew) |
| View / materialized view | `v_upcoming_sessions` / `mv_monthly_revenue` |
| Roles, GRANT / REVOKE, RLS | `gym_admin`, `gym_trainer`, `gym_member`; RLS on `booking` |
| NoSQL store, native model | MongoDB: `workout_programs` (nested tree), `progress_logs` (one document per session) |
| ≥ 5 queries incl. aggregation | 9 queries, 5 of them aggregation pipelines |
| C: volume with generate_series | `performance/01_volume.sql`: 1,000,000 rows in `checkin`, 1,000 members |
| C: 3 queries, EXPLAIN (ANALYZE, BUFFERS) before / after | `queries.sql`, `02_before.sql`, `04_after.sql`, table in `RESULTS.md` |
| C: B-tree + GIN indexes | `idx_checkin_member_at`, `idx_checkin_at` (B-tree), `idx_checkin_meta` (GIN on JSONB) |
| C: one trade-off | `05_tradeoff.sql`: +60 % disk, inserts ≈ 1.8× slower |

---

## Live demo script

Inside `psql` (`docker exec -it advdb-postgres psql -U student -d gym`):

```sql
-- 1. Timetable with free seats (view)
SELECT * FROM v_upcoming_sessions ORDER BY starts_at;

-- 2. Object-relational features
SELECT first_name, (address).city FROM member;                       -- composite type
SELECT first_name FROM trainer WHERE 'yoga' = ANY (specialties);     -- array
SELECT first_name, tableoid::regclass FROM person;                   -- inheritance

-- 3. Trigger: Walid (member 8) has an expired subscription
SELECT book_seat(8, 1);                       -- ERROR: no active subscription
CALL renew_subscription(8, 'monthly', 'cash');
SELECT book_seat(8, 1);                       -- OK now

-- 4. Row-level security
SET ROLE member_4;                            -- Selma
SELECT * FROM booking;                        -- only her own bookings
SELECT * FROM payment;                        -- ERROR: permission denied
RESET ROLE;

-- 5. Materialized view needs a refresh
SELECT * FROM mv_monthly_revenue ORDER BY month;
REFRESH MATERIALIZED VIEW mv_monthly_revenue;
SELECT * FROM mv_monthly_revenue ORDER BY month;
```

Concurrency (two terminals, both in `psql`): follow the step tables at the end of `postgres/booking.sql`.
Session 5 (Yoga, 10 Dec) has capacity 2 with one seat left: without the lock both members get a seat;
with `book_seat()` the second one waits, then gets `Session 5 is full`.

Test logins created by `security.sql`: `admin_user`, `trainer_1` (Amine), `member_4` (Selma), `member_5` (Rania).
