// Dry-run by default; review conflicts before applying with --apply.
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { pathToFileURL } from 'node:url';

export function reservationForCohort(id, cohort) {
  const {programmeID, name, academicYear} = cohort ?? {};
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(id) || cohort?.id !== id ||
      typeof programmeID !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(programmeID) ||
      typeof name !== 'string' || !name.trim() || name.length > 120 ||
      typeof academicYear !== 'string' || !academicYear.trim() || academicYear.length > 32 ||
      academicYear !== academicYear.trim() ||
      /[/|]/.test(name) || /[/|]/.test(academicYear)) {
    throw new Error(`Invalid cohort metadata: ${id}`);
  }
  const normalizedName = name.trim().toLowerCase();
  const year = academicYear.trim();
  const key = `${programmeID}|${year}|${normalizedName}`;
  if (normalizedName.length > 120 || Buffer.byteLength(key, 'utf8') > 1500) {
    throw new Error(`Invalid cohort metadata: ${id}`);
  }
  return {id: key, cohortID: id, programmeID, academicYear: year, normalizedName};
}

function matchesReservation(actual, expected) {
  const keys = Object.keys(expected);
  return actual && Object.keys(actual).length === keys.length &&
    keys.every(key => actual[key] === expected[key]);
}

export function planReservations(cohorts, reservations) {
  const existing = new Map(reservations.map(item => [item.id, item.data]));
  const seen = new Map();
  const writes = [];
  for (const cohort of cohorts) {
    const desired = reservationForCohort(cohort.id, cohort.data);
    if (seen.has(desired.id)) {
      throw new Error(`Duplicate cohort reservation: ${seen.get(desired.id)} and ${cohort.id}`);
    }
    seen.set(desired.id, cohort.id);
    if (existing.has(desired.id)) {
      if (!matchesReservation(existing.get(desired.id), desired)) {
        throw new Error(`Conflicting reservation for cohort: ${cohort.id}`);
      }
    } else {
      writes.push(desired);
    }
  }
  return writes;
}

export async function runMigration({projectID, apply = false, db: suppliedDB} = {}) {
  if (!projectID) throw new Error('projectID is required');
  if (!suppliedDB) initializeApp({projectId: projectID, credential: applicationDefault()});
  const db = suppliedDB ?? getFirestore();
  const [cohorts, reservations] = await Promise.all([
    db.collection('cohorts').get(),
    db.collection('cohortNameReservations').get()
  ]);
  const items = snapshot => snapshot.docs.map(doc => ({id: doc.id, data: doc.data()}));
  const writes = planReservations(items(cohorts), items(reservations));
  const summary = {mode: apply ? 'apply' : 'dry-run', cohorts: cohorts.size, missingReservations: writes.length};
  if (apply) {
    let applied = 0;
    for (const desired of writes) {
      const created = await db.runTransaction(async transaction => {
        const cohortRef = db.collection('cohorts').doc(desired.cohortID);
        const reservationRef = db.collection('cohortNameReservations').doc(desired.id);
        const [cohort, reservation] = await Promise.all([
          transaction.get(cohortRef), transaction.get(reservationRef)
        ]);
        if (!cohort.exists || !matchesReservation(reservationForCohort(cohort.id, cohort.data()), desired)) {
          throw new Error(`Cohort changed during migration: ${desired.cohortID}`);
        }
        if (reservation.exists) {
          if (!matchesReservation(reservation.data(), desired)) {
            throw new Error(`Reservation changed during migration: ${desired.cohortID}`);
          }
          return false;
        }
        transaction.create(reservationRef, desired);
        return true;
      });
      if (created) applied += 1;
    }
    summary.applied = applied;
  }
  return summary;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  try {
    const args = process.argv.slice(2);
    if (args.length < 2 || args.length > 3 || args[0] !== '--project' ||
        !args[1] || args[1].startsWith('-') || (args[2] && args[2] !== '--apply')) {
      throw new Error('Usage: node functions/backfill-cohort-name-reservations.js --project PROJECT_ID [--apply]');
    }
    console.log(JSON.stringify(await runMigration({projectID: args[1], apply: args[2] === '--apply'}), null, 2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
