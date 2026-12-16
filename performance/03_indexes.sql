-- =====================================================================
--  Part C — step 3: add the RIGHT indexes
--  File: performance/03_indexes.sql   (run after 02_before.sql)
-- =====================================================================

\timing on

-- Safe to run again: drop them first if they already exist
DROP INDEX IF EXISTS idx_checkin_member_at, idx_checkin_at, idx_checkin_meta;

-- Q1  WHERE member_id = ? AND checkin_at >= ?  ORDER BY checkin_at
--     B-tree on TWO columns. Order matters: first the "=" column
--     (member_id), then the range/sort column (checkin_at). PostgreSQL
--     jumps to member 42, then reads his visits already sorted by date:
--     no full scan and no Sort step.
--     (A foreign key does NOT create an index by itself in PostgreSQL.)
CREATE INDEX idx_checkin_member_at ON checkin (member_id, checkin_at);

-- Q2  WHERE checkin_at BETWEEN one week
--     B-tree on checkin_at: a range of dates is a slice of the index.
--     The index above cannot help here, because its first column is
--     member_id (a phone book sorted by last name cannot find first names).
CREATE INDEX idx_checkin_at ON checkin (checkin_at);

-- Q3  WHERE meta @> '{"zones":["sauna"]}'
--     B-tree cannot look INSIDE a JSONB document. A GIN index stores,
--     for every key/value inside meta, the list of rows that contain it
--     (an "inverted index", like the index at the end of a book).
--     jsonb_path_ops: smaller and faster, supports only @> (all we use).
CREATE INDEX idx_checkin_meta ON checkin USING GIN (meta jsonb_path_ops);

-- New statistics for the planner
ANALYZE checkin;

-- Size of each index (to compare with the table itself)
SELECT indexrelname AS index_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
FROM   pg_stat_user_indexes
WHERE  relname = 'checkin'
ORDER  BY pg_relation_size(indexrelid) DESC;
