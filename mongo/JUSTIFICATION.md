# Why MongoDB for progress_logs

## Access pattern
The app always reads **one whole training session of one member**
(screen "my last session"), or all the sessions of one member in date
order (history, weight per month, personal best). So one session is
stored as **one document** that holds everything: body weight,
measurements, exercises and their sets. An index on
`{ member_id, date }` finds a member's sessions without scanning the
collection.

## Why MongoDB
- **Nested data, read together.** In PostgreSQL a session needs
  3 tables (session, exercise, set) and 2 JOINs to be read back.
  In MongoDB it is one document and one `find`.
- **The structure changes.** A strength exercise has `sets` (reps,
  weight); a cardio exercise has `duration_min` and `distance_km`;
  `measurements` and `notes` appear only in some sessions. In a table
  this means many `NULL` columns, and every new kind of exercise needs
  an `ALTER TABLE`. In MongoDB each document only holds its own fields.
- **Aggregation pipeline.** Our queries (most used exercises, weight
  per month, personal best) are `$unwind` → `$group` → `$sort`
  pipelines, readable stage by stage.
- **Volume.** Sessions grow every day for every member (~12,000 here);
  MongoDB is built to spread such a collection over several servers
  (sharding).

## What we lose
- **No foreign key.** MongoDB does not check that `member_id` exists
  in PostgreSQL. If a member is deleted there, their logs stay
  (orphans). The application must check it.
- **No transaction across the two databases.**

## Why not JSONB, Neo4j or Cassandra
- **JSONB in PostgreSQL** would also store the documents and keep the
  foreign key. We chose MongoDB because the whole workload is
  document reads and aggregations, which are simpler to write and read
  with the pipeline than with `jsonb_array_elements` and `->>`.
- **Neo4j** is built for data where the relationships matter (a graph).
  Our sessions have no relationships between them: each one is a
  complete document.
- **Cassandra** is built for very fast writes at large volume, but its
  queries are limited and it has no pipeline like `$unwind` + `$group`,
  which is what all our queries need.