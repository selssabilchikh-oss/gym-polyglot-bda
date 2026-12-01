// =====================================================================
//  Gym — MongoDB  (Component B)
//  Collection: workout_programs   (owner: Selssabil)
//  File: mongo/workout_programs_seed.js
//  Run:  mongosh gym mongo/workout_programs_seed.js
//
//  A training program is a TREE: program -> weeks -> days -> exercises.
//  Its shape changes from one program to another (strength exercises
//  have sets/reps/weight, cardio has duration/intensity, some days are
//  rest days...). In a document store we keep the whole tree in ONE
//  document and read it in ONE go, with no JOIN.
//
//  Links with PostgreSQL (same domain, same ids):
//    trainer_id        -> trainer.person_id  (1..3)
//    enrolled_members  -> member.person_id   (4..1003; 4..9 exist now,
//                                             the rest are created in Part C)
// =====================================================================

db = db.getSiblingDB("gym");
db.workout_programs.drop();

// ---------------------------------------------------------------------
// 1) Two hand-written "reference" programs (easy to read / to show)
// ---------------------------------------------------------------------
db.workout_programs.insertMany([
  {
    code: "PRG-0001",
    name: "Full Body Beginner",
    level: "beginner",
    goal: "general_fitness",
    trainer_id: 1,                         // Amine
    duration_weeks: 2,
    tags: ["full_body", "no_equipment"],
    enrolled_members: [4, 5, 9],           // Selma, Rania, Lina
    created_at: ISODate("2026-09-01"),
    weeks: [
      { week: 1, days: [
        { day: "Mon", focus: "full_body", exercises: [
          { name: "squat",   type: "strength", sets: 3, reps: 12, rest_sec: 60 },
          { name: "push-up", type: "strength", sets: 3, reps: 10, rest_sec: 60 },
          { name: "plank",   type: "core",     sets: 3, hold_sec: 30 }
        ]},
        { day: "Wed", focus: "cardio", exercises: [
          { name: "treadmill", type: "cardio", duration_min: 20, intensity: "low" }
        ]},
        { day: "Fri", rest: true }           // a rest day: no exercises at all
      ]},
      { week: 2, days: [
        { day: "Mon", focus: "full_body", exercises: [
          { name: "squat",   type: "strength", sets: 4, reps: 12, rest_sec: 60 },
          { name: "push-up", type: "strength", sets: 4, reps: 12, rest_sec: 60 }
        ]},
        { day: "Thu", focus: "cardio", exercises: [
          { name: "bike", type: "cardio", duration_min: 25, intensity: "medium" }
        ]}
      ]}
    ]
  },
  {
    code: "PRG-0002",
    name: "CrossFit Strength Block",
    level: "advanced",
    goal: "strength",
    trainer_id: 3,                         // Yacine
    duration_weeks: 1,
    tags: ["crossfit", "barbell"],
    enrolled_members: [6],                 // Karim
    created_at: ISODate("2026-10-15"),
    weeks: [
      { week: 1, days: [
        { day: "Tue", focus: "legs", exercises: [
          { name: "back squat", type: "strength", sets: 5, reps: 5, weight_kg: 80, rest_sec: 120 },
          { name: "box jump",   type: "plyo",     sets: 4, reps: 8 }
        ]},
        { day: "Thu", focus: "wod", exercises: [
          { name: "deadlift", type: "strength", sets: 5, reps: 3, weight_kg: 110, rest_sec: 150 },
          { name: "rowing",   type: "cardio",   duration_min: 10, intensity: "high" }
        ]}
      ]}
    ]
  }
]);


// ---------------------------------------------------------------------
// 2) Generated programs (volume for meaningful queries)
//    Random but realistic: each program gets 2..8 weeks, 2..4 training
//    days per week, 2..5 exercises per day, from a catalogue.
// ---------------------------------------------------------------------
const N_PROGRAMS = 2000;

const levels = ["beginner", "intermediate", "advanced"];
const goals  = ["weight_loss", "strength", "endurance", "general_fitness", "flexibility"];
const days   = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const focus  = ["full_body", "legs", "upper_body", "core", "cardio", "mobility"];
const tagsPool = ["full_body", "no_equipment", "barbell", "dumbbell", "crossfit",
                  "yoga", "home", "machines", "hiit"];
const catalogue = [
  { name: "squat",      type: "strength" }, { name: "deadlift",   type: "strength" },
  { name: "bench press",type: "strength" }, { name: "push-up",    type: "strength" },
  { name: "pull-up",    type: "strength" }, { name: "lunge",      type: "strength" },
  { name: "plank",      type: "core" },     { name: "crunch",     type: "core" },
  { name: "treadmill",  type: "cardio" },   { name: "bike",       type: "cardio" },
  { name: "rowing",     type: "cardio" },   { name: "jump rope",  type: "cardio" },
  { name: "box jump",   type: "plyo" },     { name: "sun salutation", type: "yoga" }
];

const rnd  = (a, b) => a + Math.floor(Math.random() * (b - a + 1));   // int in [a, b]
const pick = arr => arr[rnd(0, arr.length - 1)];

function makeExercise() {
  const e = pick(catalogue);
  // the SHAPE depends on the type -> this is why a document model fits
  if (e.type === "strength") {
    const ex = { name: e.name, type: e.type, sets: rnd(3, 5), reps: rnd(5, 15), rest_sec: pick([60, 90, 120]) };
    if (Math.random() < 0.5) ex.weight_kg = rnd(10, 120);
    return ex;
  }
  if (e.type === "cardio") return { name: e.name, type: e.type, duration_min: rnd(10, 40), intensity: pick(["low", "medium", "high"]) };
  if (e.type === "core")   return { name: e.name, type: e.type, sets: rnd(2, 4), hold_sec: rnd(20, 60) };
  if (e.type === "yoga")   return { name: e.name, type: e.type, rounds: rnd(3, 8) };
  return { name: e.name, type: e.type, sets: rnd(3, 5), reps: rnd(6, 12) };       // plyo
}

const docs = [];
for (let i = 3; i <= N_PROGRAMS + 2; i++) {
  const nWeeks = rnd(2, 8);
  const weeks = [];
  for (let w = 1; w <= nWeeks; w++) {
    const trainingDays = days.slice().sort(() => Math.random() - 0.5).slice(0, rnd(2, 4));
    weeks.push({
      week: w,
      days: trainingDays.map(d => ({
        day: d,
        focus: pick(focus),
        exercises: Array.from({ length: rnd(2, 5) }, makeExercise)
      }))
    });
  }
  const members = Array.from({ length: rnd(0, 15) }, () => rnd(4, 1003));
  docs.push({
    code: "PRG-" + String(i).padStart(4, "0"),
    name: pick(["Fit", "Power", "Burn", "Core", "Flex", "Iron"]) + " Program " + i,
    level: pick(levels),
    goal: pick(goals),
    trainer_id: rnd(1, 3),
    duration_weeks: nWeeks,
    tags: [...new Set([pick(tagsPool), pick(tagsPool)])],
    enrolled_members: [...new Set(members)],
    created_at: new Date(2025, rnd(0, 22), rnd(1, 28)),
    weeks: weeks
  });
}
db.workout_programs.insertMany(docs);


// ---------------------------------------------------------------------
// 3) Indexes used by the queries
// ---------------------------------------------------------------------
db.workout_programs.createIndex({ code: 1 }, { unique: true });
db.workout_programs.createIndex({ level: 1, goal: 1 });
db.workout_programs.createIndex({ enrolled_members: 1 });   // multikey (array) index

print("workout_programs: " + db.workout_programs.countDocuments() + " documents");
