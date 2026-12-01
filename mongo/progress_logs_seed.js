// =====================================================================
//  Gym — MongoDB collection progress_logs (Component B)
//  File: mongo/progress_logs_seed.js
//  One document = one training session of one member.
//  member_id = member.person_id in PostgreSQL (4..9 exist in seed.sql,
//  10..1003 are created later with the Part C data).
// =====================================================================

db = db.getSiblingDB("gym");      // work in the "gym" database
db.progress_logs.drop();          // start clean: the script can be rerun

const STRENGTH = ["squat", "bench press", "deadlift", "shoulder press",
                  "lat pulldown", "biceps curl", "leg press", "lunges"];
const CARDIO   = ["treadmill", "rowing", "bike"];
const NOTES    = ["felt tired", "new personal best", "knee pain", "great session"];

// --- small helpers for random values ---
function rand(min, max)    { return min + Math.random() * (max - min); }
function randInt(min, max) { return Math.floor(rand(min, max + 1)); }
function pick(arr)         { return arr[randInt(0, arr.length - 1)]; }
function round1(x)         { return Math.round(x * 10) / 10; }

const FIRST_MEMBER = 4, LAST_MEMBER = 1003;   // 1000 members
const START = new Date("2026-01-01");
const DAY   = 24 * 3600 * 1000;               // one day in milliseconds

let batch = [];
let total = 0;

for (let m = FIRST_MEMBER; m <= LAST_MEMBER; m++) {
  let weight     = rand(55, 100);       // weight at the first session
  const strength = rand(0.6, 1.4);      // some members lift more than others
  const nbLogs   = randInt(8, 16);      // sessions logged by this member
  let day        = randInt(0, 30);      // first session in January

  for (let i = 0; i < nbLogs; i++) {
    day    += randInt(5, 20);           // next session 5 to 20 days later
    weight += rand(-0.8, 0.4);          // weight goes down slowly
    const progress = 1 + i * 0.03;      // loads go up ~3% per session

    // 3 to 5 different strength exercises
    const names = STRENGTH.slice().sort(() => Math.random() - 0.5).slice(0, randInt(3, 5));
    const exercises = [];
    for (const name of names) {
      const sets = [];
      const nbSets = randInt(2, 4);
      for (let s = 0; s < nbSets; s++) {
        sets.push({ reps: randInt(6, 12),
                    weight_kg: Math.round(rand(20, 60) * strength * progress) });
      }
      exercises.push({ name: name, type: "strength", sets: sets });
    }

    // half the sessions end with cardio: different fields, no "sets"
    if (Math.random() < 0.5) {
      exercises.push({ name: pick(CARDIO), type: "cardio",
                       duration_min: randInt(10, 30),
                       distance_km: round1(rand(1.5, 6)) });
    }

    const doc = {
      member_id: m,
      date: new Date(START.getTime() + day * DAY),
      body: { weight_kg: round1(weight) },
      exercises: exercises
    };

    // measurements only once every 4 sessions (about once a month)
    if (i % 4 === 0) {
      doc.body.measurements = { waist_cm: round1(60 + (weight - 55) * 0.6),
                                chest_cm: round1(rand(85, 115)),
                                arm_cm:   round1(rand(26, 40)) };
    }
    // a note only sometimes
    if (Math.random() < 0.2) doc.notes = pick(NOTES);

    batch.push(doc);
    if (batch.length === 1000) {        // insert 1000 at a time (faster)
      db.progress_logs.insertMany(batch);
      total += batch.length;
      batch = [];
    }
  }
}
if (batch.length > 0) { db.progress_logs.insertMany(batch); total += batch.length; }

// indexes for our queries: by member and date, and by exercise name
db.progress_logs.createIndex({ member_id: 1, date: 1 });
db.progress_logs.createIndex({ "exercises.name": 1 });

print("progress_logs inserted: " + total);
print("documents in collection: " + db.progress_logs.countDocuments());