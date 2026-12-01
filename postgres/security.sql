-- =====================================================================
--  Gym & class booking — security model
--  File: postgres/security.sql   (run AFTER schema, seed and views)
--  Run:  psql -U postgres -d gym -f postgres/security.sql
--  Run it LAST (after logic.sql and booking.sql): it secures their functions.
--
--  3 group roles (what a kind of user may do):
--     gym_admin    -> everything
--     gym_trainer  -> read the timetable + bookings of HIS sessions
--     gym_member   -> read the timetable + see / make HER OWN bookings
--  Login users follow a naming rule so RLS can recognise them:
--     member_<person_id>   e.g. member_4  = Selma
--     trainer_<person_id>  e.g. trainer_1 = Amine
-- =====================================================================

-- ---------- clean start (roles live in the whole server) ----------
DO $$
DECLARE r TEXT;
BEGIN
  FOREACH r IN ARRAY ARRAY['member_4','member_5','trainer_1','admin_user',
                           'gym_member','gym_trainer','gym_admin'] LOOP
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('DROP OWNED BY %I', r);   -- remove its privileges
      EXECUTE format('DROP ROLE %I', r);
    END IF;
  END LOOP;
END $$;


-- ---------------------------------------------------------------------
-- 1) ROLES
--    NOLOGIN = a "group" (a set of rights), nobody connects with it.
--    LOGIN   = a real user who connects; it inherits its group's rights.
-- ---------------------------------------------------------------------
CREATE ROLE gym_admin   NOLOGIN;
CREATE ROLE gym_trainer NOLOGIN;
CREATE ROLE gym_member  NOLOGIN;

CREATE ROLE admin_user LOGIN PASSWORD 'admin123'   IN ROLE gym_admin;
CREATE ROLE trainer_1  LOGIN PASSWORD 'trainer123' IN ROLE gym_trainer; -- Amine
CREATE ROLE member_4   LOGIN PASSWORD 'member123'  IN ROLE gym_member;  -- Selma
CREATE ROLE member_5   LOGIN PASSWORD 'member123'  IN ROLE gym_member;  -- Rania


-- ---------------------------------------------------------------------
-- 2) REVOKE: start from "nobody can do anything"
--    PUBLIC = every role. We close everything, then open only what
--    each group needs (principle of least privilege).
-- ---------------------------------------------------------------------
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT  USAGE  ON SCHEMA public TO gym_admin, gym_trainer, gym_member;


-- ---------------------------------------------------------------------
-- 3) GRANT: give each group exactly what it needs
-- ---------------------------------------------------------------------
-- admin: full control
GRANT ALL ON ALL TABLES    IN SCHEMA public TO gym_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO gym_admin;

-- trainer: read-only on the timetable and on bookings
GRANT SELECT ON gym_class, room, class_session, booking,
                v_upcoming_sessions TO gym_trainer;

-- member: read the timetable, read + cancel her bookings
GRANT SELECT ON gym_class, room, class_session,
                v_upcoming_sessions TO gym_member;
GRANT SELECT ON booking TO gym_member;
GRANT UPDATE (status) ON booking TO gym_member;   -- only the status column
-- NO direct INSERT on booking: a member books ONLY through book_seat(),
-- so every booking goes through the FOR UPDATE lock (no overbooking).
-- no DELETE, no access to payment / subscription / person (personal data)


-- functions (from logic.sql / booking.sql):
-- by default EVERYONE (PUBLIC) may execute a function -> close, then open
REVOKE EXECUTE ON FUNCTION book_seat(INT, INT)          FROM PUBLIC;
REVOKE EXECUTE ON PROCEDURE renew_subscription(INT, VARCHAR, VARCHAR, INT) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION book_seat(INT, INT)          TO gym_member, gym_admin;
GRANT  EXECUTE ON PROCEDURE renew_subscription(INT, VARCHAR, VARCHAR, INT) TO gym_admin;
-- (a member must not create subscriptions + payments herself)

-- These two helpers must see ALL rows to give a correct answer:
--  * remaining_seats counts EVERY booking of a session, but under RLS a
--    member would only see her own -> wrong number of free seats;
--  * the trigger calls is_subscription_active while a member is booking,
--    and members have no right to read the subscription table.
-- SECURITY DEFINER = run with the owner's rights. Safe here because they
-- only return a number / a boolean, never the hidden rows themselves.
ALTER FUNCTION remaining_seats(INT)        SECURITY DEFINER SET search_path = public;
ALTER FUNCTION is_subscription_active(INT) SECURITY DEFINER SET search_path = public;


-- ---------------------------------------------------------------------
-- 4) ROW-LEVEL SECURITY on booking
--    GRANT decides WHICH TABLE you can touch.
--    RLS decides WHICH ROWS of that table you can see / change.
--    Once enabled, a row is visible only if a policy says yes.
--    (The table owner / superuser is not affected.)
-- ---------------------------------------------------------------------
ALTER TABLE booking ENABLE ROW LEVEL SECURITY;

-- a member sees and changes only her own bookings,
-- and cannot create a booking in someone else's name (WITH CHECK)
CREATE POLICY member_own_bookings ON booking
  FOR ALL TO gym_member
  USING      ('member_' || member_id = current_user)
  WITH CHECK ('member_' || member_id = current_user);

-- a trainer sees only the bookings of the sessions he teaches
CREATE POLICY trainer_his_sessions ON booking
  FOR SELECT TO gym_trainer
  USING (EXISTS (SELECT 1 FROM class_session cs
                 WHERE cs.session_id = booking.session_id
                   AND 'trainer_' || cs.trainer_id = current_user));

-- admin sees everything
CREATE POLICY admin_all ON booking
  FOR ALL TO gym_admin
  USING (true) WITH CHECK (true);


-- ---------------------------------------------------------------------
-- 5) DEMO (for the oral). SET ROLE = "act as this user".
-- ---------------------------------------------------------------------
-- SET ROLE member_4;                -- Selma
-- SELECT * FROM booking;            -- only Selma's 2 bookings
-- SELECT book_seat(4, 3);           -- OK: Selma books Pilates for herself
-- SELECT book_seat(5, 3);           -- ERROR: cannot book for member 5
-- INSERT INTO booking (member_id, session_id) VALUES (4, 4);  -- ERROR: must use book_seat()
-- SELECT * FROM payment;            -- ERROR: permission denied
-- RESET ROLE;
--
-- SET ROLE trainer_1;               -- Amine
-- SELECT * FROM booking;            -- only bookings of Yoga / Pilates sessions
-- RESET ROLE;
