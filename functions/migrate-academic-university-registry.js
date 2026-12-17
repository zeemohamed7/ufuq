// One-time migration to email-keyed university registry records and onboarding projections.
// Dry-run is the default. Writes require: --project <id> --apply.
import { getAuth } from 'firebase-admin/auth';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { pathToFileURL } from 'node:url';

const academicRoles = new Set(['student', 'supervisor']);
const accountStatuses = new Set(['pending', 'active', 'suspended']);

export function normalizeEmail(value) {
  if (typeof value !== 'string') return null;
  const normalized = value.trim().toLowerCase();
  return normalized && normalized.includes('@') ? normalized : null;
}

function nonEmptyString(value) {
  return typeof value === 'string' && value.trim().length > 0;
}

export function buildUniversityAccount({uid, source, displayName}) {
  const email = normalizeEmail(source?.normalizedEmail ?? source?.email);
  if (!nonEmptyString(uid) || source?.id !== uid || !email ||
      !academicRoles.has(source.permittedRole) || typeof source.isEnabled !== 'boolean') {
    throw new Error('malformed legacy registry record');
  }
  const name = nonEmptyString(displayName) ? displayName.trim() : email;
  if (name.length > 120) throw new Error('display name exceeds 120 characters');
  return {
    id: uid,
    normalizedEmail: email,
    permittedRole: source.permittedRole,
    isEnabled: source.isEnabled,
    displayName: name
  };
}

export function buildManagementProjection({uid, cohortID, registry, user}) {
  if (!nonEmptyString(uid) || !nonEmptyString(cohortID) ||
      !registry || registry.id !== uid || !normalizeEmail(registry.normalizedEmail)) {
    throw new Error('malformed management projection source');
  }
  if (user && (
    user.id !== uid ||
    normalizeEmail(user.email) !== registry.normalizedEmail ||
    !accountStatuses.has(user.status) ||
    !Array.isArray(user.roles) || !user.roles.every(role => typeof role === 'string')
  )) {
    throw new Error('user account does not match the university registry');
  }
  const displayName = nonEmptyString(user?.displayName) ? user.displayName : registry.displayName;
  if (!nonEmptyString(displayName) || displayName.length > 120) throw new Error('invalid account display name');
  return {
    id: uid,
    cohortID,
    email: registry.normalizedEmail,
    displayName,
    accountStatus: user?.status ?? 'unprovisioned',
    isProvisioned: Boolean(user),
    role: registry.permittedRole
  };
}

function matchesProjection(existing, desired) {
  return existing && Object.entries(desired).every(([key, value]) => existing[key] === value) &&
    Object.keys(existing).every(key => key in desired || key === 'updatedAt');
}

function matchesRegistry(existing, desired) {
  return existing && Object.entries(desired).every(([key, value]) => existing[key] === value) &&
    Object.keys(existing).every(key => key in desired);
}

function parseArguments(args) {
  const projectIndex = args.indexOf('--project');
  const projectID = projectIndex >= 0 ? args[projectIndex + 1] : null;
  const apply = args.includes('--apply');
  if (!projectID || args.some((arg, index) =>
    !['--project', '--apply'].includes(arg) && index !== projectIndex + 1)) {
    throw new Error('Usage: node functions/migrate-academic-university-registry.js --project PROJECT_ID [--apply]');
  }
  return {projectID, apply};
}

export async function runMigration({projectID, apply = false, db: providedDB, auth: providedAuth} = {}) {
  if (!projectID) throw new Error('projectID is required');
  if (!providedDB || !providedAuth) initializeApp({projectId: projectID, credential: applicationDefault()});
  const db = providedDB ?? getFirestore();
  const auth = providedAuth ?? getAuth();
  const [legacyRegistry, existingRegistry, managementDocs, syncDocs] = await Promise.all([
    db.collection('academicAccountRegistry').get(),
    db.collection('universityAccounts').get(),
    db.collectionGroup('accounts').get(),
    db.collection('academicDirectorySync').get()
  ]);
  const oldManagement = managementDocs.docs.filter(document =>
    document.ref.path.startsWith('academicAccountManagement/'));
  const managementNames = new Map();
  for (const document of oldManagement) {
    const data = document.data();
    if (nonEmptyString(data.id) && nonEmptyString(data.displayName) &&
        !managementNames.has(data.id)) {
      managementNames.set(data.id, data.displayName);
    }
  }

  const plannedRegistry = new Map();
  const registryByUID = new Map();
  for (const document of existingRegistry.docs) {
    const account = buildUniversityAccount({
      uid: document.data().id,
      source: document.data(),
      displayName: document.data().displayName
    });
    if (document.id !== account.normalizedEmail) {
      throw new Error('existing university registry document is not keyed by normalized email');
    }
    if (registryByUID.has(account.id) && registryByUID.get(account.id).normalizedEmail !== account.normalizedEmail) {
      throw new Error('conflicting university registry identity');
    }
    registryByUID.set(account.id, account);
    plannedRegistry.set(document.ref.path, {
      account,
      skip: matchesRegistry(document.data(), account)
    });
  }

  const userCache = new Map();
  const getUser = async uid => {
    if (!userCache.has(uid)) userCache.set(uid, await db.doc(`users/${uid}`).get());
    return userCache.get(uid);
  };

  for (const document of legacyRegistry.docs) {
    const uid = document.id;
    const source = document.data();
    const email = normalizeEmail(source.normalizedEmail ?? source.email);
    if (!email || source.id !== uid) throw new Error(`malformed legacy registry record ${uid}`);
    const userSnapshot = await getUser(uid);
    const user = userSnapshot.exists ? userSnapshot.data() : undefined;
    const authUser = await auth.getUser(uid);
    if (normalizeEmail(authUser.email) !== email) {
      throw new Error(`Auth email mismatch for legacy registry record ${uid}`);
    }
    const account = buildUniversityAccount({
      uid,
      source,
      // The registry name and a user's chosen display name can legitimately differ.
      displayName: registryByUID.get(uid)?.displayName ?? user?.displayName ?? source.displayName ?? managementNames.get(uid)
    });
    const existing = registryByUID.get(uid);
    if (existing && JSON.stringify(existing) !== JSON.stringify(account)) {
      throw new Error(`conflicting registry records for ${uid}`);
    }
    const sameEmail = plannedRegistry.get(`universityAccounts/${email}`);
    if (sameEmail && JSON.stringify(sameEmail.account) !== JSON.stringify(account)) {
      throw new Error(`duplicate or conflicting registry email for ${uid}`);
    }
    registryByUID.set(uid, account);
    const existingDocument = existingRegistry.docs.find(item => item.id === email);
    plannedRegistry.set(`universityAccounts/${email}`, {
      account,
      skip: existingDocument ? matchesRegistry(existingDocument.data(), account) : false
    });
  }

  const pairs = new Map();
  const syncedUIDs = new Set();
  for (const document of oldManagement) {
    const path = document.ref.path.split('/');
    if (path.length !== 4 || path[0] !== 'academicAccountManagement' || path[2] !== 'accounts') {
      continue;
    }
    pairs.set(`${path[1]}/${path[3]}`, {cohortID: path[1], uid: path[3], existing: document});
  }
  for (const document of syncDocs.docs) {
    const data = document.data();
    if (data.id !== document.id || !Array.isArray(data.cohortIDs) ||
        !data.cohortIDs.every(nonEmptyString)) {
      throw new Error(`malformed directory sync record ${document.id}`);
    }
    syncedUIDs.add(document.id);
    for (const cohortID of new Set(data.cohortIDs)) {
      const key = `${cohortID}/${document.id}`;
      if (!pairs.has(key)) pairs.set(key, {cohortID, uid: document.id});
    }
  }

  const plannedManagement = [];
  for (const pair of pairs.values()) {
    const registry = registryByUID.get(pair.uid);
    if (!registry) throw new Error(`missing university registry entry for existing academic account ${pair.uid}`);
    const userSnapshot = await getUser(pair.uid);
    const user = userSnapshot.exists ? userSnapshot.data() : undefined;
    if (syncedUIDs.has(pair.uid) && !user) {
      throw new Error(`directory sync record has no account document for ${pair.uid}`);
    }
    const projection = buildManagementProjection({...pair, registry, user});
    if (pair.existing) {
      const existing = pair.existing.data();
      if (existing.id !== pair.uid || existing.cohortID !== pair.cohortID ||
          normalizeEmail(existing.email) !== registry.normalizedEmail ||
          existing.isProvisioned !== Boolean(user) ||
          existing.accountStatus !== (user?.status ?? 'unprovisioned')) {
        throw new Error(`conflicting account management record for ${pair.uid}`);
      }
    }
    plannedManagement.push({
      path: `academicAccountManagement/${pair.cohortID}/accounts/${pair.uid}`,
      projection,
      skip: matchesProjection(pair.existing?.data(), projection)
    });
  }

  const registryWrites = [...plannedRegistry.entries()]
    .filter(([, value]) => !value.skip);
  const managementWrites = plannedManagement.filter(item => !item.skip);
  const summary = {
    mode: apply ? 'apply' : 'dry-run',
    legacyRegistryRecords: legacyRegistry.size,
    universityRegistryWrites: registryWrites.length,
    existingProjections: pairs.size,
    managementProjectionWrites: managementWrites.length
  };
  if (apply) {
    const writes = [
      ...registryWrites.map(([path, value]) => ({path, data: value.account})),
      ...managementWrites.map(item => ({
        path: item.path,
        data: {...item.projection, updatedAt: FieldValue.serverTimestamp()}
      }))
    ];
    for (let index = 0; index < writes.length; index += 400) {
      const batch = db.batch();
      for (const write of writes.slice(index, index + 400)) {
        batch.set(db.doc(write.path), write.data);
      }
      await batch.commit();
    }
    summary.applied = writes.length;
  }
  return summary;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  try {
    const {projectID, apply} = parseArguments(process.argv.slice(2));
    console.log(JSON.stringify(await runMigration({projectID, apply}), null, 2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
