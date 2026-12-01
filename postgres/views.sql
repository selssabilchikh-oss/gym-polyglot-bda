-- =====================================================================
--  Gym & class booking — views
--  File: postgres/views.sql   (run AFTER schema.sql and seed.sql)
--  Run:  psql -U postgres -d gym -f postgres/views.sql
-- =====================================================================

DROP MATERIALIZED VIEW IF EXISTS mv_monthly_revenue;
DROP VIEW IF EXISTS v_upcoming_sessions;


-- ---------------------------------------------------------------------
-- 1) VIEW  v_upcoming_sessions
--    A saved SELECT. It stores NO data: each time we read it,
--    PostgreSQL re-runs the query, so it is always up to date.
--    Use: the "timetable" screen of the app -> what is coming,
--    who teaches, where, and how many seats are left.
-- ---------------------------------------------------------------------
CREATE VIEW v_upcoming_sessions AS
SELECT cs.session_id,
       c.name                              AS class_name,
       c.level,
       t.first_name || ' ' || t.last_name  AS trainer,
       r.name                              AS room,
       cs.starts_at,
       cs.capacity,
       count(b.booking_id)                 AS booked,
       cs.capacity - count(b.booking_id)   AS seats_left
FROM class_session cs
JOIN gym_class c ON c.class_id   = cs.class_id
JOIN trainer   t ON t.person_id  = cs.trainer_id
JOIN room      r ON r.room_id    = cs.room_id
LEFT JOIN booking b ON b.session_id = cs.session_id
                   AND b.status = 'confirmed'      -- cancelled seats are free again
WHERE cs.starts_at > now()
GROUP BY cs.session_id, c.name, c.level, t.first_name, t.last_name,
         r.name, cs.starts_at, cs.capacity;

-- Try it:
--   SELECT * FROM v_upcoming_sessions ORDER BY starts_at;
--   SELECT * FROM v_upcoming_sessions WHERE seats_left > 0;


-- ---------------------------------------------------------------------
-- 2) MATERIALIZED VIEW  mv_monthly_revenue
--    Like a view, BUT the result is STORED on disk (a snapshot).
--    Reading it is fast (no recalculation), but it does NOT update
--    by itself: after new payments we must run
--        REFRESH MATERIALIZED VIEW mv_monthly_revenue;
--    Use: the manager's monthly report, read often, changes rarely.
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_monthly_revenue AS
SELECT date_trunc('month', p.paid_at)::date  AS month,
       s.plan_type,
       count(*)                              AS nb_payments,
       sum(p.amount)                         AS revenue
FROM payment p
JOIN subscription s ON s.subscription_id = p.subscription_id
GROUP BY 1, 2;

-- Try it:
--   SELECT * FROM mv_monthly_revenue ORDER BY month, plan_type;
--
-- Demo of the difference (for the oral):
--   INSERT INTO payment (subscription_id, amount, method) VALUES (1, 1000, 'cash');
--   SELECT * FROM mv_monthly_revenue;          -- old numbers (snapshot)
--   REFRESH MATERIALIZED VIEW mv_monthly_revenue;
--   SELECT * FROM mv_monthly_revenue;          -- new numbers
