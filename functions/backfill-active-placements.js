// One-time lookup for projects created before the single-placement rule.
// node functions/backfill-active-placements.js --project PROJECT_ID [--apply]
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const [option, projectId, flag, ...extra] = process.argv.slice(2);
if (option !== '--project' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId)
    || (flag !== undefined && flag !== '--apply') || extra.length) {
  throw new Error('Usage: node functions/backfill-active-placements.js --project PROJECT_ID [--apply]');
}
const apply = flag === '--apply';
const db = getFirestore(initializeApp({projectId}));
console.log(projectId, process.env.FIRESTORE_EMULATOR_HOST ? 'emulator' : 'hosted', apply ? 'apply' : 'dry run');

// Use one transaction for the small academic dataset, refuse oversized migrations.
const result = await db.runTransaction(async tx => {
  const active = await tx.get(db.collection('projects').where('status','==','active').select('studentIDs'));
  const students = new Map();
  for (const project of active.docs) {
    const ids = project.get('studentIDs');
    if (!Array.isArray(ids)) throw new Error('Missing student list on project ' + project.id);
    for (const uid of ids) {
      if (typeof uid !== 'string' || !uid.trim() || uid.includes('/') || uid === '.' || uid === '..') {
        throw new Error('Invalid student ID on project ' + project.id);
      }
      if (students.has(uid)) throw new Error('Duplicate active assignment on projects ' + students.get(uid) + ' and ' + project.id);
      students.set(uid, project.id);
    }
  }
  if (students.size > 450) throw new Error('Too many assignments for this one-time migration.');
  const missing = [];
  for (const [uid, projectID] of students) {
    const ref = db.collection('activePlacements').doc(uid);
    const existing = await tx.get(ref);
    if (!existing.exists) missing.push({ref, projectID});
    else if (existing.get('projectID') !== projectID) throw new Error('Conflicting lookup for project ' + projectID);
  }
  if (apply) for (const {ref, projectID} of missing) tx.create(ref, {projectID});
  return {activeProjects: active.size, alreadyLinked: students.size - missing.length,
    missing: missing.length, created: apply ? missing.length : 0};
});
console.log(result);
