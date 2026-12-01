-- =====================================================================
--  Gym & class booking — PostgreSQL schema (Component A)
--  File: postgres/schema.sql
--  Run:  psql -U postgres -d gym -f postgres/schema.sql
--  This file only creates the STRUCTURE (types + tables + constraints).
--  Data goes in seed.sql, logic in logic.sql, views in views.sql, etc.
-- =====================================================================

-- Start from a clean state so the file can be run again and again.
DROP TABLE IF EXISTS checkin, payment, booking, class_session,
                     gym_class, room, subscription,
                     trainer, member, person CASCADE;
DROP TYPE  IF EXISTS address_t CASCADE;


-- ---------------------------------------------------------------------
-- 1) COMPOSITE TYPE  (object-relational feature, Chapter 3)
--    One column that holds a small "object" with 3 fields.
--    Usage:  (address).city   or   ROW('12 rue X','El Khroub','Constantine')
-- ---------------------------------------------------------------------
CREATE TYPE address_t AS (
    street  VARCHAR(100),
    city    VARCHAR(50),
    wilaya  VARCHAR(50)
);


-- ---------------------------------------------------------------------
-- 2) INHERITANCE  person  ->  member, trainer
--    Common columns are written once in "person";
--    member and trainer get them automatically + their own columns.
--    IMPORTANT LIMIT: PRIMARY KEY, UNIQUE and FOREIGN KEY are NOT
--    inherited, so we declare them again in each child table.
--    All three share the same sequence, so an id is never repeated.
-- ---------------------------------------------------------------------
CREATE TABLE person (
    person_id   SERIAL       PRIMARY KEY,
    first_name  VARCHAR(50)  NOT NULL,
    last_name   VARCHAR(50)  NOT NULL,
    email       VARCHAR(100) NOT NULL UNIQUE
                CHECK (email LIKE '%_@_%._%'),
    phone       VARCHAR(20),
    birth_date  DATE         CHECK (birth_date > DATE '1900-01-01'),
    address     address_t                     -- composite type column
);

CREATE TABLE member (
    join_date   DATE NOT NULL DEFAULT CURRENT_DATE,
    PRIMARY KEY (person_id),                  -- re-declared (not inherited)
    UNIQUE (email)                            -- re-declared (not inherited)
) INHERITS (person);

CREATE TABLE trainer (
    specialties TEXT[]        NOT NULL DEFAULT '{}',   -- ARRAY column
    hire_date   DATE          NOT NULL DEFAULT CURRENT_DATE,
    hourly_rate NUMERIC(8,2)  NOT NULL CHECK (hourly_rate > 0),
    PRIMARY KEY (person_id),
    UNIQUE (email),
    CHECK (cardinality(specialties) >= 1)     -- at least one specialty
) INHERITS (person);


-- ---------------------------------------------------------------------
-- 3) SUBSCRIPTION  (a member pays for a period of access)
--    1 member  ->  many subscriptions over time
-- ---------------------------------------------------------------------
CREATE TABLE subscription (
    subscription_id SERIAL       PRIMARY KEY,
    member_id       INT          NOT NULL REFERENCES member(person_id),
    plan_type       VARCHAR(10)  NOT NULL
                    CHECK (plan_type IN ('monthly','quarterly','yearly')),
    start_date      DATE         NOT NULL,
    end_date        DATE         NOT NULL,
    price           NUMERIC(8,2) NOT NULL CHECK (price >= 0),
    CHECK (end_date > start_date)
);


-- ---------------------------------------------------------------------
-- 4) ROOM  (lookup table: the physical rooms of the gym)
-- ---------------------------------------------------------------------
CREATE TABLE room (
    room_id   SERIAL      PRIMARY KEY,
    name      VARCHAR(50) NOT NULL UNIQUE,
    capacity  INT         NOT NULL CHECK (capacity > 0)
);


-- ---------------------------------------------------------------------
-- 5) GYM_CLASS  (the "catalog": Yoga, CrossFit, Zumba ...)
--    named gym_class because CLASS is a word used by SQL itself.
-- ---------------------------------------------------------------------
CREATE TABLE gym_class (
    class_id      SERIAL       PRIMARY KEY,
    name          VARCHAR(50)  NOT NULL UNIQUE,
    description   TEXT,
    level         VARCHAR(12)  NOT NULL DEFAULT 'beginner'
                  CHECK (level IN ('beginner','intermediate','advanced')),
    duration_min  INT          NOT NULL CHECK (duration_min BETWEEN 15 AND 180)
);


-- ---------------------------------------------------------------------
-- 6) CLASS_SESSION  (one scheduled occurrence of a class:
--    "Yoga, Monday 10:00, room A, with trainer Amine")
--    links gym_class + trainer + room
-- ---------------------------------------------------------------------
CREATE TABLE class_session (
    session_id  SERIAL    PRIMARY KEY,
    class_id    INT       NOT NULL REFERENCES gym_class(class_id),
    trainer_id  INT       NOT NULL REFERENCES trainer(person_id),
    room_id     INT       NOT NULL REFERENCES room(room_id),
    starts_at   TIMESTAMP NOT NULL,
    ends_at     TIMESTAMP NOT NULL,
    capacity    INT       NOT NULL CHECK (capacity > 0),
    CHECK (ends_at > starts_at),
    UNIQUE (room_id, starts_at)        -- a room can't host 2 sessions at the same start time
);


-- ---------------------------------------------------------------------
-- 7) BOOKING  (a member reserves a seat in a session)
--    This is the many-to-many link between member and class_session.
-- ---------------------------------------------------------------------
CREATE TABLE booking (
    booking_id  SERIAL      PRIMARY KEY,
    member_id   INT         NOT NULL REFERENCES member(person_id),
    session_id  INT         NOT NULL REFERENCES class_session(session_id)
                            ON DELETE CASCADE,
    booked_at   TIMESTAMP   NOT NULL DEFAULT now(),
    status      VARCHAR(10) NOT NULL DEFAULT 'confirmed'
                CHECK (status IN ('confirmed','cancelled')),
    UNIQUE (member_id, session_id)     -- no double booking of the same session
);


-- ---------------------------------------------------------------------
-- 8) PAYMENT  (money received for a subscription)
--    No member_id here: we reach the member through the subscription
--    (keeping it would repeat data -> breaks 3NF).
-- ---------------------------------------------------------------------
CREATE TABLE payment (
    payment_id      SERIAL       PRIMARY KEY,
    subscription_id INT          NOT NULL REFERENCES subscription(subscription_id),
    amount          NUMERIC(8,2) NOT NULL CHECK (amount > 0),
    paid_at         TIMESTAMP    NOT NULL DEFAULT now(),
    method          VARCHAR(10)  NOT NULL
                    CHECK (method IN ('cash','card','transfer'))
);


-- ---------------------------------------------------------------------
-- 9) CHECKIN  (each time a member enters the gym)
--    This is the big "event" table used later in Part C (100k+ rows).
-- ---------------------------------------------------------------------
CREATE TABLE checkin (
    checkin_id  BIGSERIAL PRIMARY KEY,
    member_id   INT       NOT NULL REFERENCES member(person_id),
    checkin_at  TIMESTAMP NOT NULL DEFAULT now()
);
