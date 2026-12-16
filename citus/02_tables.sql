-- =====================================================================
--  BONUS Citus — step 2: the SAME check-in data, stored two ways
--  File: citus/02_tables.sql   (run after 01_cluster.sql)
--
--   checkin_single  = a normal PostgreSQL table: all 1M rows on ONE node
--                     (the coordinator). This is our "single-node" baseline,
--                     exactly like checkin in Part C.
--   checkin         = the same rows, DISTRIBUTED by member_id with
--                     create_distributed_table: cut into 8 shards,
--                     4 on worker1 and 4 on worker2.
--   member          = small lookup table -> REFERENCE table
--                     (a full copy on every worker, so joins stay local).
--   member_single   = a plain copy of member, used only by the
--                     single-node queries (so Citus is not involved).
--
--  Columns are those of postgres/schema.sql (+ meta JSONB from
--  performance/01_volume.sql), same generator: 1,000 members, 1,000,000
--  check-ins. Safe to run again (drops and rebuilds). ~30-60 seconds.
-- =====================================================================

\timing on

DROP TABLE IF EXISTS checkin, checkin_single, member_single, member CASCADE;

-- ---------------------------------------------------------------------
-- 1) member: 1,000 members (ids 4..1003, same ids as Part C and MongoDB)
--    Only the columns we need here (the full member is in Part A).
-- ---------------------------------------------------------------------
CREATE TABLE member (
    person_id  INT PRIMARY KEY,
    first_name TEXT NOT NULL,
    last_name  TEXT NOT NULL,
    join_date  DATE NOT NULL
);

INSERT INTO member
SELECT g,
       (ARRAY['Amina','Yasmine','Imene','Sofiane','Mehdi','Nour','Ilyes','Ines','Anis','Hiba'])[1 + g % 10],
       (ARRAY['Boudiaf','Zerrouki','Mansouri','Hamdi','Belkacem','Rahmani','Djebbar','Slimani'])[1 + g % 8],
       DATE '2025-01-01' + (random() * 600)::int
FROM generate_series(4, 1003) AS g;

-- Plain copy for the single-node side (taken BEFORE member is replicated)
CREATE TABLE member_single AS SELECT * FROM member;
ALTER TABLE member_single ADD PRIMARY KEY (person_id);

-- Small table read by everyone -> copy it to every worker
SELECT create_reference_table('member');
-- (the coordinator kept an old local copy; remove it, it is not used)
SELECT truncate_local_data_after_distributing_table('member');

-- ---------------------------------------------------------------------
-- 2) checkin_single: the single-node table (like Part C)
--    A plain PostgreSQL table, no foreign key, so Citus does not touch
--    it at all: it is the honest "one server" baseline.
-- ---------------------------------------------------------------------
CREATE TABLE checkin_single (
    checkin_id  BIGSERIAL PRIMARY KEY,
    member_id   INT       NOT NULL,
    checkin_at  TIMESTAMP NOT NULL DEFAULT now(),
    meta        JSONB
);

-- Same generator as performance/01_volume.sql
INSERT INTO checkin_single (member_id, checkin_at, meta)
SELECT 4 + (random() * 999)::int,
       TIMESTAMP '2025-01-01 06:00'
         + make_interval(days => (random() * 708)::int,
                         mins => (random() * 16 * 60)::int),
       jsonb_build_object(
         'gate',   (ARRAY['G1','G2','G3','G4'])[1 + (random() * 3)::int],
         'method', CASE WHEN random() < 0.70 THEN 'card'
                        WHEN random() < 0.85 THEN 'qr' ELSE 'app' END,
         'zones',  to_jsonb(array_remove(ARRAY[
                     CASE WHEN random() < 0.60 THEN 'cardio'  END,
                     CASE WHEN random() < 0.50 THEN 'weights' END,
                     CASE WHEN random() < 0.05 THEN 'pool'    END,
                     CASE WHEN random() < 0.02 THEN 'sauna'   END], NULL))
       )
FROM generate_series(1, 1000000);

-- ---------------------------------------------------------------------
-- 3) checkin: the DISTRIBUTED table
--    Rule of Citus: a PRIMARY KEY / UNIQUE must contain the distribution
--    column, so the key becomes (member_id, checkin_id) instead of
--    (checkin_id). Each shard can then check uniqueness on its own.
-- ---------------------------------------------------------------------
CREATE TABLE checkin (
    checkin_id  BIGINT    NOT NULL,
    member_id   INT       NOT NULL,
    checkin_at  TIMESTAMP NOT NULL DEFAULT now(),
    meta        JSONB,
    PRIMARY KEY (member_id, checkin_id)
);

-- 8 shards = 4 per worker (default is 32; 8 is easier to show in class)
SET citus.shard_count = 8;

-- THE BONUS LINE: split checkin by member_id.
-- Citus hashes member_id -> all visits of one member land in ONE shard.
SELECT create_distributed_table('checkin', 'member_id');

-- A distributed table CAN point to a reference table with a foreign key
-- (member is copied on every worker, so each shard checks it locally).
ALTER TABLE checkin
  ADD FOREIGN KEY (member_id) REFERENCES member(person_id);

-- Copy the very same rows (Citus routes each row to its shard)
INSERT INTO checkin (checkin_id, member_id, checkin_at, meta)
SELECT checkin_id, member_id, checkin_at, meta FROM checkin_single;

-- ---------------------------------------------------------------------
-- 4) The same 3 indexes as performance/03_indexes.sql, on BOTH tables
--    (on the distributed table, Citus creates them on every shard)
-- ---------------------------------------------------------------------
CREATE INDEX idx_single_member_at ON checkin_single (member_id, checkin_at);
CREATE INDEX idx_single_at        ON checkin_single (checkin_at);
CREATE INDEX idx_single_meta      ON checkin_single USING GIN (meta jsonb_path_ops);

CREATE INDEX idx_dist_member_at ON checkin (member_id, checkin_at);
CREATE INDEX idx_dist_at        ON checkin (checkin_at);
CREATE INDEX idx_dist_meta      ON checkin USING GIN (meta jsonb_path_ops);

VACUUM ANALYZE member;
VACUUM ANALYZE member_single;
VACUUM ANALYZE checkin_single;
VACUUM ANALYZE checkin;

-- ---------------------------------------------------------------------
-- 5) Checks
-- ---------------------------------------------------------------------
SELECT 'checkin_single' AS table_name, count(*) FROM checkin_single
UNION ALL SELECT 'checkin (distributed)', count(*) FROM checkin;

-- Which tables Citus manages, and how
SELECT table_name, citus_table_type, distribution_column, shard_count,
       table_size
FROM   citus_tables;

-- Where are the 8 shards? (4 on worker1, 4 on worker2)
SELECT nodename, count(*) AS shards,
       pg_size_pretty(sum(shard_size)) AS data_on_this_node
FROM   citus_shards
WHERE  table_name = 'checkin'::regclass
GROUP  BY nodename
ORDER  BY nodename;
