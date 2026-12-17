// Read-only unless --apply is supplied. Never deletes or replaces an index.
import { readFile } from 'node:fs/promises';
import { v1 } from 'firebase-admin/firestore';

const args = process.argv.slice(2);
const projectId = args[1];
if (args[0] !== '--project' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId)
    || !(args.length === 2 || (args.length === 3 && args[2] === '--apply'))) {
  console.error('Usage: node functions/check-project-indexes.js --project PROJECT_ID [--apply]');
  process.exit(1);
}
if (process.env.FIRESTORE_EMULATOR_HOST) {
  console.error('This command checks hosted indexes. Unset FIRESTORE_EMULATOR_HOST first.');
  process.exit(1);
}

const apply = args[2] === '--apply';
const parent = `projects/${projectId}/databases/(default)/collectionGroups/projects`;
const { indexes } = JSON.parse(await readFile(new URL('../firestore.indexes.json', import.meta.url), 'utf8'));
const fields = ['studentIDs', 'supervisorIDs'];
function matches(index, member) {
  const parts = index.fields.filter(f => f.fieldPath !== '__name__');
  return index.queryScope === 'COLLECTION' && parts.length === 2
    && parts.some(f => f.fieldPath === member && f.arrayConfig === 'CONTAINS')
    && parts.some(f => f.fieldPath === 'cohortID' && f.order === 'ASCENDING');
}

const client = new v1.FirestoreAdminClient({ projectId });
try {
  console.log(projectId, '(default)', apply ? 'APPLY' : 'DRY RUN');
  const [existing] = await client.listIndexes({ parent });
  for (const member of fields) {
    const label = `projects: ${member} ARRAY_CONTAINS + cohortID ASCENDING`;
    const spec = indexes.find(i => i.collectionGroup === 'projects' && matches(i, member));
    if (!spec) throw new Error('Missing local definition');
    const found = existing.find(i => matches(i, member));
    if (found) {
      console.log(found.state, label);
      if (found.state === 'NEEDS_REPAIR') process.exitCode = 1;
      continue;
    }
    if (!apply) {
      console.log('Would create:', label);
      continue;
    }
    try {
      await client.createIndex({ parent, index: { queryScope: spec.queryScope, fields: spec.fields } });
      console.log('Creation requested:', label);
    } catch (error) {
      if (error.code !== 6) throw error;
      console.log('Already exists:', label);
    }
  }
} catch (error) {
  console.error('Index check or creation failed:', error.code ?? error.name,
    'Check the local index definitions, Application Default Credentials and project index permissions.');
  process.exitCode = 1;
} finally {
  await client.close();
}
