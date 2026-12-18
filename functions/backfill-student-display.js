// Explicit admin migration for existing records; read-only preview unless --apply is passed.
// node functions/backfill-student-display.js FIREBASE_PROJECT_ID [--missing-only] [--apply]
import {initializeApp, applicationDefault} from 'firebase-admin/app';
import {getFirestore} from 'firebase-admin/firestore';
import {displayFor, syncStudentDisplay} from './student-display.js';
const [projectId, ...options] = process.argv.slice(2);
const missingOnly = options[0] === '--missing-only';
if (missingOnly) options.shift();
const [flag, ...extra] = options;
if (!projectId || projectId.startsWith('-') || (flag && flag !== '--apply') || extra.length) {
  throw new Error('Usage: node functions/backfill-student-display.js FIREBASE_PROJECT_ID [--missing-only] [--apply]');
}
initializeApp({projectId, credential: applicationDefault()});
const db = getFirestore();
const projects = await db.collection('projects').select('studentIDs').get();
const counts = {missing: 0, existing: 0, unavailable: 0, created: 0};
async function fillMissing(project, id) {
  return db.runTransaction(async tx => {
    const ref = project.ref.collection('studentDisplay').doc(id);
    const [current, account, display] = await tx.getAll(project.ref, db.collection('users').doc(id), ref,
      {fieldMask: ['studentIDs', 'id', 'status', 'roles', 'displayName']});
    if (display.exists) return display.get('displayName')?.trim() ? 'existing' : 'unavailable';
    const value = displayFor(current.data(), id, account.data());
    if (!value || value.displayName.includes('@')) return 'unavailable';
    if (flag !== '--apply') return 'missing';
    tx.create(ref, value);
    return 'created';
  });
}
let count = 0;
for (const project of projects.docs) {
  for (const id of new Set(project.data().studentIDs ?? [])) {
    if (typeof id !== 'string' || !id || id.includes('/')) continue;
    if (missingOnly) {
      counts[await fillMissing(project, id)]++;
      continue;
    }
    if (flag === '--apply') await syncStudentDisplay(db, project.id, id);
    count++;
  }
}
if (missingOnly) console.log(projectId, flag === '--apply' ? 'apply' : 'preview', counts);
else console.log(`${flag === '--apply' ? 'Synchronized' : 'Would synchronize'} ${count} assigned student display records.`);
