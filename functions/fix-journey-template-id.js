// One-time migration. Preview by default; add --apply to write.
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const projectArg = process.argv.find((arg) => arg.startsWith('--project='));
const projectId = projectArg?.slice('--project='.length);
const apply = process.argv.includes('--apply');

if (!projectId) throw new Error('Usage: node functions/fix-journey-template-id.js --project=ufuq-afa76 [--apply]');

initializeApp({ projectId, credential: applicationDefault() });
const db = getFirestore();
const sourceRef = db.collection('journeyTemplates').doc('2023_v1');
const targetRef = db.collection('journeyTemplates').doc('ufuq-seven-stage-v1');

const source = await sourceRef.get();
if (!source.exists) {
  const target = await targetRef.get();
  if (target.exists && target.data()?.id === 'ufuq-seven-stage-v1') {
    console.log('Already fixed: journeyTemplates/ufuq-seven-stage-v1 exists with the correct id.');
    process.exit(0);
  }
  throw new Error('Neither journeyTemplates/2023_v1 nor the corrected target exists');
}
const data = source.data();
if (data.id !== 'ufuq-seven-stage-v1' || data.cohortID !== '2023' ||
    !Array.isArray(data.stages) || data.stages.length === 0 || !data.publishedAt) {
  throw new Error('Source template is missing expected published template fields');
}

const target = await targetRef.get();
if (target.exists && target.data()?.id !== 'ufuq-seven-stage-v1') {
  throw new Error('Target document already exists with conflicting data');
}

console.log(`Project: ${projectId}`);
console.log('Source: journeyTemplates/2023_v1');
console.log('Target: journeyTemplates/ufuq-seven-stage-v1');
console.log(`Mode: ${apply ? 'APPLY' : 'DRY RUN'}`);

if (!apply) {
  console.log('No changes made. Add --apply to write.');
  process.exit(0);
}

await targetRef.set({ ...data, id: 'ufuq-seven-stage-v1' });
await sourceRef.delete();
console.log('Migration complete.');
