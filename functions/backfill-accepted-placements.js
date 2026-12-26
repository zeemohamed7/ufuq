import {initializeApp} from 'firebase-admin/app';
import {getFirestore} from 'firebase-admin/firestore';
import {provisionAcceptedPlacement} from './accepted-placement.js';

const args = process.argv.slice(2);
const projectId = args.find(arg => arg.startsWith('--project='))?.slice('--project='.length);
const applicationID = args.find(arg => arg.startsWith('--application='))?.slice('--application='.length);
const apply = args.includes('--apply');
if (!projectId || (applicationID !== undefined && (!applicationID || applicationID.includes('/')))) {
  throw new Error('Usage: node functions/backfill-accepted-placements.js --project=PROJECT [--application=ID] [--apply]');
}
if (process.env.FIRESTORE_EMULATOR_HOST && !projectId.startsWith('demo-')) {
  throw new Error('Use a demo project ID with the emulator.');
}

const db = getFirestore(initializeApp({projectId}));
const candidates = applicationID ? [db.collection('applications').doc(applicationID)]
  : (await db.collection('applications').where('status', '==', 'accepted').select().get()).docs.map(doc => doc.ref);
const totals = {};
for (const candidate of candidates) {
  if (!apply) {
    const membership = await db.collection('projectMemberships').doc(candidate.id).get();
    const key = membership.exists ? 'already-linked' : 'missing-link';
    totals[key] = (totals[key] ?? 0) + 1;
    continue;
  }
  const result = await provisionAcceptedPlacement(db, candidate.id);
  const key = result.reason ?? result.status;
  totals[key] = (totals[key] ?? 0) + 1;
}
console.log(JSON.stringify({mode: apply ? 'apply' : 'audit', candidates: candidates.length, totals}));
