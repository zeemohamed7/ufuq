import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {FieldValue, getFirestore} from 'firebase-admin/firestore';

const projectID = process.env.GCLOUD_PROJECT;
if (projectID !== 'demo-ufuq' || !process.env.FIRESTORE_EMULATOR_HOST ||
    !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error('Demo catalogue seeding requires the demo-ufuq Auth and Firestore emulators.');
}

initializeApp({projectId: projectID});
const auth = getAuth();
const db = getFirestore();
const now = FieldValue.serverTimestamp();
const programmes = [
  {id: 'demo-programme-alpha', name: 'Development demo programme Alpha'},
  {id: 'demo-programme-beta', name: 'Development demo programme Beta'}
];
const batch = db.batch();
for (const programme of programmes) {
  batch.set(db.doc(`programmes/${programme.id}`), {
    ...programme,
    isActive: true,
    isDemonstration: true,
    createdAt: now,
    updatedAt: now
  });
}
await batch.commit();

const coordinatorEmail = 'coordinator@ufuq.test';
let coordinator;
try {
  coordinator = await auth.getUserByEmail(coordinatorEmail);
} catch (error) {
  if (error.code !== 'auth/user-not-found') throw error;
  coordinator = await auth.createUser({
    email: coordinatorEmail,
    password: '123456',
    emailVerified: true
  });
}

const accountRef = db.doc(`users/${coordinator.uid}`);
const accessRef = db.doc(`coordinatorAccess/${coordinator.uid}`);
await db.runTransaction(async transaction => {
  const [accountSnapshot, accessSnapshot] = await Promise.all([
    transaction.get(accountRef),
    transaction.get(accessRef)
  ]);
  const account = accountSnapshot.data();
  const access = accessSnapshot.data();
  const roles = Array.isArray(account?.roles)
    ? account.roles.filter(role => typeof role === 'string')
    : [];
  transaction.set(accountRef, {
    id: coordinator.uid,
    email: coordinatorEmail,
    roles: [...new Set([...roles, 'coordinator'])],
    status: 'active',
    ...(accountSnapshot.exists ? {} : {createdAt: now}),
    updatedAt: now
  }, {merge: true});
  transaction.set(accessRef, {
    cohortIDs: Array.isArray(access?.cohortIDs) ? access.cohortIDs : [],
    programmeIDs: [...new Set([
      ...(Array.isArray(access?.programmeIDs) ? access.programmeIDs : []),
      ...programmes.map(programme => programme.id)
    ])],
    updatedAt: now
  }, {merge: true});
});
console.log(`Seeded ${programmes.length} demo programmes and coordinator access in ${projectID}.`);
