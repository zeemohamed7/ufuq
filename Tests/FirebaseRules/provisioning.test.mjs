import {readFile} from 'node:fs/promises';
import {randomUUID} from 'node:crypto';
import {after, before, test} from 'node:test';
import assert from 'node:assert/strict';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment
} from '@firebase/rules-unit-testing';
import {
  collection,
  doc,
  getDoc,
  getDocs,
  limit,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where
} from 'firebase/firestore';

const projectID = 'demo-ufuq';
const fixture = randomUUID().replaceAll('-', '');
const coordinatorID = `coordinator-${fixture}`;
const outsideCoordinatorID = `outside-${fixture}`;
const studentUID = `student-${fixture}`;
const supervisorUID = `supervisor-${fixture}`;
const missingUID = `missing-${fixture}`;
const programmeID = `programme-${fixture}`;
const cohortID = `cohort-${fixture}`;
const outsideCohortID = `outside-cohort-${fixture}`;
const studentEmail = `student-${fixture}@university.test`;
const supervisorEmail = `supervisor-${fixture}@university.test`;
let env;

const dbFor = uid => env.authenticatedContext(uid).firestore();
const ref = (db, path) => doc(db, path);
const coordinatorDB = () => dbFor(coordinatorID);

async function seed(records) {
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    for (const [path, data] of Object.entries(records)) {
      await setDoc(ref(db, path), data);
    }
  });
}

async function privilegedRead(path) {
  let snapshot;
  await env.withSecurityRulesDisabled(async context => {
    snapshot = await getDoc(ref(context.firestore(), path));
  });
  return snapshot;
}

before(async () => {
  const endpoint = process.env.FIRESTORE_EMULATOR_HOST;
  assert.ok(endpoint, 'Run through npm test to use the local Firestore emulator');
  const [host, port] = endpoint.split(':');
  assert.ok(['127.0.0.1', 'localhost'].includes(host));
  env = await initializeTestEnvironment({
    projectId: projectID,
    firestore: {
      host,
      port: Number(port),
      rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8')
    }
  });

  await seed({
    [`users/${coordinatorID}`]: {
      id: coordinatorID,
      email: `coordinator-${fixture}@university.test`,
      roles: ['coordinator'],
      status: 'active'
    },
    [`coordinatorAccess/${coordinatorID}`]: {
      id: coordinatorID,
      cohortIDs: [cohortID],
      programmeIDs: [programmeID]
    },
    [`users/${outsideCoordinatorID}`]: {
      id: outsideCoordinatorID,
      roles: ['coordinator'],
      status: 'active'
    },
    [`coordinatorAccess/${outsideCoordinatorID}`]: {
      id: outsideCoordinatorID,
      cohortIDs: [],
      programmeIDs: []
    },
    [`programmes/${programmeID}`]: {
      id: programmeID,
      name: 'Registry rules test programme',
      isActive: true
    },
    [`cohorts/${cohortID}`]: {
      id: cohortID,
      programmeID,
      name: 'Registry rules test cohort',
      academicYear: '2099-2100',
      isActive: true,
      createdBy: coordinatorID,
      updatedBy: coordinatorID,
      createdAt: Timestamp.fromMillis(1700000000000),
      updatedAt: Timestamp.fromMillis(1700000000000)
    },
    [`cohorts/${outsideCohortID}`]: {
      id: outsideCohortID,
      programmeID,
      name: 'Out of scope cohort',
      academicYear: '2099-2100',
      isActive: true,
      createdBy: outsideCoordinatorID,
      updatedBy: outsideCoordinatorID,
      createdAt: Timestamp.fromMillis(1700000000000),
      updatedAt: Timestamp.fromMillis(1700000000000)
    },
    [`academicAccountRegistry/${studentUID}`]: {
      id: studentUID,
      normalizedEmail: studentEmail,
      permittedRole: 'student',
      isEnabled: true
    },
    [`academicAccountRegistry/${supervisorUID}`]: {
      id: supervisorUID,
      normalizedEmail: supervisorEmail,
      permittedRole: 'supervisor',
      isEnabled: true
    }
  });
});

after(async () => {
  await env?.cleanup();
});

async function grantAcademicAccess(uid, email, requestedRole, requestedCohortID = cohortID) {
  const db = coordinatorDB();
  const programmePath = `programmes/${programmeID}`;
  const relationshipCollection = requestedRole === 'student'
    ? 'studentEnrollments'
    : 'supervisorParticipations';
  const relationshipID = `${uid}_${requestedCohortID}`;
  const operationPath = `academicAccessGrantOperations/${relationshipID}`;
  const accountRef = ref(db, `users/${uid}`);
  const profileRef = ref(db, `studentProfiles/${uid}`);
  const relationshipRef = ref(db, `${relationshipCollection}/${relationshipID}`);
  const operationRef = ref(db, operationPath);

  return runTransaction(db, async transaction => {
    const [
      accountSnapshot,
      registrySnapshot,
      cohortSnapshot,
      programmeSnapshot,
      profileSnapshot,
      relationshipSnapshot,
      operationSnapshot
    ] = await Promise.all([
      transaction.get(accountRef),
      transaction.get(ref(db, `academicAccountRegistry/${uid}`)),
      transaction.get(ref(db, `cohorts/${requestedCohortID}`)),
      transaction.get(ref(db, programmePath)),
      transaction.get(profileRef),
      transaction.get(relationshipRef),
      transaction.get(operationRef)
    ]);

    if (operationSnapshot.exists()) return 'already_active';
    const cohort = cohortSnapshot.data();
    const programme = programmeSnapshot.data();
    const timestamp = serverTimestamp();
    const account = accountSnapshot.data();
    const roles = account?.roles ?? [];
    if (!accountSnapshot.exists()) {
      transaction.set(accountRef, {
        id: uid,
        email,
        roles: [requestedRole],
        status: 'active',
        academicProvisioningOperationID: relationshipID,
        createdAt: timestamp,
        updatedAt: timestamp
      });
    } else if (!roles.includes(requestedRole)) {
      transaction.update(accountRef, {
        roles: [...roles, requestedRole],
        academicProvisioningOperationID: relationshipID,
        updatedAt: timestamp
      });
    }

    if (requestedRole === 'student') {
      if (!profileSnapshot.exists()) {
        transaction.set(profileRef, {
          id: uid,
          programme: programme.name,
          programmeID,
          cohortID: requestedCohortID,
          contactEmail: email,
          introduction: '',
          interests: [],
          skills: [],
          developmentGoal: null,
          cv: null,
          recommendationConsent: false,
          updatedAt: timestamp
        });
      } else if (!profileSnapshot.data().programmeID ||
                 profileSnapshot.data().programme !== programme.name) {
        transaction.update(profileRef, {
          programme: programme.name,
          programmeID,
          updatedAt: timestamp
        });
      }
    }

    if (!relationshipSnapshot.exists()) {
      transaction.set(relationshipRef, requestedRole === 'student' ? {
        id: relationshipID,
        studentID: uid,
        programmeID,
        cohortID: requestedCohortID,
        status: 'active',
        createdBy: coordinatorID,
        updatedBy: coordinatorID,
        createdAt: timestamp,
        updatedAt: timestamp
      } : {
        id: relationshipID,
        supervisorID: uid,
        cohortID: requestedCohortID,
        status: 'active',
        createdBy: coordinatorID,
        updatedBy: coordinatorID,
        createdAt: timestamp,
        updatedAt: timestamp
      });
    }

    transaction.set(operationRef, {
      id: relationshipID,
      targetUID: uid,
      normalizedEmail: email,
      role: requestedRole,
      cohortID: requestedCohortID,
      programmeID,
      coordinatorID,
      createdAt: timestamp
    });
    return 'access_granted';
  });
}

test('authorized coordinator grants student and supervisor academic access atomically', async () => {
  await assertSucceeds(getDoc(ref(coordinatorDB(), `studentProfiles/${studentUID}`)));
  assert.deepEqual(
    (await getDocs(query(
      collection(coordinatorDB(), 'academicAccountRegistry'),
      where('normalizedEmail', '==', studentEmail),
      limit(2)
    ))).docs.map(snapshot => snapshot.id),
    [studentUID]
  );
  assert.equal(await grantAcademicAccess(studentUID, studentEmail, 'student'), 'access_granted');
  assert.equal(await grantAcademicAccess(supervisorUID, supervisorEmail, 'supervisor'), 'access_granted');

  const student = await privilegedRead(`users/${studentUID}`);
  assert.deepEqual(student.data().roles, ['student']);
  assert.equal((await privilegedRead(`studentProfiles/${studentUID}`)).data().programmeID, programmeID);
  assert.equal(
    (await privilegedRead(`studentEnrollments/${studentUID}_${cohortID}`)).data().status,
    'active'
  );
  assert.equal(
    (await privilegedRead(`supervisorParticipations/${supervisorUID}_${cohortID}`)).data().status,
    'active'
  );

  const studentDB = dbFor(studentUID);
  await assertSucceeds(getDoc(ref(studentDB, `studentEnrollments/${studentUID}_${cohortID}`)));
  await assertSucceeds(getDoc(ref(studentDB, `cohorts/${cohortID}`)));
});

test('registry lookup is coordinator-only and registry records are client read-only', async () => {
  const coordinator = coordinatorDB();
  await assertSucceeds(getDoc(ref(coordinator, `academicAccountRegistry/${studentUID}`)));
  await assertFails(setDoc(ref(coordinator, `academicAccountRegistry/${missingUID}`), {
    id: missingUID,
    normalizedEmail: `new-${fixture}@university.test`,
    permittedRole: 'student',
    isEnabled: true
  }));
  await assertFails(updateDoc(ref(coordinator, `academicAccountRegistry/${studentUID}`), {
    permittedRole: 'supervisor'
  }));
  await assertFails(getDoc(ref(dbFor(studentUID), `academicAccountRegistry/${supervisorUID}`)));
  await assertFails(getDocs(collection(dbFor(studentUID), 'academicAccountRegistry')));
});

test('role escalation, ineligible registry role and unregistered targets are denied', async () => {
  const coordinator = coordinatorDB();
  const roleMismatchUID = `role-mismatch-${fixture}`;
  await seed({
    [`academicAccountRegistry/${roleMismatchUID}`]: {
      id: roleMismatchUID,
      normalizedEmail: `mismatch-${fixture}@university.test`,
      permittedRole: 'student',
      isEnabled: true
    }
  });
  await assertFails(grantAcademicAccess(
    roleMismatchUID,
    `mismatch-${fixture}@university.test`,
    'supervisor'
  ));
  const disabledUID = `disabled-${fixture}`;
  await seed({
    [`academicAccountRegistry/${disabledUID}`]: {
      id: disabledUID,
      normalizedEmail: `disabled-${fixture}@university.test`,
      permittedRole: 'student',
      isEnabled: false
    }
  });
  await assertFails(grantAcademicAccess(
    disabledUID,
    `disabled-${fixture}@university.test`,
    'student'
  ));
  await assertFails(grantAcademicAccess(
    missingUID,
    `missing-${fixture}@university.test`,
    'student'
  ));

  await assertFails(setDoc(ref(coordinator, `users/${missingUID}`), {
    id: missingUID,
    email: `missing-${fixture}@university.test`,
    roles: ['coordinator'],
    status: 'active'
  }));
  await assertFails(updateDoc(ref(dbFor(studentUID), `users/${studentUID}`), {
    roles: ['student', 'coordinator']
  }));
});

test('out-of-scope cohort access and partial multi-document grants fail atomically', async () => {
  const coordinator = coordinatorDB();
  const crossCohortUID = `cross-cohort-${fixture}`;
  await seed({
    [`academicAccountRegistry/${crossCohortUID}`]: {
      id: crossCohortUID,
      normalizedEmail: `cross-${fixture}@university.test`,
      permittedRole: 'student',
      isEnabled: true
    }
  });
  await assertFails(grantAcademicAccess(
    crossCohortUID,
    `cross-${fixture}@university.test`,
    'student',
    outsideCohortID
  ));

  const partialUID = `partial-${fixture}`;
  const partialEmail = `partial-${fixture}@university.test`;
  await seed({
    [`academicAccountRegistry/${partialUID}`]: {
      id: partialUID,
      normalizedEmail: partialEmail,
      permittedRole: 'student',
      isEnabled: true
    }
  });
  await assertFails(runTransaction(coordinator, async transaction => {
    const timestamp = serverTimestamp();
    transaction.set(ref(coordinator, `users/${partialUID}`), {
      id: partialUID,
      email: partialEmail,
      roles: ['student'],
      status: 'active',
      createdAt: timestamp,
      updatedAt: timestamp
    });
    transaction.set(ref(coordinator, `studentProfiles/${partialUID}`), {
      id: partialUID,
      programme: 'Registry rules test programme',
      programmeID,
      cohortID,
      contactEmail: partialEmail,
      introduction: '',
      interests: [],
      skills: [],
      developmentGoal: null,
      cv: null,
      recommendationConsent: false,
      updatedAt: timestamp
    });
  }));
  assert.equal((await privilegedRead(`users/${partialUID}`)).exists(), false);
  assert.equal((await privilegedRead(`studentProfiles/${partialUID}`)).exists(), false);
});

test('retries are idempotent and do not duplicate or alter academic records', async () => {
  const retryUID = `retry-${fixture}`;
  const retryEmail = `retry-${fixture}@university.test`;
  await seed({
    [`academicAccountRegistry/${retryUID}`]: {
      id: retryUID,
      normalizedEmail: retryEmail,
      permittedRole: 'student',
      isEnabled: true
    }
  });
  assert.equal(await grantAcademicAccess(retryUID, retryEmail, 'student'), 'access_granted');
  const initial = (await privilegedRead(`studentEnrollments/${retryUID}_${cohortID}`)).data();
  assert.equal(await grantAcademicAccess(retryUID, retryEmail, 'student'), 'already_active');
  const retried = (await privilegedRead(`studentEnrollments/${retryUID}_${cohortID}`)).data();
  assert.equal(retried.id, initial.id);
  assert.equal(retried.createdBy, initial.createdBy);
  assert.equal((await privilegedRead(`academicAccessGrantOperations/${retryUID}_${cohortID}`)).exists(), true);
});

test('existing student profiles are linked without changing cohort or personal fields', async () => {
  const legacyUID = `legacy-${fixture}`;
  const legacyEmail = `legacy-${fixture}@university.test`;
  await seed({
    [`academicAccountRegistry/${legacyUID}`]: {
      id: legacyUID,
      normalizedEmail: legacyEmail,
      permittedRole: 'student',
      isEnabled: true
    },
    [`users/${legacyUID}`]: {
      id: legacyUID,
      email: legacyEmail,
      roles: [],
      status: 'active',
      createdAt: Timestamp.fromMillis(1700000000000)
    },
    [`studentProfiles/${legacyUID}`]: {
      id: legacyUID,
      programme: 'Registry rules test programme',
      cohortID,
      contactEmail: legacyEmail,
      introduction: 'Existing introduction',
      interests: ['Design'],
      skills: ['technology'],
      developmentGoal: null,
      cv: null,
      recommendationConsent: true,
      updatedAt: Timestamp.fromMillis(1700000000000)
    }
  });
  assert.equal(await grantAcademicAccess(legacyUID, legacyEmail, 'student'), 'access_granted');
  const profile = (await privilegedRead(`studentProfiles/${legacyUID}`)).data();
  assert.equal(profile.programmeID, programmeID);
  assert.equal(profile.introduction, 'Existing introduction');
  assert.deepEqual(profile.interests, ['Design']);
  assert.equal(profile.cohortID, cohortID);
});

test('cohort creation and access-scope append must be one authorized transaction', async () => {
  const db = coordinatorDB();
  const newCohortID = `new-cohort-${fixture}`;
  const requestID = randomUUID();
  const cohortRef = ref(db, `cohorts/${newCohortID}`);
  const requestRef = ref(db, `cohortCreationRequests/${newCohortID}`);
  const accessRef = ref(db, `coordinatorAccess/${coordinatorID}`);
  const createdAt = serverTimestamp();

  await assertSucceeds(runTransaction(db, async transaction => {
    const [access, programme, cohort, request] = await Promise.all([
      transaction.get(accessRef),
      transaction.get(ref(db, `programmes/${programmeID}`)),
      transaction.get(cohortRef),
      transaction.get(requestRef)
    ]);
    assert.ok(access.exists());
    assert.ok(programme.exists());
    assert.equal(cohort.exists(), false);
    assert.equal(request.exists(), false);
    transaction.set(requestRef, {
      id: newCohortID,
      requestID,
      cohortID: newCohortID,
      actorID: coordinatorID,
      programmeID,
      scopeCohortID: null,
      name: 'New rules-test cohort',
      academicYear: '2100-2101',
      createdAt
    });
    transaction.set(cohortRef, {
      id: newCohortID,
      programmeID,
      name: 'New rules-test cohort',
      academicYear: '2100-2101',
      isActive: true,
      createdBy: coordinatorID,
      updatedBy: coordinatorID,
      createdAt,
      updatedAt: createdAt
    });
    transaction.update(accessRef, {
      cohortIDs: [...access.data().cohortIDs, newCohortID],
      updatedAt: createdAt
    });
  }));

  assert.equal((await privilegedRead(`cohorts/${newCohortID}`)).exists(), true);
  assert.ok((await privilegedRead(`coordinatorAccess/${coordinatorID}`))
    .data().cohortIDs.includes(newCohortID));

  const partialID = `partial-cohort-${fixture}`;
  const partialTimestamp = serverTimestamp();
  await assertFails(runTransaction(db, async transaction => {
    transaction.set(ref(db, `cohortCreationRequests/${partialID}`), {
      id: partialID,
      requestID: randomUUID(),
      cohortID: partialID,
      actorID: coordinatorID,
      programmeID,
      scopeCohortID: null,
      name: 'Incomplete transaction cohort',
      academicYear: '2100-2101',
      createdAt: partialTimestamp
    });
    transaction.set(ref(db, `cohorts/${partialID}`), {
      id: partialID,
      programmeID,
      name: 'Incomplete transaction cohort',
      academicYear: '2100-2101',
      isActive: true,
      createdBy: coordinatorID,
      updatedBy: coordinatorID,
      createdAt: partialTimestamp,
      updatedAt: partialTimestamp
    });
  }));
  assert.equal((await privilegedRead(`cohorts/${partialID}`)).exists(), false);
  assert.equal((await privilegedRead(`cohortCreationRequests/${partialID}`)).exists(), false);

  const coordinatorWithoutScope = dbFor(outsideCoordinatorID);
  await assertFails(updateDoc(ref(coordinatorWithoutScope, `cohorts/${newCohortID}`), {
    name: 'Unauthorized edit',
    updatedBy: outsideCoordinatorID,
    updatedAt: serverTimestamp()
  }));
  await assertFails(setDoc(ref(coordinatorWithoutScope, `academicAccountRegistry/${missingUID}`), {
    id: missingUID,
    normalizedEmail: `missing-${fixture}@university.test`,
    permittedRole: 'student',
    isEnabled: true
  }));
});

test('cohort updates preserve immutable programme and creator fields and retry safely', async () => {
  const db = coordinatorDB();
  const cohortRef = ref(db, `cohorts/${cohortID}`);
  const changes = {
    name: 'Updated rules-test cohort',
    academicYear: '2101-2102',
    isActive: false,
    updatedBy: coordinatorID,
    updatedAt: serverTimestamp()
  };
  await assertSucceeds(updateDoc(cohortRef, changes));
  await assertSucceeds(updateDoc(cohortRef, changes));
  await assertFails(updateDoc(cohortRef, {
    programmeID: 'forged-programme',
    updatedBy: coordinatorID,
    updatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(ref(dbFor(outsideCoordinatorID), `cohorts/${cohortID}`), {
    name: 'Cross-cohort edit',
    updatedBy: outsideCoordinatorID,
    updatedAt: serverTimestamp()
  }));
});
