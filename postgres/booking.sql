-- =====================================================================
--  Gym & class booking — concurrency-safe booking (Component A)
--  File: postgres/booking.sql   (run AFTER schema.sql, seed.sql, logic.sql)
--
--  THE PROBLEM: booking the last seat
--    Session 5 (Yoga 10/12) has capacity 2 and 1 confirmed booking, so
--    1 seat is left. Two members book at the same moment:
--      A: remaining_seats(5) -> 1   "ok, a seat is free"
--      B: remaining_seats(5) -> 1   "ok, a seat is free"
--      A: INSERT booking ... COMMIT
--      B: INSERT booking ... COMMIT
--    -> 3 bookings for 2 seats. Each transaction read a value that the
--       other one made false before committing (write skew: the two
--       INSERTs touch different rows, so no row lock ever stops them).
--
--  THE FIX: SELECT ... FOR UPDATE on the class_session row
--    Every booking of session 5 first locks the SAME row (session 5).
--    The second transaction waits until the first one commits; then,
--    in READ COMMITTED (PostgreSQL's default), its next statement sees
--    the new booking, counts 0 seats left and refuses.
--
--  Part 1 below creates book_seat(), the safe booking function.
--  Part 2 is the two-window demo script (to copy into two psql windows).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Part 1: book_seat(member_id, session_id) -> new booking_id
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION book_seat(p_member_id INT, p_session_id INT)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER              -- runs with the owner's rights (see below)
SET search_path = public
AS $$
DECLARE
    v_booking_id INT;
    -- who is calling? (the role set with SET ROLE, else the login user)
    v_caller TEXT := CASE WHEN current_setting('role') <> 'none'
                          THEN current_setting('role') ELSE session_user END;
BEGIN
    -- 0) SECURITY DEFINER: a member has no UPDATE right on class_session,
    --    so she could not take the FOR UPDATE lock herself. The function
    --    runs as its owner instead. Because the owner bypasses RLS, we
    --    re-check here what RLS would check: a member books only for herself.
    IF v_caller LIKE 'member\_%' AND v_caller <> 'member_' || p_member_id THEN
        RAISE EXCEPTION 'Role % cannot book for member %', v_caller, p_member_id;
    END IF;

    -- 1) Lock the session row. A second booking of the same session
    --    waits HERE until our transaction ends (COMMIT or ROLLBACK).
    --    Bookings of other sessions are not blocked (row lock, not table lock).
    PERFORM 1
    FROM class_session
    WHERE session_id = p_session_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Session % does not exist', p_session_id;
    END IF;

    -- 2) Count the seats only AFTER holding the lock, so the count
    --    includes the booking of whoever held the lock before us.
    IF remaining_seats(p_session_id) <= 0 THEN
        RAISE EXCEPTION 'Session % is full', p_session_id;
    END IF;

    -- 3) Insert. The trigger from logic.sql still checks the subscription,
    --    and UNIQUE (member_id, session_id) still blocks a double booking.
    INSERT INTO booking (member_id, session_id)
    VALUES (p_member_id, p_session_id)
    RETURNING booking_id INTO v_booking_id;

    RETURN v_booking_id;
END;
$$;


-- =====================================================================
-- Part 2: TWO-WINDOW DEMO (copy step by step, do not run as one file)
--
-- Open two terminals and connect in each:
--   docker exec -it <postgres container> psql -U student -d gym
-- Members used: Rania (5) and Karim (6), both with an active subscription.
-- Before each scenario, reset session 5 to "1 seat left":
--   DELETE FROM booking WHERE session_id = 5 AND member_id IN (5, 6);
-- =====================================================================

-- ---------------- Scenario 1: WITHOUT a lock -> overbooking ----------
--
-- Step | Window A (Rania, 5)                      | Window B (Karim, 6)
-- -----+------------------------------------------+---------------------------------------
--  1   | BEGIN;                                   |
--      | SELECT remaining_seats(5);   -- 1        |
--  2   |                                          | BEGIN;
--      |                                          | SELECT remaining_seats(5);   -- 1
--  3   | INSERT INTO booking (member_id,          |
--      |   session_id) VALUES (5, 5);             |
--  4   |                                          | INSERT INTO booking (member_id,
--      |                                          |   session_id) VALUES (6, 5);
--      |                                          | -- no wait: a different row
--  5   | COMMIT;                                  |
--  6   |                                          | COMMIT;
--  7   | SELECT remaining_seats(5);   -- -1  !!!  |
--      | -- 3 confirmed bookings for capacity 2   |

-- ---------------- Scenario 2: WITH book_seat() (FOR UPDATE) ---------
-- (reset first: DELETE FROM booking WHERE session_id = 5 AND member_id IN (5, 6);)
--
-- Step | Window A (Rania, 5)                      | Window B (Karim, 6)
-- -----+------------------------------------------+---------------------------------------
--  1   | BEGIN;                                   |
--      | SELECT book_seat(5, 5);   -- ok, locks   |
--      |                           -- session 5   |
--  2   |                                          | BEGIN;
--      |                                          | SELECT book_seat(6, 5);
--      |                                          | -- WAITS (A holds the lock)
--  3   | COMMIT;                                  |
--  4   |                                          | -- unblocks:
--      |                                          | -- ERROR: Session 5 is full
--      |                                          | ROLLBACK;
--  5   | SELECT remaining_seats(5);   -- 0        |
--      | -- 2 confirmed bookings, capacity kept   |
--
-- While B waits, a third window can show the lock:
--   SELECT pid, state, wait_event_type, query
--   FROM pg_stat_activity WHERE datname = 'gym' AND state <> 'idle';
--
-- Why not SERIALIZABLE instead? It would also prevent the overbooking:
-- PostgreSQL would detect the conflict and abort one transaction with
-- "could not serialize access", and the application would have to retry.
-- FOR UPDATE makes the second booking WAIT and then get a clear answer
-- ("full"), with no retry loop. It relies on READ COMMITTED (default):
-- each statement takes a fresh snapshot, so the count after the lock
-- sees the other booking.
