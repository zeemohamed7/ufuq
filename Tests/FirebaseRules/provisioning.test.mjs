import {randomBytes, randomUUID} from 'node:crypto';
import {createRequire} from 'node:module';
import {before, after, test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment} from '@firebase/rules-unit-testing';
import {doc, getDoc, setDoc} from 'firebase/firestore';

const require = createRequire(new URL('../../functions/package.json', import.meta.url));
const {initializeApp, deleteApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const projectID = 'demo-ufuq';
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const authBaseURL = `http://${authHost}/identitytoolkit.googleapis.com/v1`;
const functionsBaseURL = 'http://127.0.0.1:5001/demo-ufuq/us-central1';
let env;
let adminApp;
let adminAuth;
let coordinator;
let cohortID;

async function authRequest(path, body) {
  const response = await fetch(`${authBaseURL}/${path}?key=fake-api-key`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(body)
  });
  const result = await response.json();
  assert.equal(response.ok, true, JSON.stringify(result));
  return result;
}

async function createAuthUser(email) {
  return authRequest('accounts:signUp', {
    email,
    password: randomBytes(24).toString('base64url'),
    returnSecureToken: true
  });
}

async function callFunction(name, token, data) {
  const response = await fetch(`${functionsBaseURL}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? {Authorization: `Bearer ${token}`} : {})
    },
    body: JSON.stringify({data})
  });
  return {response, body: await response.json()};
}

async function seedAccount(uid, email, roles, access = null) {
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    await setDoc(doc(db, `users/${uid}`), {
      id: uid,
      email,
      roles,
      status: 'active'
    });
    if (access) await setDoc(doc(db, `coordinatorAccess/${uid}`), access);
  });
}

async function privilegedRead(path) {
  let snapshot;
  await env.withSecurityRulesDisabled(async context => {
    snapshot = await getDoc(doc(context.firestore(), path));
  });
  return snapshot;
}

before(async () => {
  assert.ok(authHost, 'Auth emulator must be running');
  const [host, port] = process.env.FIRESTORE_EMULATOR_HOST.split(':');
  env = await initializeTestEnvironment({
    projectId: projectID,
    firestore: {host, port: Number(port)}
  });
  adminApp = initializeApp({projectId: projectID}, `provisioning-test-${randomUUID()}`);
  adminAuth = getAuth(adminApp);

  coordinator = await authRequest('accounts:signInWithPassword', {
    email: 'coordinator@ufuq.test',
    password: '123456',
    returnSecureToken: true
  });
  const coordinatorAccount = (await privilegedRead(`users/${coordinator.localId}`)).data();
  assert.deepEqual(coordinatorAccount.roles, ['coordinator']);
  const coordinatorAccess = (
    await privilegedRead(`coordinatorAccess/${coordinator.localId}`)
  ).data();
  assert.deepEqual(
    new Set(coordinatorAccess.programmeIDs),
    new Set(['demo-programme-alpha', 'demo-programme-beta'])
  );
});

after(async () => {
  await env?.cleanup();
  if (adminApp) await deleteApp(adminApp);
});

test('cohort creation is scoped, transactional and idempotent', async () => {
  const requestID = randomUUID();
  const input = {
    requestID,
    programmeID: 'demo-programme-alpha',
    name: 'Development test cohort',
    academicYear: '2099-2100'
  };
  const first = await callFunction('createCohort', coordinator.idToken, input);
  assert.equal(first.response.ok, true, JSON.stringify(first.body));
  assert.equal(first.body.result.status, 'created');
  cohortID = first.body.result.cohortID;

  const replay = await callFunction('createCohort', coordinator.idToken, input);
  assert.equal(replay.response.ok, true, JSON.stringify(replay.body));
  assert.deepEqual(replay.body.result, {cohortID, status: 'already_created'});

  const updateInput = {
    requestID: randomUUID(),
    cohortID,
    name: 'Updated development cohort',
    academicYear: '2100-2101',
    isActive: true
  };
  const update = await callFunction('updateCohort', coordinator.idToken, updateInput);
  assert.equal(update.response.ok, true, JSON.stringify(update.body));
  assert.equal(update.body.result.status, 'updated');
  const updateReplay = await callFunction('updateCohort', coordinator.idToken, updateInput);
  assert.equal(updateReplay.response.ok, true, JSON.stringify(updateReplay.body));
  assert.equal(updateReplay.body.result.status, 'already_updated');

  const cohortSnapshot = await privilegedRead(`cohorts/${cohortID}`);
  assert.equal(cohortSnapshot.data().programmeID, input.programmeID);
  assert.equal(cohortSnapshot.data().name, updateInput.name);
  assert.equal(cohortSnapshot.data().academicYear, updateInput.academicYear);
  const accessSnapshot = await privilegedRead(`coordinatorAccess/${coordinator.localId}`);
  assert.ok(accessSnapshot.data().cohortIDs.includes(cohortID));

  const mismatchedReplay = await callFunction('createCohort', coordinator.idToken, {
    ...input,
    name: 'Changed cohort name'
  });
  assert.equal(mismatchedReplay.response.ok, false);

  const unauthorizedEmail = `unauthorized-coordinator-${randomUUID()}@example.test`;
  const unauthorizedCoordinator = await createAuthUser(unauthorizedEmail);
  await seedAccount(unauthorizedCoordinator.localId, unauthorizedEmail, ['coordinator'], {
    cohortIDs: [],
    programmeIDs: []
  });
  const unauthorized = await callFunction('createCohort', unauthorizedCoordinator.idToken, {
    ...input,
    requestID: randomUUID(),
    programmeID: 'demo-programme-beta'
  });
  assert.equal(unauthorized.response.ok, false);
  assert.equal(unauthorized.body.error.status, 'PERMISSION_DENIED');

  const unauthorizedUpdate = await callFunction('updateCohort', coordinator.idToken, {
    ...updateInput,
    requestID: randomUUID(),
    cohortID: 'unauthorized-cohort'
  });
  assert.equal(unauthorizedUpdate.response.ok, false);
  assert.equal(unauthorizedUpdate.body.error.status, 'PERMISSION_DENIED');
});

test('bulk provisioning creates protected student and supervisor records without returning passwords', async () => {
  const studentEmail = `student-${randomUUID()}@example.test`;
  const studentRequestID = randomUUID();
  const studentInput = {
    requestID: studentRequestID,
    role: 'student',
    cohortID,
    emails: [studentEmail, 'invalid-address', studentEmail.toUpperCase()]
  };
  const studentResponse = await callFunction(
    'provisionAcademicAccounts', coordinator.idToken, studentInput
  );
  assert.equal(studentResponse.response.ok, true, JSON.stringify(studentResponse.body));
  const studentResults = studentResponse.body.result.results;
  assert.deepEqual(studentResults.map(result => result.status), ['created', 'failed', 'failed']);
  assert.equal(studentResults[1].errorCode, 'invalid_email');
  assert.equal(studentResults[2].errorCode, 'duplicate_email');
  assert.equal(JSON.stringify(studentResponse.body).toLowerCase().includes('password'), false);

  const studentAuth = await adminAuth.getUserByEmail(studentEmail);
  assert.equal(studentAuth.emailVerified, true);
  assert.equal(studentAuth.disabled, false);
  const studentSignIn = await authRequest('accounts:signInWithPassword', {
    email: studentEmail,
    password: '123456',
    returnSecureToken: true
  });
  assert.equal(studentSignIn.localId, studentAuth.uid);

  const studentUID = studentAuth.uid;
  const studentAccount = (await privilegedRead(`users/${studentUID}`)).data();
  assert.deepEqual(studentAccount.roles, ['student']);
  assert.equal(Object.hasOwn(studentAccount, 'displayName'), false);
  const studentProfile = (await privilegedRead(`studentProfiles/${studentUID}`)).data();
  assert.equal(Object.hasOwn(studentProfile, 'studentNumber'), false);
  assert.equal(studentProfile.programmeID, 'demo-programme-alpha');
  assert.equal(studentProfile.cohortID, cohortID);
  const enrollment = (await privilegedRead(`studentEnrollments/${studentUID}_${cohortID}`)).data();
  assert.equal(enrollment.status, 'active');

  const replay = await callFunction('provisionAcademicAccounts', coordinator.idToken, studentInput);
  assert.equal(replay.response.ok, true, JSON.stringify(replay.body));
  assert.equal(replay.body.result.results[0].status, 'already_provisioned');
  assert.equal((await privilegedRead(`users/${studentUID}`)).data().roles.length, 1);

  const supervisorEmail = `supervisor-${randomUUID()}@example.test`;
  const supervisorResponse = await callFunction('provisionAcademicAccounts', coordinator.idToken, {
    requestID: randomUUID(),
    role: 'supervisor',
    cohortID,
    emails: [supervisorEmail]
  });
  assert.equal(supervisorResponse.response.ok, true, JSON.stringify(supervisorResponse.body));
  assert.equal(supervisorResponse.body.result.results[0].status, 'created');
  const supervisorAuth = await adminAuth.getUserByEmail(supervisorEmail);
  assert.ok(supervisorAuth);
  const supervisorSignIn = await authRequest('accounts:signInWithPassword', {
    email: supervisorEmail,
    password: '123456',
    returnSecureToken: true
  });
  assert.equal(supervisorSignIn.localId, supervisorAuth.uid);
  const participation = (await privilegedRead(
    `supervisorParticipations/${supervisorAuth.uid}_${cohortID}`
  )).data();
  assert.equal(participation.supervisorID, supervisorAuth.uid);
  assert.equal(participation.status, 'active');
});

test('existing Auth credentials remain unchanged and unauthorized users cannot provision', async () => {
  const existingEmail = `existing-${randomUUID()}@example.test`;
  const existingPassword = randomBytes(24).toString('base64url');
  const existingAuth = await authRequest('accounts:signUp', {
    email: existingEmail,
    password: existingPassword,
    returnSecureToken: true
  });
  const provisioned = await callFunction('provisionAcademicAccounts', coordinator.idToken, {
    requestID: randomUUID(),
    role: 'supervisor',
    cohortID,
    emails: [existingEmail]
  });
  assert.equal(provisioned.response.ok, true, JSON.stringify(provisioned.body));
  assert.equal(provisioned.body.result.results[0].status, 'linked_existing_auth');

  const signIn = await authRequest('accounts:signInWithPassword', {
    email: existingEmail,
    password: existingPassword,
    returnSecureToken: true
  });
  assert.equal(signIn.localId, existingAuth.localId);
  const userRecord = (await privilegedRead(`users/${existingAuth.localId}`)).data();
  assert.deepEqual(userRecord.roles, ['supervisor']);

  const studentEmail = `ordinary-student-${randomUUID()}@example.test`;
  const studentAuth = await createAuthUser(studentEmail);
  await seedAccount(studentAuth.localId, studentEmail, ['student']);
  const denied = await callFunction('createCohort', studentAuth.idToken, {
    requestID: randomUUID(),
    programmeID: 'demo-programme-alpha',
    name: 'Unauthorized cohort',
    academicYear: '2099-2100'
  });
  assert.equal(denied.response.ok, false);
  assert.equal(denied.body.error.status, 'PERMISSION_DENIED');
});
