// =====================================================================
//  Gym — MongoDB queries on progress_logs (Component B)
//  File: mongo/progress_logs_queries.js   (run AFTER progress_logs_seed.js)
// =====================================================================

db = db.getSiblingDB("gym");

// ---------------------------------------------------------------------
// Q1 — A member's weight over the months (member 4 = Selma)
//   $match : keep only this member's logs (uses the index member_id+date)
//   $group : one group per month ("2026-01", "2026-02", ...),
//            average weight of the sessions in that month
//   $sort  : months in order
// ---------------------------------------------------------------------
print("\n=== Q1: weight of member 4 per month ===");
printjson(db.progress_logs.aggregate([
  { $match: { member_id: 4 } },
  { $group: {
      _id: { $dateToString: { format: "%Y-%m", date: "$date" } },
      avg_weight_kg: { $avg: "$body.weight_kg" },
      sessions: { $sum: 1 }
  } },
  { $sort: { _id: 1 } },
  { $project: { _id: 0, month: "$_id", sessions: 1,
                avg_weight_kg: { $round: ["$avg_weight_kg", 1] } } }
]).toArray());

// ---------------------------------------------------------------------
// Q2 — The 5 most used exercises (all members)
//   $unwind : one document per exercise of each session
//   $group  : count by exercise name
//   $sort   : most used first
//   $limit  : keep 5
// ---------------------------------------------------------------------
print("\n=== Q2: top 5 exercises ===");
printjson(db.progress_logs.aggregate([
  { $unwind: "$exercises" },
  { $group: { _id: "$exercises.name", times: { $sum: 1 } } },
  { $sort: { times: -1 } },
  { $limit: 5 }
]).toArray());

// ---------------------------------------------------------------------
// Q3 — Personal best of member 4 on the squat
//   2 levels of arrays: exercises[] then sets[], so 2 $unwind
//   $match  (1st) : this member only (index)
//   $unwind       : one document per exercise
//   $match  (2nd) : keep only the squat
//   $unwind       : one document per set
//   $sort/$limit  : the heaviest set
// ---------------------------------------------------------------------
print("\n=== Q3: squat personal best of member 4 ===");
printjson(db.progress_logs.aggregate([
  { $match: { member_id: 4 } },
  { $unwind: "$exercises" },
  { $match: { "exercises.name": "squat" } },
  { $unwind: "$exercises.sets" },
  { $sort: { "exercises.sets.weight_kg": -1 } },
  { $limit: 1 },
  { $project: { _id: 0, date: 1,
                weight_kg: "$exercises.sets.weight_kg",
                reps: "$exercises.sets.reps" } }
]).toArray());