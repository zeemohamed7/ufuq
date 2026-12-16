// Copy only the university number into existing cohort directory entries.
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const args = process.argv.slice(2);
const [, projectId, , cohort, flag] = args;
if (args[0] !== '--project' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId)
    || args[2] !== '--cohort' || !/^[A-Za-z0-9_-]{1,128}$/.test(cohort)
    || !(args.length === 4 || (args.length === 5 && flag === '--apply'))) {
  console.error('Usage: node functions/backfill-directory-student-numbers.js --project PROJECT --cohort COHORT [--apply]');
  process.exit(1);
}
const db = getFirestore(initializeApp({ projectId }));
const apply = flag === '--apply';
const counts = { ready: 0, unchanged: 0, missing: 0, conflicts: 0, applied: 0 };

async function check(reader, ref) {
  const uid = ref.id;
  const [entry, profile, enrollment] = await reader.getAll(
    ref, db.collection('studentProfiles').doc(uid),
    db.collection('studentEnrollments').doc(uid + '_' + cohort),
    { fieldMask: ['id', 'role', 'cohortID', 'studentNumber', 'studentID', 'status'] }
  );
  if (entry.get('id') !== uid || entry.get('role') !== 'student' || entry.get('cohortID') !== cohort
      || enrollment.get('studentID') !== uid || enrollment.get('cohortID') !== cohort
      || enrollment.get('status') !== 'active') return { state: 'conflicts' };
  const value = profile.get('studentNumber');
  if (value == null || value === '') return { state: 'missing' };
  if (profile.get('id') !== uid || profile.get('cohortID') !== cohort ||
      typeof value !== 'string' || !value.trim() || value.trim() === uid) return { state: 'conflicts' };
  const number = value.trim();
  const current = entry.get('studentNumber');
  if (current === number) return { state: 'unchanged' };
  if (current != null && current !== '') return { state: 'conflicts' };
  return { state: 'ready', number };
}

try {
  console.log(apply ? 'APPLY' : 'DRY RUN', projectId, cohort);
  const entries = await db.collection('academicDirectory').doc(cohort).collection('accounts')
    .where('role', '==', 'student').select().get();
  const planned = [];
  for (const entry of entries.docs) {
    const result = await check(db, entry.ref);
    counts[result.state]++;
    if (result.state === 'ready') planned.push(entry.ref);
  }
  if (counts.conflicts) {
    console.error('Conflicting or inactive records require review. No changes made.');
    process.exitCode = 1;
  } else if (apply) {
    for (const ref of planned) {
      await db.runTransaction(async tx => {
        const result = await check(tx, ref);
        if (result.state !== 'ready') throw new Error('Record changed');
        tx.update(ref, { studentNumber: result.number });
      });
      counts.applied++;
    }
  }
} catch (error) {
  console.error('Stopped. Check credentials and records, then repeat the dry run.', error.code ?? error.name);
  process.exitCode = 1;
} finally {
  console.log(counts);
  await db.terminate();
}
