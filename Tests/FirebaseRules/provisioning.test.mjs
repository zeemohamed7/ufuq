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
  arrayUnion,
  collection,
  doc,
  deleteField,
  getDoc,
  getDocs,
  limit,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  writeBatch,
  where
} from 'firebase/firestore';

const projectID = 'demo-ufuq';
const fixture = randomUUID().replaceAll('-', '');
const coordinatorID = `coordinator-${fixture}`;
const outsideCoordinatorID = `outside-${fixture}`;
const scopedMismatchCoordinatorID = `scoped-mismatch-${fixture}`;
const studentUID = `student-${fixture}`;
const supervisorUID = `supervisor-${fixture}`;
const missingUID = `missing-${fixture}`;
const programmeID = `programme-${fixture}`;
const cohortID = `cohort-${fixture}`;
const outsideCohortID = `outside-cohort-${fixture}`;
const additionalAuthorizedCohortID = `additional-cohort-${fixture}`;
const studentEmail = `student-${fixture}@university.test`;
const supervisorEmail = `supervisor-${fixture}@university.test`;
let env;

const reservationID = (programme, year, name) =>
  `${programme}|${year.trim()}|${name.trim().toLowerCase()}`;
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
      cohortIDs: [outsideCohortID],
      programmeIDs: []
    },
    [`users/${scopedMismatchCoordinatorID}`]: {
      id: scopedMismatchCoordinatorID,
      roles: ['coordinator'],
      status: 'active'
    },
    [`coordinatorAccess/${scopedMismatchCoordinatorID}`]: {
      id: scopedMismatchCoordinatorID,
      cohortIDs: [cohortID, additionalAuthorizedCohortID],
      programmeIDs: [programmeID]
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
    [`cohortNameReservations/${reservationID(programmeID, '2099-2100', 'Registry rules test cohort')}`]: {
      id: reservationID(programmeID, '2099-2100', 'Registry rules test cohort'),
      cohortID,
      programmeID,
      academicYear: '2099-2100',
      normalizedName: 'registry rules test cohort'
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
    [`cohorts/${additionalAuthorizedCohortID}`]: {
      id: additionalAuthorizedCohortID,
      programmeID,
      name: 'Additional authorized cohort',
      academicYear: '2099-2100',
      isActive: true,
      createdBy: scopedMismatchCoordinatorID,
      updatedBy: scopedMismatchCoordinatorID,
      createdAt: Timestamp.fromMillis(1700000000000),
      updatedAt: Timestamp.fromMillis(1700000000000)
    },
    [`cohortNameReservations/${reservationID(programmeID, '2099-2100', 'Out of scope cohort')}`]: {
      id: reservationID(programmeID, '2099-2100', 'Out of scope cohort'),
      cohortID: outsideCohortID,
      programmeID,
      academicYear: '2099-2100',
      normalizedName: 'out of scope cohort'
    },
    [`universityAccounts/${studentEmail}`]: {
      id: studentUID,
      normalizedEmail: studentEmail,
      permittedRole: 'student',
      isEnabled: true,
      displayName: studentEmail
    },
    [`universityAccounts/${supervisorEmail}`]: {
      id: supervisorUID,
      normalizedEmail: supervisorEmail,
      permittedRole: 'supervisor',
      isEnabled: true,
      displayName: supervisorEmail
    }
  });
});

after(async () => {
  await env?.cleanup();
});

async function registerAcademicAccount(uid, email, permittedRole, isEnabled = true, displayName = email) {
  await seed({
    [`universityAccounts/${email}`]: {
      id: uid,
      normalizedEmail: email,
      permittedRole,
      isEnabled,
      displayName
    }
  });
}

async function grantAcademicAccess(
  uid, email, requestedRole, requestedCohortID = cohortID, profileExists = false,
  userExists = false, actorID = coordinatorID, profilePatch = {}, existingMembership = false, academic = {}
) {
  const db = dbFor(actorID);
  const programmePath = `programmes/${programmeID}`;
  const relationshipCollection = requestedRole === 'student'
    ? 'studentEnrollments'
    : 'supervisorParticipations';
  const relationshipID = `${uid}_${requestedCohortID}`;
  const operationPath = `academicAccessGrantOperations/${requestedCohortID}/accounts/${uid}`;
  const accountRef = ref(db, `users/${uid}`);
  const accountManagementRef = ref(
    db,
    `academicAccountManagement/${requestedCohortID}/accounts/${uid}`
  );
  const profileRef = ref(db, `studentProfiles/${uid}`);
  const relationshipRef = ref(db, `${relationshipCollection}/${relationshipID}`);
  const operationRef = ref(db, operationPath);
  const directoryRef = ref(db, `academicDirectory/${requestedCohortID}/accounts/${uid}`);
  const directorySyncRef = ref(db, `academicDirectorySync/${uid}`);
  const registryRef = ref(db, `universityAccounts/${email}`);

  return runTransaction(db, async transaction => {
    const [
      managementSnapshot,
      registrySnapshot,
      cohortSnapshot,
      programmeSnapshot,
      operationSnapshot,
      directorySnapshot
    ] = await Promise.all([
      transaction.get(accountManagementRef),
      transaction.get(registryRef),
      transaction.get(ref(db, `cohorts/${requestedCohortID}`)),
      transaction.get(ref(db, programmePath)),
      transaction.get(operationRef),
      transaction.get(directoryRef)
    ]);

    if (operationSnapshot.exists()) return 'already_active';
    const cohort = cohortSnapshot.data();
    const programme = programmeSnapshot.data();
    const registry = registrySnapshot.data() ?? {
      id: uid,
      normalizedEmail: email,
      permittedRole: requestedRole,
      isEnabled: true,
      displayName: email
    };
    const timestamp = serverTimestamp();
    if (userExists) {
      transaction.update(accountRef, {
        roles: arrayUnion(requestedRole),
        academicProvisioningOperationID: requestedCohortID,
        updatedAt: timestamp
      });
    } else {
      transaction.set(accountRef, {
        id: uid,
        displayName: registry.displayName,
        email,
        roles: [requestedRole],
        status: 'active',
        academicProvisioningOperationID: requestedCohortID,
        createdAt: timestamp,
        updatedAt: timestamp
      });
    }
    const managementData = {
      id: uid,
      cohortID: requestedCohortID,
      email,
      displayName: registry.displayName,
      accountStatus: 'active',
      isProvisioned: true,
      role: requestedRole,
      updatedAt: timestamp
    };
    if (managementSnapshot.exists()) {
      transaction.update(accountManagementRef, {
        accountStatus: managementData.accountStatus,
        isProvisioned: managementData.isProvisioned,
        role: managementData.role,
        updatedAt: timestamp
      });
    } else {
      transaction.set(accountManagementRef, managementData);
    }

    if (requestedRole === 'student' && profileExists) {
      transaction.update(profileRef, {cohortID: requestedCohortID, updatedAt: timestamp, ...profilePatch});
    } else if (requestedRole === 'student') {
      transaction.set(profileRef, {
        id: uid,
        programme: programme.name,
        programmeID: cohort.programmeID,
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
    }

    if (!existingMembership) transaction.set(relationshipRef, requestedRole === 'student' ? {
      ...academic,
      id: relationshipID,
      studentID: uid,
      programmeID,
      cohortID: requestedCohortID,
      status: 'active',
      createdBy: actorID,
      updatedBy: actorID,
      createdAt: timestamp,
      updatedAt: timestamp
    } : {
      id: relationshipID,
      supervisorID: uid,
      cohortID: requestedCohortID,
      status: 'active',
      createdBy: actorID,
      updatedBy: actorID,
      createdAt: timestamp,
      updatedAt: timestamp
    });
    transaction.set(directoryRef, {
      id: uid,
      cohortID: requestedCohortID,
      role: requestedRole,
      email,
      displayName: managementSnapshot.data()?.displayName ?? registry.displayName,
      accountStatus: 'active',
      programmeID,
      updatedAt: timestamp
    });
    transaction.set(directorySyncRef, {
      id: uid,
      cohortIDs: arrayUnion(requestedCohortID),
      lastCohortID: requestedCohortID
    }, {merge: true});
    transaction.set(operationRef, {
      id: relationshipID,
      targetUID: uid,
      normalizedEmail: email,
      role: requestedRole,
      cohortID: requestedCohortID,
      programmeID,
      coordinatorID: actorID,
      createdAt: timestamp
    });
    return 'access_granted';
  });
}

test('authorized coordinator grants student and supervisor academic access atomically', async () => {
  assert.equal((await privilegedRead(`studentEnrollments/${studentUID}_${cohortID}`)).exists(), false);
  await assertSucceeds(getDoc(ref(coordinatorDB(), `studentProfiles/${studentUID}`)));
  await assertSucceeds(getDoc(ref(coordinatorDB(), `users/${studentUID}`)));
  await assertSucceeds(getDoc(ref(
    coordinatorDB(),
    `academicAccountManagement/${cohortID}/accounts/${studentUID}`
  )));
  await assertSucceeds(getDoc(ref(
    coordinatorDB(),
    `universityAccounts/${studentEmail}`
  )));
  assert.equal(await grantAcademicAccess(studentUID, studentEmail, 'student'), 'access_granted');
  assert.equal(await grantAcademicAccess(supervisorUID, supervisorEmail, 'supervisor'), 'access_granted');

  const student = await privilegedRead(`users/${studentUID}`);
  assert.deepEqual(student.data().roles, ['student']);
  assert.equal((await privilegedRead(`studentProfiles/${studentUID}`)).data().programmeID, programmeID);
  await assertSucceeds(getDoc(ref(coordinatorDB(), `studentProfiles/${studentUID}`)));
  await assertFails(getDoc(ref(coordinatorDB(), `users/${studentUID}`)));
  await assertSucceeds(getDoc(ref(
    coordinatorDB(),
    `academicDirectory/${cohortID}/accounts/${studentUID}`
  )));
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

test('supervisor project assignment is cohort-scoped and requires continuous participation', async () => {
  const projectID = `assignment-project-${fixture}`;
  const projectRef = ref(coordinatorDB(), `projects/${projectID}`);
  await seed({
    [`projects/${projectID}`]: {
      id: projectID,
      opportunityID: `opportunity-${fixture}`,
      title: 'Assignment rules test project',
      studentIDs: [],
      supervisorIDs: [],
      industryPartnerIDs: [],
      coordinatorIDs: [],
      cohortID,
      journeyTemplateID: `template-${fixture}`,
      status: 'active',
      createdAt: Timestamp.fromMillis(1700000000000)
    }
  });

  const updateAssignment = async (action, supervisorID, actorID = coordinatorID) => {
    const operationID = randomUUID();
    const db = dbFor(actorID);
    await runTransaction(db, async transaction => {
      const snapshot = await transaction.get(ref(db, `projects/${projectID}`));
      const current = snapshot.data();
      const supervisorIDs = action === 'add'
        ? [...current.supervisorIDs, supervisorID]
        : current.supervisorIDs.filter(id => id !== supervisorID);
      transaction.update(ref(db, `projects/${projectID}`), {
        supervisorIDs,
        supervisorAssignmentOperationID: operationID,
        updatedAt: serverTimestamp()
      });
      transaction.set(ref(
        db,
        `projectSupervisorAssignmentOperations/${projectID}/actions/${operationID}`
      ), {
        id: operationID,
        projectID,
        supervisorID,
        action,
        actorID,
        cohortID,
        createdAt: serverTimestamp()
      });
    });
  };

  await assertSucceeds(updateAssignment('add', supervisorUID));
  assert.deepEqual((await privilegedRead(`projects/${projectID}`)).data().supervisorIDs, [supervisorUID]);
  await assertFails(updateAssignment('add', supervisorUID));
  await assertFails(updateAssignment('add', supervisorUID, outsideCoordinatorID));

  const participation = `supervisorParticipations/${supervisorUID}_${cohortID}`;
  const revoke = {status:'inactive',updatedBy:coordinatorID,updatedAt:serverTimestamp()};
  await assertFails(updateDoc(ref(dbFor(outsideCoordinatorID), participation), {...revoke,updatedBy:outsideCoordinatorID}));
  await assertFails(updateDoc(ref(coordinatorDB(), participation), {...revoke,supervisorID:studentUID}));
  await assertSucceeds(getDoc(ref(dbFor(supervisorUID), `projects/${projectID}`)));
  await assertSucceeds(updateAssignment('remove', supervisorUID));
  assert.deepEqual((await privilegedRead(`projects/${projectID}`)).data().supervisorIDs, []);
  await assertFails(getDoc(ref(dbFor(supervisorUID), `projects/${projectID}`)));
  await assertSucceeds(updateAssignment('add', supervisorUID));
  const milestone = 'milestones/assigned-'+fixture;
  await seed({[milestone]:{projectID, studentID:studentUID}});
  await assertSucceeds(getDoc(ref(dbFor(supervisorUID),milestone)));
  await assertSucceeds(updateDoc(ref(coordinatorDB(), participation), revoke));
  await assertFails(getDoc(ref(dbFor(supervisorUID),milestone)));
  await assertFails(getDoc(ref(dbFor(supervisorUID), `projects/${projectID}`)));
  await assertSucceeds(updateDoc(ref(coordinatorDB(), participation), {...revoke,status:'active'}));
  await assertSucceeds(getDoc(ref(dbFor(supervisorUID),milestone)));
  await assertSucceeds(updateDoc(ref(coordinatorDB(), participation), revoke));
  await assertSucceeds(updateAssignment('remove', supervisorUID));
  await assertFails(updateAssignment('add', supervisorUID));
});

test('directory projections stay cohort-scoped, allowlisted and synchronized atomically', async () => {
  const coordinator = coordinatorDB();
  const projectionPath = `academicDirectory/${cohortID}/accounts/${studentUID}`;
  const projection = await assertSucceeds(getDoc(ref(coordinator, projectionPath)));
  assert.deepEqual(Object.keys(projection.data()).sort(), [
    'accountStatus', 'cohortID', 'displayName', 'email', 'id', 'programmeID', 'role', 'updatedAt'
  ]);
  assert.equal(projection.data().displayName, studentEmail);
  assert.equal(projection.data().role, 'student');
  const accountManagement = await assertSucceeds(getDoc(ref(
    coordinator,
    `academicAccountManagement/${cohortID}/accounts/${studentUID}`
  )));
  assert.deepEqual(Object.keys(accountManagement.data()).sort(), [
    'accountStatus', 'cohortID', 'displayName', 'email', 'id',
    'isProvisioned', 'role', 'updatedAt'
  ]);
  assert.equal(accountManagement.data().role, 'student');
  const syncPointer = await assertSucceeds(getDoc(ref(
    dbFor(studentUID),
    `academicDirectorySync/${studentUID}`
  )));
  assert.deepEqual(syncPointer.data().cohortIDs, [cohortID]);
  assert.equal(syncPointer.data().lastCohortID, cohortID);
  await assertSucceeds(getDocs(query(
    collection(coordinator, `academicDirectory/${cohortID}/accounts`),
    where('cohortID', '==', cohortID)
  )));
  await assertFails(getDoc(ref(
    dbFor(outsideCoordinatorID),
    `academicDirectory/${cohortID}/accounts/${studentUID}`
  )));
  await assertFails(getDocs(collection(
    dbFor(outsideCoordinatorID),
    `academicDirectory/${cohortID}/accounts`
  )));
  await assertFails(getDoc(ref(
    dbFor(outsideCoordinatorID),
    `academicAccountManagement/${cohortID}/accounts/${studentUID}`
  )));
  await assertFails(getDocs(collection(
    coordinator,
    `academicAccountManagement/${cohortID}/accounts`
  )));
  await assertFails(updateDoc(ref(coordinator, projectionPath), {
    cv: {storagePath: `cvs/${studentUID}/private.pdf`}
  }));
  await assertFails(updateDoc(ref(
    coordinator,
    `academicAccountManagement/${cohortID}/accounts/${studentUID}`
  ), {
    roles: ['coordinator'],
    updatedAt: serverTimestamp()
  }));
  await assertSucceeds(getDoc(ref(coordinator, `studentProfiles/${studentUID}`)));
  await assertFails(getDocs(collection(coordinator, 'studentProfiles')));

  const studentDB = dbFor(studentUID);
  const accountRef = ref(studentDB, `users/${studentUID}`);
  const directoryRef = ref(studentDB, projectionPath);
  const accountManagementRef = ref(
    studentDB,
    `academicAccountManagement/${cohortID}/accounts/${studentUID}`
  );
  await assertFails(updateDoc(accountRef, {
    displayName: 'Updated Student',
    updatedAt: serverTimestamp()
  }));
  const batch = writeBatch(studentDB);
  batch.update(accountRef, {
    displayName: 'Updated Student',
    updatedAt: serverTimestamp()
  });
  batch.update(directoryRef, {
    displayName: 'Updated Student',
    updatedAt: serverTimestamp()
  });
  batch.update(accountManagementRef, {
    displayName: 'Updated Student',
    updatedAt: serverTimestamp()
  });
  await assertSucceeds(batch.commit());
  assert.equal((await privilegedRead(projectionPath)).data().displayName, 'Updated Student');
  assert.equal((await privilegedRead(
    `academicAccountManagement/${cohortID}/accounts/${studentUID}`
  )).data().displayName, 'Updated Student');
  assert.equal((await privilegedRead(`users/${studentUID}`)).data().displayName, 'Updated Student');

});

test('profile rename updates and repairs only assigned student names in the same batch', async () => {
  const supervisor = 'names-' + fixture;
  const projects = ['existing-', 'missing-', 'unrelated-'].map(prefix => prefix + fixture);
  const path = id => `projects/${id}/studentDisplay/${studentUID}`;
  const project = {cohortID, status:'active', studentIDs:[studentUID], supervisorIDs:[supervisor]};
  await seed({
    ['users/'+supervisor]:{roles:['supervisor'],status:'active'},
    [`supervisorParticipations/${supervisor}_${cohortID}`]:{cohortID,supervisorID:supervisor,status:'active'},
    ['projects/'+projects[0]]:project, ['projects/'+projects[1]]:project,
    ['projects/'+projects[2]]:{...project,studentIDs:[]},
    [path(projects[0])]:{displayName:'Updated Student'}
  });
  const client = dbFor(studentUID);
  const rename = (data, ids = projects.slice(0,2)) => {
    const batch = writeBatch(client);
    for (const record of [`users/${studentUID}`,`academicDirectory/${cohortID}/accounts/${studentUID}`,
      `academicAccountManagement/${cohortID}/accounts/${studentUID}`]) {
      batch.update(ref(client,record),{displayName:'Student Name',updatedAt:serverTimestamp()});
    }
    for (const id of ids) batch.set(ref(client,path(id)),data);
    return batch.commit();
  };
  const name = {displayName:'Student Name'};
  await assertFails(rename({displayName:'Forged'}));
  await assertFails(rename({...name,email:studentEmail}));
  await assertFails(rename(name,projects));
  assert.equal((await privilegedRead('users/'+studentUID)).data().displayName,'Updated Student');
  await assertSucceeds(rename(name));
  for (const id of projects.slice(0,2)) {
    assert.deepEqual((await assertSucceeds(getDoc(ref(dbFor(supervisor),path(id))))).data(),name);
  }
  await assertFails(getDoc(ref(dbFor(supervisor),'users/'+studentUID)));
  await assertFails(getDoc(ref(dbFor(supervisor),'studentProfiles/'+studentUID)));
});

test('university registry is direct-get only for coordinators and all client writes are denied', async () => {
  const coordinator = coordinatorDB();
  await assertSucceeds(getDoc(ref(coordinator, `universityAccounts/${studentEmail}`)));
  await assertFails(getDocs(collection(coordinator, 'universityAccounts')));
  await assertFails(setDoc(ref(coordinator, `universityAccounts/${missingUID}@university.test`), {
    id: missingUID,
    normalizedEmail: `${missingUID}@university.test`,
    permittedRole: 'student',
    isEnabled: true,
    displayName: 'Untrusted account'
  }));
  await assertFails(updateDoc(ref(coordinator, `universityAccounts/${studentEmail}`), {
    permittedRole: 'supervisor'
  }));
  await assertFails(getDoc(ref(dbFor(studentUID), `universityAccounts/${supervisorEmail}`)));
  await assertFails(getDocs(collection(dbFor(studentUID), 'universityAccounts')));

  await assertFails(getDoc(ref(coordinator, `academicAccountRegistry/${studentUID}`)));
  await assertFails(getDocs(collection(coordinator, 'academicAccountRegistry')));
  await assertFails(getDoc(ref(dbFor(studentUID), `academicAccountRegistry/${supervisorUID}`)));
  await assertFails(getDocs(collection(dbFor(studentUID), 'academicAccountRegistry')));
  await assertFails(getDoc(ref(
    coordinator,
    `academicAccountLookup/${cohortID}/emails/${studentEmail}`
  )));
  await assertFails(getDocs(collection(coordinator, `academicAccountLookup/${cohortID}/emails`)));
});

test('candidate account reads and missing relationship reads require cohort scope', async () => {
  const crossCohortUID = `candidate-outside-${fixture}`;
  const crossCohortEmail = `candidate-outside-${fixture}@university.test`;
  await registerAcademicAccount(
    crossCohortUID,
    crossCohortEmail,
    'student'
  );
  await seed({
    [`users/${crossCohortUID}`]: {
      id: crossCohortUID,
      email: crossCohortEmail,
      roles: ['student'],
      status: 'active',
      privateResearchNotes: 'not part of coordinator account management'
    },
    [`academicAccountManagement/${outsideCohortID}/accounts/${crossCohortUID}`]: {
      id: crossCohortUID,
      cohortID: outsideCohortID,
      email: crossCohortEmail,
      displayName: crossCohortEmail,
      accountStatus: 'active',
      isProvisioned: true,
      role: 'student',
      updatedAt: Timestamp.fromMillis(1700000000000)
    },
    [`studentProfiles/${crossCohortUID}`]: {
      id: crossCohortUID,
      cohortID: outsideCohortID,
      contactEmail: crossCohortEmail,
      cv: {storagePath: `cvs/${crossCohortUID}/private.pdf`}
    }
  });
  await assertFails(getDoc(ref(coordinatorDB(), `users/${crossCohortUID}`)));
  await assertFails(getDoc(ref(dbFor(outsideCoordinatorID), `users/${crossCohortUID}`)));
  const missingManagement = await assertSucceeds(getDoc(ref(
    coordinatorDB(),
    `academicAccountManagement/${cohortID}/accounts/${crossCohortUID}`
  )));
  assert.equal(missingManagement.exists(), false);
  const scopedManagement = await assertSucceeds(getDoc(ref(
    dbFor(outsideCoordinatorID),
    `academicAccountManagement/${outsideCohortID}/accounts/${crossCohortUID}`
  )));
  assert.deepEqual(Object.keys(scopedManagement.data()).sort(), [
    'accountStatus', 'cohortID', 'displayName', 'email', 'id',
    'isProvisioned', 'role', 'updatedAt'
  ]);
  assert.equal(scopedManagement.data().privateResearchNotes, undefined);
  await assertSucceeds(getDoc(ref(
    dbFor(scopedMismatchCoordinatorID),
    `academicAccountManagement/${additionalAuthorizedCohortID}/accounts/${studentUID}`
  )));
  await assertFails(getDoc(ref(
    dbFor(outsideCoordinatorID),
    `studentProfiles/${crossCohortUID}`
  )));
  await assertFails(getDoc(ref(
    coordinatorDB(),
    `studentEnrollments/${crossCohortUID}_${cohortID}`
  )));
  await assertFails(getDoc(ref(
    coordinatorDB(),
    `supervisorParticipations/${crossCohortUID}_${cohortID}`
  )));

  const additionalUID = `additional-global-${fixture}`;
  const additionalEmail = `additional-global-${fixture}@university.test`;
  await registerAcademicAccount(additionalUID, additionalEmail, 'student');
  assert.equal(await grantAcademicAccess(
    additionalUID,
    additionalEmail,
    'student',
    additionalAuthorizedCohortID,
    false,
    false,
    scopedMismatchCoordinatorID
  ), 'access_granted');
  assert.equal(
    (await privilegedRead(`studentEnrollments/${additionalUID}_${additionalAuthorizedCohortID}`))
      .data().status,
    'active'
  );
});

test('role escalation, ineligible registry role and unregistered targets are denied', async () => {
  const coordinator = coordinatorDB();
  const roleMismatchUID = `role-mismatch-${fixture}`;
  await registerAcademicAccount(
    roleMismatchUID,
    `mismatch-${fixture}@university.test`,
    'student'
  );
  await assertFails(grantAcademicAccess(
    roleMismatchUID,
    `mismatch-${fixture}@university.test`,
    'supervisor'
  ));
  const disabledUID = `disabled-${fixture}`;
  await registerAcademicAccount(
    disabledUID,
    `disabled-${fixture}@university.test`,
    'student',
    false
  );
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

  const partnerUID = `academic-partner-${fixture}`;
  const partnerEmail = `academic-partner-${fixture}@university.test`;
  await registerAcademicAccount(partnerUID, partnerEmail, 'student');
  await seed({
    [`users/${partnerUID}`]: {
      id: partnerUID,
      email: partnerEmail,
      roles: ['industryPartner'],
      status: 'active',
      createdAt: Timestamp.fromMillis(1700000000000)
    }
  });
  await assertFails(grantAcademicAccess(
    partnerUID,
    partnerEmail,
    'student',
    cohortID,
    false,
    true
  ));
  assert.deepEqual((await privilegedRead(`users/${partnerUID}`)).data().roles, ['industryPartner']);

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
  await registerAcademicAccount(
    crossCohortUID,
    `cross-${fixture}@university.test`,
    'student'
  );
  await assertFails(grantAcademicAccess(
    crossCohortUID,
    `cross-${fixture}@university.test`,
    'student',
    outsideCohortID
  ));

  const partialUID = `partial-${fixture}`;
  const partialEmail = `partial-${fixture}@university.test`;
  await registerAcademicAccount(partialUID, partialEmail, 'student');
  await assertFails(runTransaction(coordinator, async transaction => {
    const timestamp = serverTimestamp();
    transaction.set(ref(coordinator, `users/${partialUID}`), {
      id: partialUID,
      displayName: partialEmail,
      email: partialEmail,
      roles: ['student'],
      status: 'active',
      academicProvisioningOperationID: cohortID,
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
  await registerAcademicAccount(retryUID, retryEmail, 'student');
  assert.equal(await grantAcademicAccess(retryUID, retryEmail, 'student'), 'access_granted');
  const initial = (await privilegedRead(`studentEnrollments/${retryUID}_${cohortID}`)).data();
  assert.equal(await grantAcademicAccess(retryUID, retryEmail, 'student'), 'already_active');
  const retried = (await privilegedRead(`studentEnrollments/${retryUID}_${cohortID}`)).data();
  assert.equal(retried.id, initial.id);
  assert.equal(retried.createdBy, initial.createdBy);
  assert.equal((await privilegedRead(
    `academicAccessGrantOperations/${cohortID}/accounts/${retryUID}`
  )).exists(), true);
});

test('existing student profiles are linked without changing cohort or personal fields', async () => {
  const legacyUID = `legacy-${fixture}`;
  const legacyEmail = `legacy-${fixture}@university.test`;
  await registerAcademicAccount(legacyUID, legacyEmail, 'student');
  await seed({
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
      cv: {
        id: 'existing-v1',
        storagePath: `cvs/${legacyUID}/existing-v1`,
        fileName: 'resume.pdf',
        contentType: 'application/pdf',
        byteCount: 100,
        uploadedBy: legacyUID,
        uploadedAt: Timestamp.fromMillis(1700000000000)
      },
      recommendationConsent: true,
      githubURL: 'https://github.com/example-student',
      linkedInURL: 'https://www.linkedin.com/in/example-student',
      updatedAt: Timestamp.fromMillis(1700000000000)
    }
  });
  assert.equal(await grantAcademicAccess(legacyUID, legacyEmail, 'student', cohortID, true, true), 'access_granted');
  const profile = (await privilegedRead(`studentProfiles/${legacyUID}`)).data();
  assert.equal(profile.introduction, 'Existing introduction');
  assert.deepEqual(profile.interests, ['Design']);
  assert.equal(profile.cohortID, cohortID);
  assert.equal(profile.cv.fileName, 'resume.pdf');
  assert.equal(profile.githubURL, 'https://github.com/example-student');
  assert.equal(profile.linkedInURL, 'https://www.linkedin.com/in/example-student');
});

async function unenrolledStudent() {
  const uid = randomUUID();
  const email = uid + '@university.test';
  await registerAcademicAccount(uid, email, 'student');
  const profile = {
    id: uid, programme: 'Registry rules test programme', cohortID: additionalAuthorizedCohortID,
    contactEmail: email, studentNumber: '000123', introduction: 'Preserve this',
    githubURL: 'https://github.com/example', cv: {storagePath: 'private'},
    updatedAt: Timestamp.fromMillis(1700000000000)
  };
  await seed({
    [`users/${uid}`]: {id: uid, email, roles: ['student'], status: 'active', createdAt: profile.updatedAt},
    [`studentProfiles/${uid}`]: profile
  });
  const grant = (actor = scopedMismatchCoordinatorID, patch = {}) =>
    grantAcademicAccess(uid, email, 'student', cohortID, true, true, actor, patch);
  return {uid, profile, grant};
}

test('first grant preserves profile fields and enables scoped reads only after enrolment', async () => {
  const {uid, profile, grant} = await unenrolledStudent();
  const path = `studentProfiles/${uid}`;
  const target = ref(dbFor(scopedMismatchCoordinatorID), path);
  await assertFails(getDoc(target));
  await assertFails(updateDoc(target, {cohortID, updatedAt: serverTimestamp()}));
  await assertFails(grant(coordinatorID)); // no authority over the old cohort
  await assertFails(grant(scopedMismatchCoordinatorID, {studentNumber: 'forged'}));
  assert.equal((await privilegedRead(`studentEnrollments/${uid}_${cohortID}`)).exists(), false);
  assert.equal(await grant(), 'access_granted');
  const saved = (await privilegedRead(path)).data();
  assert.deepEqual(saved, {...profile, cohortID, updatedAt: saved.updatedAt});
  assert.equal((await privilegedRead(`studentEnrollments/${uid}_${cohortID}`)).data().status, 'active');
  assert.equal(await grant(), 'already_active');
  await assertSucceeds(getDoc(target));
});

test('first grant cannot transfer enrolled or revoked students, or change programmes', async () => {
  for (const status of ['active', 'inactive', 'different programme', 'already linked']) {
    const {uid, profile, grant} = await unenrolledStudent();
    const id = uid + '_' + profile.cohortID;
    if (status === 'different programme') {
      await seed({[`studentProfiles/${uid}`]: {...profile, programmeID: 'other'}});
    } else if (status === 'already linked') {
      await seed({[`academicDirectorySync/${uid}`]: {id: uid, cohortIDs: [profile.cohortID], lastCohortID: profile.cohortID}});
    } else {
      await seed({[`studentEnrollments/${id}`]: {id, studentID: uid, cohortID: profile.cohortID, status}});
    }
    await assertFails(grant());
    assert.equal((await privilegedRead(`studentProfiles/${uid}`)).data().cohortID, profile.cohortID);
    assert.equal((await privilegedRead(`studentEnrollments/${uid}_${cohortID}`)).exists(), false);
  }
});

test('cohort creation and access-scope append must be one authorized transaction', async () => {
  const db = coordinatorDB();
  const newCohortID = `new-cohort-${fixture}`;
  const requestID = randomUUID();
  const cohortRef = ref(db, `cohorts/${newCohortID}`);
  const requestRef = ref(db, `cohortCreationRequests/${newCohortID}`);
  const reservationPath = reservationID(programmeID, '2100-2101', 'New rules-test cohort');
  const reservationRef = ref(db, `cohortNameReservations/${reservationPath}`);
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
      isActive: true,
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
    transaction.set(reservationRef, {
      id: reservationPath,
      cohortID: newCohortID,
      programmeID,
      academicYear: '2100-2101',
      normalizedName: 'new rules-test cohort'
    });
    transaction.update(accessRef, {
      cohortIDs: [...access.data().cohortIDs, newCohortID],
      updatedAt: createdAt
    });
  }));

  assert.equal((await privilegedRead(`cohorts/${newCohortID}`)).exists(), true);
  assert.ok((await privilegedRead(`coordinatorAccess/${coordinatorID}`))
    .data().cohortIDs.includes(newCohortID));

  const renamedReservationID = reservationID(programmeID, '2100-2101', 'Renamed rules-test cohort');
  await assertSucceeds(runTransaction(db, async transaction => {
    const [cohort, oldReservation] = await Promise.all([
      transaction.get(cohortRef),
      transaction.get(reservationRef)
    ]);
    assert.ok(cohort.exists());
    assert.ok(oldReservation.exists());
    transaction.update(cohortRef, {
      name: 'Renamed rules-test cohort',
      updatedBy: coordinatorID,
      updatedAt: serverTimestamp()
    });
    transaction.delete(reservationRef);
    transaction.set(ref(db, `cohortNameReservations/${renamedReservationID}`), {
      id: renamedReservationID,
      cohortID: newCohortID,
      programmeID,
      academicYear: '2100-2101',
      normalizedName: 'renamed rules-test cohort'
    });
  }));
  assert.equal((await privilegedRead(`cohortNameReservations/${reservationPath}`)).exists(), false);
  assert.equal((await privilegedRead(`cohortNameReservations/${renamedReservationID}`)).data().cohortID, newCohortID);

  const duplicateID = `duplicate-cohort-${fixture}`;
  const duplicateRequestID = randomUUID();
  await assertFails(runTransaction(db, async transaction => {
    const access = await transaction.get(accessRef);
    const duplicateTimestamp = serverTimestamp();
    transaction.set(ref(db, `cohortCreationRequests/${duplicateID}`), {
      id: duplicateID,
      requestID: duplicateRequestID,
      cohortID: duplicateID,
      actorID: coordinatorID,
      programmeID,
      scopeCohortID: null,
      name: 'Renamed rules-test cohort',
      academicYear: '2100-2101',
      isActive: true,
      createdAt: duplicateTimestamp
    });
    transaction.set(ref(db, `cohorts/${duplicateID}`), {
      id: duplicateID,
      programmeID,
      name: 'Renamed rules-test cohort',
      academicYear: '2100-2101',
      isActive: true,
      createdBy: coordinatorID,
      updatedBy: coordinatorID,
      createdAt: duplicateTimestamp,
      updatedAt: duplicateTimestamp
    });
    transaction.set(ref(db, `cohortNameReservations/${renamedReservationID}`), {
      id: renamedReservationID,
      cohortID: duplicateID,
      programmeID,
      academicYear: '2100-2101',
      normalizedName: 'renamed rules-test cohort'
    });
    transaction.update(accessRef, {
      cohortIDs: [...access.data().cohortIDs, duplicateID],
      updatedAt: duplicateTimestamp
    });
  }));
  assert.equal((await privilegedRead(`cohorts/${duplicateID}`)).exists(), false);

  const concurrentName = 'Concurrent duplicate cohort';
  const concurrentYear = '2102-2103';
  const concurrentReservationID = reservationID(programmeID, concurrentYear, concurrentName);
  const createConcurrentCohort = async cohortID => runTransaction(db, async transaction => {
    const access = await transaction.get(accessRef);
    const createdAt = serverTimestamp();
    transaction.set(ref(db, `cohortCreationRequests/${cohortID}`), {
      id: cohortID,
      requestID: randomUUID(),
      cohortID,
      actorID: coordinatorID,
      programmeID,
      scopeCohortID: null,
      name: concurrentName,
      academicYear: concurrentYear,
      isActive: true,
      createdAt
    });
    transaction.set(ref(db, `cohorts/${cohortID}`), {
      id: cohortID,
      programmeID,
      name: concurrentName,
      academicYear: concurrentYear,
      isActive: true,
      createdBy: coordinatorID,
      updatedBy: coordinatorID,
      createdAt,
      updatedAt: createdAt
    });
    transaction.set(ref(db, `cohortNameReservations/${concurrentReservationID}`), {
      id: concurrentReservationID,
      cohortID,
      programmeID,
      academicYear: concurrentYear,
      normalizedName: concurrentName.toLowerCase()
    });
    transaction.update(accessRef, {
      cohortIDs: [...access.data().cohortIDs, cohortID],
      updatedAt: createdAt
    });
  });
  const concurrentIDs = [
    `concurrent-cohort-a-${fixture}`,
    `concurrent-cohort-b-${fixture}`
  ];
  const concurrentResults = await Promise.allSettled(
    concurrentIDs.map(createConcurrentCohort)
  );
  assert.equal(concurrentResults.filter(result => result.status === 'fulfilled').length, 1);
  assert.equal(concurrentResults.filter(result => result.status === 'rejected').length, 1);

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
      isActive: true,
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

  const unscopedID = `unscoped-coordinator-${fixture}`;
  const unscopedCohortID = `unscoped-cohort-${fixture}`;
  const unscopedName = 'Unscoped rules-test cohort';
  const unscopedYear = '2100-2101';
  const unscopedReservationID = reservationID(programmeID, unscopedYear, unscopedName);
  await seed({
    [`users/${unscopedID}`]: {id: unscopedID, roles: ['coordinator'], status: 'active'},
    [`coordinatorAccess/${unscopedID}`]: {id: unscopedID, programmeIDs: [], cohortIDs: []}
  });
  const unscopedDB = dbFor(unscopedID);
  const unscopedBatch = writeBatch(unscopedDB);
  const unscopedTimestamp = serverTimestamp();
  unscopedBatch.set(ref(unscopedDB, `cohortCreationRequests/${unscopedCohortID}`), {
    id: unscopedCohortID, cohortID: unscopedCohortID, requestID: randomUUID(),
    actorID: unscopedID, programmeID, scopeCohortID: null, name: unscopedName,
    academicYear: unscopedYear, isActive: true, createdAt: unscopedTimestamp
  });
  unscopedBatch.set(ref(unscopedDB, `cohorts/${unscopedCohortID}`), {
    id: unscopedCohortID, programmeID, name: unscopedName, academicYear: unscopedYear,
    isActive: true, createdBy: unscopedID, updatedBy: unscopedID,
    createdAt: unscopedTimestamp, updatedAt: unscopedTimestamp
  });
  unscopedBatch.set(ref(unscopedDB, `cohortNameReservations/${unscopedReservationID}`), {
    id: unscopedReservationID, cohortID: unscopedCohortID, programmeID,
    academicYear: unscopedYear, normalizedName: unscopedName.toLowerCase()
  });
  unscopedBatch.update(ref(unscopedDB, `coordinatorAccess/${unscopedID}`), {
    cohortIDs: [unscopedCohortID], updatedAt: unscopedTimestamp
  });
  await assertFails(unscopedBatch.commit());
  assert.equal((await privilegedRead(`cohorts/${unscopedCohortID}`)).exists(), false);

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
  const oldReservation = ref(db, `cohortNameReservations/${reservationID(
    programmeID, '2099-2100', 'Registry rules test cohort'
  )}`);
  const newReservationID = reservationID(programmeID, '2101-2102', 'Updated rules-test cohort');
  await assertSucceeds(runTransaction(db, async transaction => {
    const [cohort, reservation] = await Promise.all([
      transaction.get(cohortRef),
      transaction.get(oldReservation)
    ]);
    assert.ok(cohort.exists());
    assert.ok(reservation.exists());
    transaction.update(cohortRef, {
      name: 'Updated rules-test cohort',
      academicYear: '2101-2102',
      updatedBy: coordinatorID,
      updatedAt: serverTimestamp()
    });
    transaction.delete(oldReservation);
    transaction.set(ref(db, `cohortNameReservations/${newReservationID}`), {
      id: newReservationID,
      cohortID,
      programmeID,
      academicYear: '2101-2102',
      normalizedName: 'updated rules-test cohort'
    });
  }));
  const conflictingID = reservationID(programmeID, '2099-2100', 'Out of scope cohort');
  await assertFails(runTransaction(db, async transaction => {
    transaction.update(cohortRef, {
      name: 'Out of scope cohort', academicYear: '2099-2100',
      updatedBy: coordinatorID, updatedAt: serverTimestamp()
    });
    transaction.delete(ref(db, `cohortNameReservations/${newReservationID}`));
    transaction.set(ref(db, `cohortNameReservations/${conflictingID}`), {
      id: conflictingID, cohortID, programmeID, academicYear: '2099-2100',
      normalizedName: 'out of scope cohort'
    });
  }));
  assert.equal((await privilegedRead(`cohorts/${cohortID}`)).data().name, 'Updated rules-test cohort');
  await assertSucceeds(updateDoc(cohortRef, {
    isActive: false,
    updatedBy: coordinatorID,
    updatedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(cohortRef, {
    isActive: true,
    updatedBy: coordinatorID,
    updatedAt: serverTimestamp()
  }));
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

test('cohort deactivation blocks onboarding and preserves historical records', async () => {
  const db = coordinatorDB();
  const cohortRef = ref(db, `cohorts/${cohortID}`);
  const newStudent = `inactive-student-${fixture}`;
  const newSupervisor = `inactive-supervisor-${fixture}`;
  const newStudentEmail = `${newStudent}@university.test`;
  const newSupervisorEmail = `${newSupervisor}@university.test`;
  const oldEnrollment = `studentEnrollments/history-${fixture}_${cohortID}`;
  const oldProject = `projects/history-${fixture}`;
  const oldMilestone = `milestones/history-${fixture}`;
  await registerAcademicAccount(newStudent, newStudentEmail, 'student');
  await registerAcademicAccount(newSupervisor, newSupervisorEmail, 'supervisor');
  await seed({
    [oldEnrollment]: {cohortID, studentID: `history-${fixture}`, status: 'active'},
    [oldProject]: {cohortID, title: 'Historical project', status: 'completed'},
    [oldMilestone]: {projectID: `history-${fixture}`, status: 'approved'}
  });
  const historicalPaths = [oldEnrollment, oldProject, oldMilestone];
  const before = await Promise.all(historicalPaths.map(async path => (await privilegedRead(path)).data()));
  await assertSucceeds(updateDoc(cohortRef, {
    isActive: false, updatedBy: coordinatorID, updatedAt: serverTimestamp()
  }));
  try {
    await assertFails(grantAcademicAccess(newStudent, newStudentEmail, 'student'));
    await assertFails(grantAcademicAccess(newSupervisor, newSupervisorEmail, 'supervisor'));
    assert.equal((await privilegedRead(`users/${newStudent}`)).exists(), false);
    assert.equal((await privilegedRead(`users/${newSupervisor}`)).exists(), false);
    assert.deepEqual(await Promise.all(historicalPaths.map(async path => (await privilegedRead(path)).data())), before);
  } finally {
    await assertSucceeds(updateDoc(cohortRef, {
      isActive: true, updatedBy: coordinatorID, updatedAt: serverTimestamp()
    }));
  }
  await assertSucceeds(grantAcademicAccess(newStudent, newStudentEmail, 'student'));
  await assertSucceeds(grantAcademicAccess(newSupervisor, newSupervisorEmail, 'supervisor'));
});

test('CLP draft timestamps, cohort publication query and immutable versions', async () => {
  const db = coordinatorDB();
  const draft = ref(db, `journeyTemplateDrafts/${cohortID}`);
  const id = cohortID + '_v1';
  const data = {id, cohortID, version:1, updatedBy:coordinatorID,
    semesterStartDate: Timestamp.fromMillis(1700000000000),
    stages:[{dueDate:Timestamp.fromMillis(1701000000000)}]};
  await assertSucceeds(setDoc(draft,data));
  await assertSucceeds(updateDoc(draft,{stages:[{dueDate:Timestamp.fromMillis(1702000000000)}]}));
  const saved = (await getDoc(draft)).data();
  assert.equal(saved.stages[0].dueDate.toMillis(),1702000000000);
  assert.ok(saved.semesterStartDate instanceof Timestamp);
  await assertFails(getDoc(ref(dbFor(outsideCoordinatorID),draft.path)));
  const published = ref(db, 'journeyTemplates/'+id);
  await assertSucceeds(setDoc(published,{...saved,publishedAt:serverTimestamp()}));
  const versions = client => getDocs(query(collection(client,'journeyTemplates'),
    where('cohortID','==',cohortID)));
  assert.equal((await versions(db)).docs[0].id,id);
  await assertFails(versions(dbFor(outsideCoordinatorID)));
  await assertFails(versions(dbFor(studentUID)));
  await assertFails(getDocs(collection(db,'journeyTemplates')));
  await assertFails(updateDoc(published,{version:2}));
});

test('student revocation blocks cohort and project access despite stale membership',async()=>{
  const path = 'projects/revoke-'+fixture;
  await seed({[path]:{cohortID, studentIDs:[studentUID],supervisorIDs:[],industryPartnerIDs:[]}});
  const db = dbFor(studentUID);
  const participation = `studentEnrollments/${studentUID}_${cohortID}`;
  const revoke = {status:'inactive', updatedBy:coordinatorID, updatedAt:serverTimestamp()};
  await assertSucceeds(getDoc(ref(db,path)));
  await assertFails(updateDoc(ref(db,participation),{...revoke,updatedBy:studentUID}));
  await assertSucceeds(updateDoc(ref(coordinatorDB(),participation),revoke));
  await assertFails(getDoc(ref(db,path)));
  await assertFails(getDoc(ref(db, "journeyTemplates/"+cohortID+"_v1")));
  await assertFails(getDoc(ref(db,'cohorts/'+cohortID)));
});

test('legacy supervisor grant reuses participation and sync, preserves the edited name and retries safely', async () => {
  const uid = randomUUID();
  const email = uid + '@university.test';
  const displayName = 'Updated Supervisor';
  const role = 'supervisor';
  const createdAt = Timestamp.fromMillis(1700000000000);
  const membership = 'supervisorParticipations/' + uid + '_' + cohortID;
  const sync = 'academicDirectorySync/' + uid;
  const management = 'academicAccountManagement/' + cohortID + '/accounts/' + uid;
  const directory = 'academicDirectory/' + cohortID + '/accounts/' + uid;
  const participation = {id: uid + '_' + cohortID, supervisorID: uid, cohortID, status: 'active', createdAt};
  await registerAcademicAccount(uid, email, role, true, 'University name');
  await seed({
    ['users/' + uid]: {id: uid, email, roles: [role], status: 'active', displayName, createdAt},
    [membership]: participation,
    [sync]: {id: uid, cohortIDs: [cohortID, additionalAuthorizedCohortID], lastCohortID: additionalAuthorizedCohortID},
    [management]: {id: uid, email, displayName, role, cohortID, accountStatus: 'active', isProvisioned: true, updatedAt: createdAt}
  });
  const grant = () => grantAcademicAccess(uid, email, role, cohortID, false, true, coordinatorID, {}, true);
  assert.equal(await grant(), 'access_granted');
  assert.equal(await grant(), 'already_active');
  assert.deepEqual((await privilegedRead(membership)).data(), participation);
  assert.deepEqual((await privilegedRead(sync)).data().cohortIDs, [cohortID, additionalAuthorizedCohortID]);
  assert.equal((await privilegedRead(directory)).data().displayName, displayName);
  await assertFails(updateDoc(ref(coordinatorDB(), sync), {cohortIDs: [cohortID]}));
  await assertFails(updateDoc(ref(coordinatorDB(), management), {displayName: 'Forged', updatedAt: serverTimestamp()}));
});

for (const role of ['student', 'supervisor']) {
  test(role + ' restoration requires current scope, enabled matching registry and active account', async () => {
    const uid = randomUUID();
    const email = uid + '@university.test';
    await registerAcademicAccount(uid, email, role);
    await grantAcademicAccess(uid, email, role);
    const path = (role === 'student' ? 'studentEnrollments/' : 'supervisorParticipations/') + uid + '_' + cohortID;
    const change = (status, actor = coordinatorID, extra = {}) =>
      updateDoc(ref(dbFor(actor), path), {status, updatedBy: actor, updatedAt: serverTimestamp(), ...extra});
    const original = (await privilegedRead(path)).data();
    await change('inactive');
    await assertFails(change('active', uid));
    await assertFails(change('active', outsideCoordinatorID));
    await assertFails(change('active', coordinatorID, {cohortID: additionalAuthorizedCohortID}));
    await registerAcademicAccount(uid, email, role, false);
    await assertFails(change('active'));
    await registerAcademicAccount(uid, email, role === 'student' ? 'supervisor' : 'student');
    await assertFails(change('active'));
    await registerAcademicAccount(uid, email, role);
    const user = (await privilegedRead('users/' + uid)).data();
    await seed({['users/' + uid]: {...user, status: 'suspended'}});
    await assertFails(change('active'));
    await seed({['users/' + uid]: user});
    await assertSucceeds(change('active'));
    await assertFails(change('active'));
    const restored = (await privilegedRead(path)).data();
    assert.deepEqual(restored, {...original, updatedAt: restored.updatedAt});
  });
}

test('academic supervision works without a project and is scoped to active assignments', async () => {
  const sid = 'advisor-' + fixture, uid = 'advisee-' + fixture;
  const se = sid + '@ufuq.test', ue = uid + '@ufuq.test';
  await registerAcademicAccount(sid, se, 'supervisor');
  await registerAcademicAccount(uid, ue, 'student');
  await grantAcademicAccess(sid, se, 'supervisor');
  const fields = {academicStudentName: ue, academicSupervisorID: sid, academicSupervisorName: se};
  await grantAcademicAccess(uid, ue, 'student', cohortID, false, false, coordinatorID, {}, false, fields);
  const path = 'studentEnrollments/' + uid + '_' + cohortID;
  const db = dbFor(sid);
  const roster = query(collection(db, 'studentEnrollments'), where('cohortID','==',cohortID),
    where('status','==','active'), where('academicSupervisorID','==',sid));
  assert.equal((await assertSucceeds(getDocs(roster))).size, 1);
  await assertFails(getDoc(ref(dbFor(supervisorUID), path)));
  await assertFails(updateDoc(ref(dbFor(uid), path), {academicSupervisorID: uid}));
  const patch = {...fields, updatedBy: coordinatorID, updatedAt: serverTimestamp()};
  await assertFails(updateDoc(ref(coordinatorDB(), path), {...patch, academicSupervisorID: uid}));
  await assertSucceeds(updateDoc(ref(coordinatorDB(), path), {...patch,
    academicSupervisorID:deleteField(), academicSupervisorName:deleteField(), academicStudentName:deleteField()}));
  await assertFails(getDoc(ref(db, path)));
  await assertSucceeds(updateDoc(ref(coordinatorDB(), path), patch));
  await updateDoc(ref(coordinatorDB(), 'supervisorParticipations/' + sid + '_' + cohortID),
    {status:'inactive', updatedBy: coordinatorID, updatedAt: serverTimestamp()});
  await assertFails(getDocs(roster));
  await assertFails(updateDoc(ref(coordinatorDB(), path), patch));
});

test('coordinator profile access requires a live scoped student enrolment and is read only', async () => {
  const uid = 'profile-' + fixture, email = uid + '@ufuq.test';
  await registerAcademicAccount(uid, email, 'student');
  await grantAcademicAccess(uid, email, 'student');
  const path = 'studentProfiles/' + uid;
  const own = ref(coordinatorDB(), path);
  await assertSucceeds(getDoc(own));
  await assertFails(getDoc(ref(dbFor(outsideCoordinatorID), path)));
  await assertFails(updateDoc(own, {introduction: 'Edited by coordinator'}));
  await assertSucceeds(updateDoc(ref(coordinatorDB(), 'studentEnrollments/' + uid + '_' + cohortID),
    {status:'inactive', updatedBy:coordinatorID, updatedAt:serverTimestamp()}));
  await assertFails(getDoc(own));
});
