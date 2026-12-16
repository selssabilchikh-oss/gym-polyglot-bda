-- =====================================================================
--  Part C (performance) — step 1: load a realistic VOLUME
--  File: performance/01_volume.sql   (run AFTER the 6 files of Part A)
--  Generates with generate_series:
--     * 994 extra members  (ids 10..1003, same ids as MongoDB progress_logs)
--     * one subscription + one payment per new member
--     * 1,000,000 check-ins  (the big "event" table we tune)
--  It also adds a JSONB column "meta" to checkin: what the turnstile
--  records at each entry (gate, method, zones visited). Its shape can
--  vary, so JSONB fits; it is the column for our GIN index.
--  Safe to run again: it first deletes what it generated before.
--  Takes about 10-30 seconds.
-- =====================================================================

\timing on

-- 0) Start clean: remove the Part C indexes (so step 2 is a true "before")
DROP INDEX IF EXISTS idx_checkin_member_at, idx_checkin_at, idx_checkin_meta;

-- 1) New column for turnstile data (JSONB)
ALTER TABLE checkin ADD COLUMN IF NOT EXISTS meta JSONB;

-- 2) Delete what an earlier run generated (members 10..1003 and their rows)
DELETE FROM checkin WHERE checkin_id > 100;          -- seed.sql made only 6
DELETE FROM payment WHERE subscription_id IN
       (SELECT subscription_id FROM subscription WHERE member_id >= 10);
DELETE FROM subscription WHERE member_id >= 10;
DELETE FROM booking      WHERE member_id >= 10;
DELETE FROM member       WHERE person_id >= 10;

-- 3) 994 members with ids 10..1003  (entities: ~1,000 rows)
INSERT INTO member (person_id, first_name, last_name, email, phone,
                    birth_date, address, join_date)
SELECT g,
       (ARRAY['Amina','Yasmine','Imene','Sofiane','Mehdi','Nour','Ilyes','Ines','Anis','Hiba'])[1 + g % 10],
       (ARRAY['Boudiaf','Zerrouki','Mansouri','Hamdi','Belkacem','Rahmani','Djebbar','Slimani'])[1 + g % 8],
       'member' || g || '@mail.dz',
       '055' || lpad(g::text, 7, '0'),
       DATE '1975-01-01' + (random() * 10000)::int,
       ROW('Cite ' || g, (ARRAY['Constantine','El Khroub','Ali Mendjeli','Hamma Bouziane'])[1 + g % 4], 'Constantine')::address_t,
       DATE '2025-01-01' + (random() * 600)::int
FROM generate_series(10, 1003) AS g;

-- The 3 tables share one sequence: move it past 1003 so the next
-- normal INSERT does not reuse an id.
SELECT setval('person_person_id_seq', (SELECT max(person_id) FROM person));

-- 4) One subscription + one payment per new member
INSERT INTO subscription (member_id, plan_type, start_date, end_date, price)
SELECT person_id, 'yearly', join_date, join_date + 365, 30000
FROM member WHERE person_id >= 10;

INSERT INTO payment (subscription_id, amount, paid_at, method)
SELECT subscription_id, price, start_date + TIME '10:00',
       (ARRAY['cash','card','transfer'])[1 + (random() * 2)::int]
FROM subscription WHERE member_id >= 10;

-- 5) THE BIG ONE: 1,000,000 check-ins (event table)
--    many events -> few entities: 1,000 members, 2 years of visits.
--    Hours follow a gym day (6h..22h). Zones: cardio and weights are
--    common, pool is rare (~5%), sauna very rare (~2%).
INSERT INTO checkin (member_id, checkin_at, meta)
SELECT 4 + (random() * 999)::int,                               -- member 4..1003
       TIMESTAMP '2025-01-01 06:00'
         + make_interval(days  => (random() * 708)::int,        -- up to 2026-12-09
                         mins  => (random() * 16 * 60)::int),   -- 06:00 .. 22:00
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

-- 6) Refresh statistics so the planner knows the new sizes
VACUUM ANALYZE member;
VACUUM ANALYZE subscription;
VACUUM ANALYZE payment;
VACUUM ANALYZE checkin;

-- 7) Check: how many rows now?
SELECT 'member'       AS table_name, count(*) FROM member
UNION ALL SELECT 'subscription', count(*) FROM subscription
UNION ALL SELECT 'payment',      count(*) FROM payment
UNION ALL SELECT 'checkin',      count(*) FROM checkin;

SELECT pg_size_pretty(pg_total_relation_size('checkin')) AS checkin_size;
