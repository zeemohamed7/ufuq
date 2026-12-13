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
  const accountRef = db.doc(`users/${authUser.uid}`);
  const accountSnapshot = await accountRef.get();
  const account = accountSnapshot.data() ?? {};
  const isProvisioned = accountSnapshot.exists;
  const roles = isProvisioned ? account.roles : [];
  const accountStatus = isProvisioned ? account.status : 'unprovisioned';
  if (isProvisioned && (
    account.id !== authUser.uid ||
    typeof account.email !== 'string' ||
    account.email.trim().toLowerCase() !== normalizedEmail ||
    typeof account.status !== 'string' ||
    !Array.isArray(roles)
  )) {
    throw new Error(`Existing academic account ${authUser.uid} needs manual review before seeding.`);
  }
  const displayName = typeof account.displayName === 'string' && account.displayName.trim()
    ? account.displayName.trim()
    : normalizedEmail;
  registryBatch.set(db.doc(`academicAccountRegistry/${authUser.uid}`), {
    id: authUser.uid,
    normalizedEmail,
    permittedRole: academicAccount.permittedRole,
    isEnabled: true,
    eligibleCohortIDs: [demoCohortID]
  });
  registryBatch.set(db.doc(
    `academicAccountManagement/${demoCohortID}/accounts/${authUser.uid}`
  ), {
    id: authUser.uid,
    cohortID: demoCohortID,
    email: normalizedEmail,
    displayName,
    accountStatus,
    isProvisioned,
    roles,
    updatedAt: now
  });
  registryBatch.set(db.doc(
    `academicAccountLookup/${demoCohortID}/emails/${normalizedEmail}`
  ), {
    id: authUser.uid,
    cohortID: demoCohortID,
    normalizedEmail,
    permittedRole: academicAccount.permittedRole,
    isEnabled: true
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
