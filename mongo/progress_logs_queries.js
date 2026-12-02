// =====================================================================
//  Gym — MongoDB queries on workout_programs   (owner: Selssabil)
//  File: mongo/workout_programs_queries.js
//  Run:  mongosh gym mongo/workout_programs_queries.js
//  (or copy each query into mongosh one by one for the demo)
// =====================================================================

db = db.getSiblingDB("gym");

// ---------------------------------------------------------------------
// Q1 — Find programs by level and goal (filter + projection + sort)
//      "Show me the beginner weight-loss programs, shortest first."
//      Uses the index { level: 1, goal: 1 }.
// ---------------------------------------------------------------------
print("\n--- Q1: beginner weight-loss programs ---");
printjson(
  db.workout_programs.find(
    { level: "beginner", goal: "weight_loss" },
    { _id: 0, code: 1, name: 1, duration_weeks: 1, trainer_id: 1 }
  ).sort({ duration_weeks: 1 }).limit(5).toArray()
);

// ---------------------------------------------------------------------
// Q2 — The full program of ONE member, in ONE read, no JOIN
//      "Which programs is member 4 (Selma) following?"
//      enrolled_members is an array: MongoDB matches if 4 is inside it.
//      In PostgreSQL this would need program + week + day + exercise
//      tables and 3 JOINs to rebuild the same tree.
// ---------------------------------------------------------------------
print("\n--- Q2: programs followed by member 4 ---");
printjson(
  db.workout_programs.find(
    { enrolled_members: 4 },
    { _id: 0, code: 1, name: 1, level: 1, weeks: 1 }
  ).limit(1).toArray()
);

// ---------------------------------------------------------------------
// Q3 — Search INSIDE the nested tree (dot notation through arrays)
//      "Programs that contain Deadlift heavier than 100 kg."
//      $elemMatch: both conditions must be true on the SAME exercise.
// ---------------------------------------------------------------------
print("\n--- Q3: programs with a deadlift > 100 kg ---");
print(
  db.workout_programs.countDocuments({
    "weeks.days.exercises": { $elemMatch: { name: "deadlift", weight_kg: { $gt: 100 } } }
  }) + " programs"
);

// ---------------------------------------------------------------------
// Q4 — AGGREGATION: the most used exercises in all programs
//      $unwind opens each array level (weeks -> days -> exercises),
//      then $group counts per exercise name.
// ---------------------------------------------------------------------
print("\n--- Q4: top 5 exercises (aggregation) ---");
printjson(
  db.workout_programs.aggregate([
    { $unwind: "$weeks" },
    { $unwind: "$weeks.days" },
    { $unwind: "$weeks.days.exercises" },
    { $group: {
        _id: "$weeks.days.exercises.name",
        times_used: { $sum: 1 },
        programs:   { $addToSet: "$code" }
    }},
    { $project: { _id: 0, exercise: "$_id", times_used: 1, nb_programs: { $size: "$programs" } } },
    { $sort: { times_used: -1 } },
    { $limit: 5 }
  ]).toArray()
);

// ---------------------------------------------------------------------
// Q5 — AGGREGATION: per trainer, how many programs / members / avg length
//      trainer_id is the same id as trainer.person_id in PostgreSQL.
// ---------------------------------------------------------------------
print("\n--- Q5: stats per trainer (aggregation) ---");
printjson(
  db.workout_programs.aggregate([
    { $group: {
        _id: "$trainer_id",
        nb_programs: { $sum: 1 },
        avg_weeks:   { $avg: "$duration_weeks" },
        enrolments:  { $sum: { $size: "$enrolled_members" } }
    }},
    { $project: { _id: 0, trainer_id: "$_id", nb_programs: 1, enrolments: 1,
                  avg_weeks: { $round: ["$avg_weeks", 1] } } },
    { $sort: { trainer_id: 1 } }
  ]).toArray()
);

// ---------------------------------------------------------------------
// Q6 — UPDATE deep inside the arrays (arrayFilters)
//      "The trainer of PRG-0001 sets EVERY squat of the program to 5 sets."
//      $[]  = every week
//      $[d] = only days that HAVE exercises (rest days have none)
//      $[ex]= only exercises named squat
//      $set (not $inc): the update is IDEMPOTENT -> running it again
//      gives the same result (5 sets), so the demo can be replayed.
//      1st run: modifiedCount 1 · next runs: modifiedCount 0 (already 5).
// ---------------------------------------------------------------------
print("\n--- Q6: set every squat of PRG-0001 to 5 sets ---");
printjson(
  db.workout_programs.updateOne(
    { code: "PRG-0001" },
    { $set: { "weeks.$[].days.$[d].exercises.$[ex].sets": 5 } },
    { arrayFilters: [ { "d.exercises": { $exists: true } }, { "ex.name": "squat" } ] }
  )
);
printjson(
  db.workout_programs.findOne({ code: "PRG-0001" }, { _id: 0, "weeks.days.exercises": 1 })
);
