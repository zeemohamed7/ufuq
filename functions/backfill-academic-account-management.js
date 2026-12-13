// One-time Admin SDK migration for academicAccountManagement projections.
// Dry-run is the default. Writes require: --project <id> --apply.
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { pathToFileURL } from 'node:url';

export function normalizeEmail(value) {
  if (typeof value !== 'string') return null;
  const normalized = value.trim().toLowerCase();
  return normalized && normalized.includes('@') ? normalized : null;
}

function nonEmptyString(value) {
  return typeof value === 'string' && value.trim().length > 0;
}

function validRoles(value) {
  return Array.isArray(value) && value.every(role =>
    typeof role === 'string' && ['student', 'supervisor'].includes(role));
}

export function buildProjection({ uid, cohortID, registry, user }) {
  if (!nonEmptyString(uid) || !nonEmptyString(cohortID)) {
    throw new Error('invalid UID or cohort ID');
  }
  const registryEmail = registry ? normalizeEmail(registry.normalizedEmail ?? registry.email) : null;
  if (registry && (!registryEmail || registry.id !== uid || !Array.isArray(registry.eligibleCohortIDs) ||
      !registry.eligibleCohortIDs.includes(cohortID))) {
    throw new Error('malformed registry record');
  }
  if (!user) {
    if (!registryEmail) throw new Error('missing user and registry email');
    return {
      id: uid, cohortID, email: registryEmail, displayName: registryEmail,
      accountStatus: 'unprovisioned', isProvisioned: false, roles: []
    };
  }
  if (user.id !== uid || !normalizeEmail(user.email) ||
      !['pending', 'active', 'suspended'].includes(user.status) || !validRoles(user.roles)) {
    throw new Error('malformed user record');
  }
  const userEmail = normalizeEmail(user.email);
  if (registryEmail && userEmail !== registryEmail) throw new Error('user and registry email mismatch');
  return {
    id: uid, cohortID, email: userEmail,
    displayName: nonEmptyString(user.displayName) ? user.displayName.trim() : userEmail,
    accountStatus: user.status, isProvisioned: true, roles: [...user.roles]
  };
}

export function collectPairs(registryDocs, syncDocs) {
  const pairs = new Map();
  const add = (uid, cohortID, registry) => {
    if (!nonEmptyString(uid) || !nonEmptyString(cohortID)) throw new Error('malformed source pair');
    const key = `${cohortID}/${uid}`;
    const current = pairs.get(key);
    if (current && current.uid !== uid) throw new Error('conflicting source pair');
    pairs.set(key, { uid, cohortID, registry });
  };
  for (const doc of registryDocs) {
    const data = doc.data();
    if (data.id !== doc.id || !Array.isArray(data.eligibleCohortIDs) ||
        !data.eligibleCohortIDs.every(nonEmptyString)) throw new Error(`malformed registry source ${doc.id}`);
    for (const cohortID of new Set(data.eligibleCohortIDs)) add(doc.id, cohortID, data);
  }
  for (const doc of syncDocs) {
    const data = doc.data();
    if (data.id !== doc.id || !Array.isArray(data.cohortIDs) ||
        !data.cohortIDs.every(nonEmptyString)) throw new Error(`malformed directory sync source ${doc.id}`);
    for (const cohortID of new Set(data.cohortIDs)) add(doc.id, cohortID, undefined);
  }
  return [...pairs.values()].sort((a, b) => `${a.cohortID}/${a.uid}`.localeCompare(`${b.cohortID}/${b.uid}`));
}

export function projectionMatches(existing, desired) {
  if (!existing) return false;
  const keys = Object.keys(desired);
  return keys.every(key => JSON.stringify(existing[key]) === JSON.stringify(desired[key])) &&
    Object.keys(existing).every(key => keys.includes(key) || key === 'updatedAt');
}

function usage() {
  throw new Error('Usage: node functions/backfill-academic-account-management.js --project PROJECT_ID [--apply]');
}

export async function runBackfill({ projectID, apply = false, db: providedDB } = {}) {
  if (!projectID) usage();
  if (!providedDB) initializeApp({ projectId: projectID, credential: applicationDefault() });
  const db = providedDB ?? getFirestore();
  const [registrySnapshot, syncSnapshot] = await Promise.all([
    db.collection('academicAccountRegistry').get(), db.collection('academicDirectorySync').get()
  ]);
  const pairs = collectPairs(registrySnapshot.docs, syncSnapshot.docs);
  const userCache = new Map();
  const errors = [];
  const plans = [];
  for (const pair of pairs) {
    const path = `academicAccountManagement/${pair.cohortID}/accounts/${pair.uid}`;
    try {
      if (!userCache.has(pair.uid)) userCache.set(pair.uid, await db.doc(`users/${pair.uid}`).get());
      const userSnapshot = userCache.get(pair.uid);
      const registry = pair.registry ?? (await db.doc(`academicAccountRegistry/${pair.uid}`).get()).data();
      const projection = buildProjection({uid: pair.uid, cohortID: pair.cohortID, registry,
        user: userSnapshot.exists ? userSnapshot.data() : undefined});
      const existing = await db.doc(path).get();
      if (existing.exists && !projectionMatches(existing.data(), projection)) throw new Error('conflicting existing projection');
      plans.push({ path, projection, skip: existing.exists });
    } catch (error) {
      errors.push({ path, reason: error.message });
    }
  }
  const summary = {mode: apply ? 'apply' : 'dry-run', totalPairs: pairs.length,
    plannedWrites: plans.filter(plan => !plan.skip).length,
    alreadyCorrect: plans.filter(plan => plan.skip).length, errors: errors.length,
    paths: plans.map(plan => plan.path), errorPaths: errors.map(error => error.path)};
  if (errors.length) {
    for (const error of errors) console.error(`ERROR ${error.path}: ${error.reason}`);
    throw new Error(`Backfill stopped with ${errors.length} review error(s).`);
  }
  if (apply) {
    const writes = plans.filter(plan => !plan.skip);
    for (let index = 0; index < writes.length; index += 400) {
      const batch = db.batch();
      for (const plan of writes.slice(index, index + 400)) {
        batch.set(db.doc(plan.path), {...plan.projection, updatedAt: FieldValue.serverTimestamp()});
      }
      await batch.commit();
    }
    summary.applied = writes.length;
  }
  return summary;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  try {
    const args = process.argv.slice(2);
    const projectIndex = args.indexOf('--project');
    const projectID = projectIndex >= 0 ? args[projectIndex + 1] : null;
    const apply = args.includes('--apply');
    if (!projectID || args.some((arg, index) =>
      !['--project', '--apply'].includes(arg) && index !== projectIndex + 1)) usage();
    console.log(JSON.stringify({...(await runBackfill({projectID, apply}))}, null, 2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
