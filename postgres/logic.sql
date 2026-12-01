-- =====================================================================
--  Gym & class booking — business logic (Component A)
--  File: postgres/logic.sql      (run AFTER schema.sql and seed.sql)
--  Run:  docker exec -i <postgres container> psql -U student -d gym < postgres/logic.sql
--
--  Contents
--    1) FUNCTION  is_subscription_active(member_id)  -> boolean
--    2) FUNCTION  remaining_seats(session_id)        -> int
--    3) TRIGGER   booking_check_subscription  (refuses a booking when
--                 the member's subscription has expired)
--    4) PROCEDURE renew_subscription(member_id, plan_type, method)
--                 new subscription + its payment in ONE transaction
--
--  Every object uses CREATE OR REPLACE / DROP IF EXISTS, so this file
--  can be run again and again.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1) is_subscription_active(member_id)
--    TRUE if the member has at least one subscription that covers today.
--    end_date is the last valid day, so BETWEEN (both ends included).
--    STABLE = reads tables but changes nothing, and gives the same answer
--    for the same input inside one statement.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION is_subscription_active(p_member_id INT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1
        FROM subscription s
        WHERE s.member_id = p_member_id
          AND CURRENT_DATE BETWEEN s.start_date AND s.end_date
    );
END;
$$;


-- ---------------------------------------------------------------------
-- 2) remaining_seats(session_id)
--    capacity of the session minus its CONFIRMED bookings
--    (a cancelled booking frees its seat).
--    Raises an error if the session does not exist, rather than
--    silently returning NULL.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION remaining_seats(p_session_id INT)
RETURNS INT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_capacity INT;
    v_booked   INT;
BEGIN
    SELECT capacity INTO v_capacity
    FROM class_session
    WHERE session_id = p_session_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Session % does not exist', p_session_id;
    END IF;

    SELECT count(*) INTO v_booked
    FROM booking
    WHERE session_id = p_session_id
      AND status = 'confirmed';

    RETURN v_capacity - v_booked;
END;
$$;


-- ---------------------------------------------------------------------
-- 3) TRIGGER: refuse a booking if the subscription has expired
--
--    BEFORE (not AFTER): we check the row before it is written; raising
--    an exception cancels the INSERT/UPDATE and nothing is stored.
--    FOR EACH ROW: the check runs once per booking row, and NEW is that row.
--    INSERT OR UPDATE OF status: also catches re-activating a cancelled
--    booking (UPDATE ... SET status = 'confirmed').
--    A cancellation is always allowed, so we only check 'confirmed'.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION check_subscription_before_booking()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'confirmed'
       AND NOT is_subscription_active(NEW.member_id) THEN
        RAISE EXCEPTION
            'Booking refused: member % has no active subscription',
            NEW.member_id
            USING HINT = 'Renew with CALL renew_subscription(member_id, plan, method);';
    END IF;

    RETURN NEW;          -- BEFORE trigger: returning NEW lets the row through
END;
$$;

DROP TRIGGER IF EXISTS booking_check_subscription ON booking;

CREATE TRIGGER booking_check_subscription
BEFORE INSERT OR UPDATE OF status ON booking
FOR EACH ROW
EXECUTE FUNCTION check_subscription_before_booking();


-- ---------------------------------------------------------------------
-- 4) PROCEDURE renew_subscription(member_id, plan_type, method)
--
--    Creates the new subscription AND records its payment.
--    Both INSERTs run in the same transaction as the CALL: if the
--    second one fails (e.g. an invalid payment method), the first one
--    is rolled back too. No subscription without a payment.
--
--    Start date: today if the member has no running subscription,
--    otherwise the day after the current one ends (no gap, no overlap).
--    Prices match the seed data: monthly 3500, quarterly 9000, yearly 30000.
--
--    PROCEDURE vs FUNCTION: a procedure is run with CALL, returns no value
--    (only INOUT parameters) and could COMMIT/ROLLBACK inside itself;
--    a function is used inside a query (SELECT f(...)) and returns a value.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE renew_subscription(
    p_member_id INT,
    p_plan_type VARCHAR,
    p_method    VARCHAR,
    INOUT p_subscription_id INT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_start    DATE;
    v_end      DATE;
    v_price    NUMERIC(8,2);
    v_last_end DATE;
BEGIN
    -- Duration and price come from the plan
    CASE p_plan_type
        WHEN 'monthly'   THEN v_price := 3500;
        WHEN 'quarterly' THEN v_price := 9000;
        WHEN 'yearly'    THEN v_price := 30000;
        ELSE RAISE EXCEPTION 'Unknown plan type: %', p_plan_type;
    END CASE;

    -- Continue after the current subscription if it is still running
    SELECT max(end_date) INTO v_last_end
    FROM subscription
    WHERE member_id = p_member_id;

    v_start := GREATEST(CURRENT_DATE, v_last_end + 1);   -- NULL is ignored by GREATEST
    v_end := v_start + CASE p_plan_type
                           WHEN 'monthly'   THEN INTERVAL '1 month'
                           WHEN 'quarterly' THEN INTERVAL '3 months'
                           ELSE                  INTERVAL '1 year'
                       END;

    -- 1st write: the subscription (the FK checks that the member exists)
    INSERT INTO subscription (member_id, plan_type, start_date, end_date, price)
    VALUES (p_member_id, p_plan_type, v_start, v_end, v_price)
    RETURNING subscription_id INTO p_subscription_id;

    -- 2nd write: its payment (CHECK on method may fail -> both are undone)
    INSERT INTO payment (subscription_id, amount, method)
    VALUES (p_subscription_id, v_price, p_method);

    RAISE NOTICE 'Member %: subscription % (% -> %), paid % DA by %',
        p_member_id, p_subscription_id, v_start, v_end, v_price, p_method;
END;
$$;
