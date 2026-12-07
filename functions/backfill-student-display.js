// Explicit admin migration for existing records; read-only preview unless --apply is passed.
// node functions/backfill-student-display.js FIREBASE_PROJECT_ID [--apply]
import {initializeApp, applicationDefault} from 'firebase-admin/app';
import {getFirestore} from 'firebase-admin/firestore';
import {syncStudentDisplay} from './student-display.js';
const [projectId, flag, ...extra] = process.argv.slice(2);
if (!projectId || (flag && flag !== '--apply') || extra.length) {
  throw new Error('Usage: node functions/backfill-student-display.js FIREBASE_PROJECT_ID [--apply]');
}
initializeApp({projectId, credential: applicationDefault()});
const db = getFirestore();
const projects = await db.collection('projects').get();
let count = 0;
for (const project of projects.docs) {
  for (const id of new Set(project.data().studentIDs ?? [])) {
    if (typeof id !== 'string' || !id || id.includes('/')) continue;
    if (flag === '--apply') await syncStudentDisplay(db, project.id, id);
    count++;
  }
}
console.log(`${flag === '--apply' ? 'Synchronized' : 'Would synchronize'} ${count} assigned student display records.`);
