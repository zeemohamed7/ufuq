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
const demoCohortID = 'demo-cohort-alpha';
const demoCohortName = 'Development demo cohort Alpha';
const demoAcademicYear = '2026-2027';
const demoCohortReservationID =
  `demo-programme-alpha|${demoAcademicYear}|${demoCohortName.toLowerCase()}`;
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

const academicAccounts = [
  {email: 'student.alpha@ufuq.test', permittedRole: 'student'},
  {email: 'supervisor.alpha@ufuq.test', permittedRole: 'supervisor'}
];
const registryBatch = db.batch();
for (const academicAccount of academicAccounts) {
  let authUser;
  try {
    authUser = await auth.getUserByEmail(academicAccount.email);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    authUser = await auth.createUser({
      email: academicAccount.email,
      password: '123456',
      emailVerified: true
    });
  }
  const normalizedEmail = academicAccount.email.trim().toLowerCase();
  const displayName = typeof authUser.displayName === 'string' && authUser.displayName.trim()
    ? authUser.displayName.trim()
    : normalizedEmail;
  registryBatch.set(db.doc(`universityAccounts/${normalizedEmail}`), {
    id: authUser.uid,
    normalizedEmail,
    permittedRole: academicAccount.permittedRole,
    isEnabled: true,
    displayName
  });
}
await registryBatch.commit();

const accountRef = db.doc(`users/${coordinator.uid}`);
const accessRef = db.doc(`coordinatorAccess/${coordinator.uid}`);
const cohortRef = db.doc(`cohorts/${demoCohortID}`);
const reservationRef = db.doc(`cohortNameReservations/${demoCohortReservationID}`);
await db.runTransaction(async transaction => {
  const [accountSnapshot, accessSnapshot, cohortSnapshot] = await Promise.all([
    transaction.get(accountRef),
    transaction.get(accessRef),
    transaction.get(cohortRef)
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
    cohortIDs: [...new Set([
      ...(Array.isArray(access?.cohortIDs) ? access.cohortIDs : []),
      demoCohortID
    ])],
    programmeIDs: [...new Set([
      ...(Array.isArray(access?.programmeIDs) ? access.programmeIDs : []),
      ...programmes.map(programme => programme.id)
    ])],
    updatedAt: now
  }, {merge: true});
  transaction.set(cohortRef, {
    id: demoCohortID,
    programmeID: 'demo-programme-alpha',
    name: demoCohortName,
    academicYear: demoAcademicYear,
    isActive: true,
    createdBy: coordinator.uid,
    updatedBy: coordinator.uid,
    ...(cohortSnapshot.exists ? {} : {createdAt: now}),
    updatedAt: now
  }, {merge: true});
  transaction.set(reservationRef, {
    id: demoCohortReservationID,
    cohortID: demoCohortID,
    programmeID: 'demo-programme-alpha',
    academicYear: demoAcademicYear,
    normalizedName: demoCohortName.toLowerCase()
  });
});
console.log(`Seeded ${programmes.length} demo programmes, a demo cohort, coordinator access and ${academicAccounts.length} registry accounts in ${projectID}.`);
