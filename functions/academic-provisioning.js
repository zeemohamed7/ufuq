import {createHash, randomBytes} from 'node:crypto';
import {FieldValue} from 'firebase-admin/firestore';
import {HttpsError} from 'firebase-functions/v2/https';

const MAX_EMAILS = 50;
const MAX_SCOPE_COHORTS = 200;
const ACADEMIC_ROLES = new Set(['student', 'supervisor']);
const DEVELOPMENT_TEST_PASSWORD = '123456';

const sha256 = value => createHash('sha256').update(value).digest('hex');
const trimmedString = (value, maxLength) =>
  typeof value === 'string' && value.trim().length > 0 && value.trim().length <= maxLength
    ? value.trim()
    : null;

export function initialPasswordForNewAccount(environment = process.env) {
  const isDemoEmulator = environment.FUNCTIONS_EMULATOR === 'true' &&
    environment.GCLOUD_PROJECT === 'demo-ufuq' &&
    Boolean(environment.FIREBASE_AUTH_EMULATOR_HOST) &&
    Boolean(environment.FIRESTORE_EMULATOR_HOST);
  return isDemoEmulator
    ? DEVELOPMENT_TEST_PASSWORD
    : randomBytes(32).toString('base64url');
}

export function normalizeEmail(value) {
  if (typeof value !== 'string') return null;
  const email = value.trim().toLowerCase();
  return email.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ? email : null;
}

function requestDocumentID(uid, requestID) {
  return sha256(`${uid}:${requestID}`);
}

function requestHash(parts) {
  return sha256(JSON.stringify(parts));
}

function requireRequestID(value) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError('invalid-argument', 'A valid request ID is required.');
  }
  return value;
}

async function coordinatorContext(db, uid) {
  const [accountSnapshot, accessSnapshot] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`coordinatorAccess/${uid}`).get()
  ]);
  const account = accountSnapshot.data();
  const access = accessSnapshot.data();
  if (!accountSnapshot.exists || account?.id !== uid || account.status !== 'active' ||
      !Array.isArray(account.roles) || !account.roles.includes('coordinator') ||
      !accessSnapshot.exists || !Array.isArray(access?.cohortIDs)) {
    throw new HttpsError('permission-denied', 'Active coordinator access is required.');
  }
  return {account, access};
}

function requireCoordinator(request) {
  if (!request.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Sign in with a coordinator account.');
  }
  return request.auth.uid;
}

async function ensureBoundRequest(db, ref, uid, payloadHash, extraFields = {}) {
  await db.runTransaction(async transaction => {
    const snapshot = await transaction.get(ref);
    if (snapshot.exists) {
      const saved = snapshot.data();
      if (saved.actorID !== uid || saved.payloadHash !== payloadHash) {
        throw new HttpsError('failed-precondition', 'This request ID was already used for different input.');
      }
      return;
    }
    transaction.create(ref, {
      actorID: uid,
      payloadHash,
      ...extraFields,
      createdAt: FieldValue.serverTimestamp()
    });
  });
}

function validProgrammeID(value) {
  return typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value);
}

async function transactionCanManageProgramme(transaction, db, access, programmeID) {
  if (access.programmeIDs?.includes(programmeID)) return true;
  if (access.cohortIDs.length > MAX_SCOPE_COHORTS) return false;
  const refs = access.cohortIDs
    .filter(id => typeof id === 'string' && id.length > 0 && !id.includes('/'))
    .map(id => db.doc(`cohorts/${id}`));
  for (const ref of refs) {
    const snapshot = await transaction.get(ref);
    if (snapshot.exists && snapshot.data()?.programmeID === programmeID) return true;
  }
  return false;
}

export function createAcademicProvisioningHandlers({auth, db}) {
  async function createCohort(request) {
    const uid = requireCoordinator(request);
    const requestID = requireRequestID(request.data?.requestID);
    const programmeID = request.data?.programmeID;
    const name = trimmedString(request.data?.name, 120);
    const academicYear = trimmedString(request.data?.academicYear, 32);
    if (!validProgrammeID(programmeID) || !name || !academicYear) {
      throw new HttpsError('invalid-argument', 'Programme, cohort name and academic year are required.');
    }

    const payloadHash = requestHash([programmeID, name, academicYear]);
    const requestRef = db.doc(`cohortCreationRequests/${requestDocumentID(uid, requestID)}`);
    const cohortRef = db.collection('cohorts').doc();
    const result = await db.runTransaction(async transaction => {
      const accountRef = db.doc(`users/${uid}`);
      const accessRef = db.doc(`coordinatorAccess/${uid}`);
      const programmeRef = db.doc(`programmes/${programmeID}`);
      const [accountSnapshot, accessSnapshot, programmeSnapshot, requestSnapshot] = await Promise.all([
        transaction.get(accountRef),
        transaction.get(accessRef),
        transaction.get(programmeRef),
        transaction.get(requestRef)
      ]);
      const account = accountSnapshot.data();
      const currentAccess = accessSnapshot.data();
      const programme = programmeSnapshot.data();
      if (!accountSnapshot.exists || account?.id !== uid || account.status !== 'active' ||
          !Array.isArray(account.roles) || !account.roles.includes('coordinator') ||
          !accessSnapshot.exists || !Array.isArray(currentAccess?.cohortIDs)) {
        throw new HttpsError('permission-denied', 'Active coordinator access is required.');
      }
      if (!programmeSnapshot.exists || programme?.id !== programmeID || programme.isActive !== true) {
        throw new HttpsError('not-found', 'The selected programme is not active.');
      }
      if (requestSnapshot.exists) {
        const saved = requestSnapshot.data();
        if (saved.actorID !== uid || saved.payloadHash !== payloadHash) {
          throw new HttpsError('failed-precondition', 'This request ID was already used for different input.');
        }
        if (!currentAccess.cohortIDs.includes(saved.cohortID)) {
          throw new HttpsError('permission-denied', 'Coordinator access to this cohort is no longer active.');
        }
        const savedCohort = await transaction.get(db.doc(`cohorts/${saved.cohortID}`));
        if (!savedCohort.exists) {
          throw new HttpsError('failed-precondition', 'The requested cohort no longer exists.');
        }
        return {cohortID: saved.cohortID, status: 'already_created'};
      }

      const authorized = await transactionCanManageProgramme(transaction, db, currentAccess, programmeID);
      if (!authorized) {
        throw new HttpsError('permission-denied', 'You are not authorized to create cohorts for this programme.');
      }

      const timestamp = FieldValue.serverTimestamp();
      transaction.create(cohortRef, {
        id: cohortRef.id,
        programmeID,
        name,
        academicYear,
        isActive: true,
        createdBy: uid,
        updatedBy: uid,
        createdAt: timestamp,
        updatedAt: timestamp
      });
      transaction.update(accessRef, {
        cohortIDs: [...new Set([...currentAccess.cohortIDs, cohortRef.id])],
        updatedAt: timestamp
      });
      transaction.create(requestRef, {
        actorID: uid,
        payloadHash,
        cohortID: cohortRef.id,
        createdAt: timestamp
      });
      return {cohortID: cohortRef.id, status: 'created'};
    });

    return result;
  }

  async function provisionAcademicAccounts(request) {
    const uid = requireCoordinator(request);
    const requestID = requireRequestID(request.data?.requestID);
    const role = request.data?.role;
    const cohortID = request.data?.cohortID;
    const emails = request.data?.emails;
    if (!ACADEMIC_ROLES.has(role) || typeof cohortID !== 'string' ||
        !/^[A-Za-z0-9_-]{1,128}$/.test(cohortID) ||
        !Array.isArray(emails) || emails.length === 0 || emails.length > MAX_EMAILS ||
        emails.some(email => typeof email !== 'string' || email.length > 254)) {
      throw new HttpsError('invalid-argument', 'Provide a student or supervisor role, cohort and 1–50 email addresses.');
    }

    const {access} = await coordinatorContext(db, uid);
    if (!access.cohortIDs.includes(cohortID)) {
      throw new HttpsError('permission-denied', 'You are not authorized for this cohort.');
    }
    const cohortSnapshot = await db.doc(`cohorts/${cohortID}`).get();
    const cohort = cohortSnapshot.data();
    if (!cohortSnapshot.exists || cohort?.id !== cohortID || cohort.isActive !== true ||
        !validProgrammeID(cohort.programmeID)) {
      throw new HttpsError('failed-precondition', 'The selected cohort is not active or is invalid.');
    }
    const programmeSnapshot = await db.doc(`programmes/${cohort.programmeID}`).get();
    const programme = programmeSnapshot.data();
    if (!programmeSnapshot.exists || programme?.id !== cohort.programmeID || programme.isActive !== true) {
      throw new HttpsError('failed-precondition', 'The cohort programme is not active.');
    }

    const normalizedEmails = emails.map(email => normalizeEmail(email) ?? email.trim().toLowerCase());
    const payloadHash = requestHash([role, cohortID, normalizedEmails]);
    const batchRef = db.doc(`accountProvisioningRequests/${requestDocumentID(uid, requestID)}`);
    await ensureBoundRequest(db, batchRef, uid, payloadHash, {role, cohortID});

    const seen = new Set();
    const results = [];
    for (let index = 0; index < emails.length; index += 1) {
      const email = normalizeEmail(emails[index]);
      if (!email) {
        results.push({email: emails[index], status: 'failed', errorCode: 'invalid_email',
          message: 'Enter a valid email address.'});
        continue;
      }
      if (seen.has(email)) {
        results.push({email, status: 'failed', errorCode: 'duplicate_email',
          message: 'This email appears more than once.'});
        continue;
      }
      seen.add(email);
      try {
        results.push(await provisionOne({
          auth, db, uid, email, role, cohort, programme
        }));
      } catch (error) {
        const conflict = error instanceof HttpsError &&
          ['failed-precondition', 'permission-denied', 'already-exists'].includes(error.code);
        results.push({
          email,
          status: 'failed',
          errorCode: conflict ? 'account_conflict' : 'provisioning_failed',
          message: conflict
            ? 'This account has conflicting or inactive Ufuq records.'
            : 'Provisioning failed. Retry this email or contact your coordinator.'
        });
      }
    }
    return {requestID, results};
  }

  async function updateCohort(request) {
    const uid = requireCoordinator(request);
    const requestID = requireRequestID(request.data?.requestID);
    const cohortID = request.data?.cohortID;
    const name = trimmedString(request.data?.name, 120);
    const academicYear = trimmedString(request.data?.academicYear, 32);
    const isActive = request.data?.isActive;
    if (typeof cohortID !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(cohortID) ||
        !name || !academicYear || typeof isActive !== 'boolean') {
      throw new HttpsError('invalid-argument', 'A cohort, name, academic year and active state are required.');
    }

    const payloadHash = requestHash([cohortID, name, academicYear, isActive]);
    const requestRef = db.doc(`cohortUpdateRequests/${requestDocumentID(uid, requestID)}`);
    const cohortRef = db.doc(`cohorts/${cohortID}`);
    return db.runTransaction(async transaction => {
      const accountRef = db.doc(`users/${uid}`);
      const accessRef = db.doc(`coordinatorAccess/${uid}`);
      const [accountSnapshot, accessSnapshot, cohortSnapshot, requestSnapshot] = await Promise.all([
        transaction.get(accountRef),
        transaction.get(accessRef),
        transaction.get(cohortRef),
        transaction.get(requestRef)
      ]);
      const account = accountSnapshot.data();
      const access = accessSnapshot.data();
      const cohort = cohortSnapshot.data();
      if (!accountSnapshot.exists || account?.id !== uid || account.status !== 'active' ||
          !Array.isArray(account.roles) || !account.roles.includes('coordinator') ||
          !accessSnapshot.exists || !Array.isArray(access?.cohortIDs) ||
          !access.cohortIDs.includes(cohortID)) {
        throw new HttpsError('permission-denied', 'Coordinator access to this cohort is required.');
      }
      if (!cohortSnapshot.exists || cohort?.id !== cohortID) {
        throw new HttpsError('not-found', 'The selected cohort does not exist.');
      }
      if (requestSnapshot.exists) {
        const saved = requestSnapshot.data();
        if (saved.actorID !== uid || saved.payloadHash !== payloadHash) {
          throw new HttpsError('failed-precondition', 'This request ID was already used for different input.');
        }
        return {cohortID, status: 'already_updated'};
      }

      const timestamp = FieldValue.serverTimestamp();
      transaction.update(cohortRef, {
        name,
        academicYear,
        isActive,
        updatedBy: uid,
        updatedAt: timestamp
      });
      transaction.create(requestRef, {
        actorID: uid,
        payloadHash,
        cohortID,
        createdAt: timestamp
      });
      return {cohortID, status: 'updated'};
    });
  }

  return {createCohort, updateCohort, provisionAcademicAccounts};
}

async function provisionOne({auth, db, uid, email, role, cohort, programme}) {
  let authUser;
  let createdAuthUser = false;
  try {
    authUser = await auth.getUserByEmail(email);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    try {
      authUser = await auth.createUser({
        email,
        password: initialPasswordForNewAccount(),
        emailVerified: true
      });
      createdAuthUser = true;
    } catch (creationError) {
      if (creationError.code !== 'auth/email-already-exists') throw creationError;
      authUser = await auth.getUserByEmail(email);
    }
  }

  if (authUser.uid === uid || authUser.disabled) {
    throw new HttpsError('failed-precondition', 'Self-provisioning and disabled accounts are not allowed.');
  }

  const accountRef = db.doc(`users/${authUser.uid}`);
  const partnerRegistrationRef = db.doc(`industryPartnerRegistrations/${authUser.uid}`);
  const partnerProfileRef = db.doc(`industryPartnerProfiles/${authUser.uid}`);
  const studentProfileRef = db.doc(`studentProfiles/${authUser.uid}`);
  const relationshipCollection = role === 'student' ? 'studentEnrollments' : 'supervisorParticipations';
  const relationshipRef = db.doc(`${relationshipCollection}/${authUser.uid}_${cohort.id}`);

  const outcome = await db.runTransaction(async transaction => {
    const coordinatorRef = db.doc(`users/${uid}`);
    const coordinatorAccessRef = db.doc(`coordinatorAccess/${uid}`);
    const cohortRef = db.doc(`cohorts/${cohort.id}`);
    const programmeRef = db.doc(`programmes/${programme.id}`);
    const [coordinatorSnapshot, coordinatorAccessSnapshot, cohortSnapshot, programmeSnapshot,
      accountSnapshot, partnerRegistrationSnapshot, partnerProfileSnapshot, profileSnapshot,
      relationshipSnapshot] = await Promise.all([
      transaction.get(coordinatorRef),
      transaction.get(coordinatorAccessRef),
      transaction.get(cohortRef),
      transaction.get(programmeRef),
      transaction.get(accountRef),
      transaction.get(partnerRegistrationRef),
      transaction.get(partnerProfileRef),
      role === 'student' ? transaction.get(studentProfileRef) : Promise.resolve(null),
      transaction.get(relationshipRef)
    ]);
    const coordinator = coordinatorSnapshot.data();
    const coordinatorAccess = coordinatorAccessSnapshot.data();
    const currentCohort = cohortSnapshot.data();
    const currentProgramme = programmeSnapshot.data();
    if (!coordinatorSnapshot.exists || coordinator?.id !== uid || coordinator.status !== 'active' ||
        !Array.isArray(coordinator.roles) || !coordinator.roles.includes('coordinator') ||
        !coordinatorAccessSnapshot.exists || !Array.isArray(coordinatorAccess?.cohortIDs) ||
        !coordinatorAccess.cohortIDs.includes(cohort.id)) {
      throw new HttpsError('permission-denied', 'Coordinator access to this cohort is no longer active.');
    }
    if (!cohortSnapshot.exists || currentCohort?.id !== cohort.id ||
        currentCohort.isActive !== true || currentCohort.programmeID !== programme.id ||
        !programmeSnapshot.exists || currentProgramme?.id !== programme.id ||
        currentProgramme.isActive !== true) {
      throw new HttpsError('failed-precondition', 'The cohort or programme is no longer active.');
    }

    if (partnerRegistrationSnapshot.exists || partnerProfileSnapshot.exists) {
      throw new HttpsError('failed-precondition', 'Industry-partner identities cannot be provisioned as academic accounts.');
    }

    const now = FieldValue.serverTimestamp();
    let changed = createdAuthUser;
    let createdUfuqAccount = false;
    if (accountSnapshot.exists) {
      const account = accountSnapshot.data();
      if (account?.id !== authUser.uid || account.email?.trim().toLowerCase() !== email ||
          account.status !== 'active' || !Array.isArray(account.roles) ||
          account.roles.some(existingRole => typeof existingRole !== 'string') ||
          account.roles.includes('industryPartner')) {
        throw new HttpsError('failed-precondition', 'The existing account is inactive or incompatible.');
      }
      if (!account.roles.includes(role)) {
        transaction.update(accountRef, {roles: [...new Set([...account.roles, role])], updatedAt: now});
        changed = true;
      }
    } else {
      transaction.create(accountRef, {
        id: authUser.uid,
        email,
        roles: [role],
        status: 'active',
        createdAt: now,
        updatedAt: now
      });
      changed = true;
      createdUfuqAccount = true;
    }

    if (role === 'student') {
      if (profileSnapshot.exists) {
        const profile = profileSnapshot.data();
        if (profile?.id !== authUser.uid || profile.cohortID !== cohort.id ||
            (profile.programmeID && profile.programmeID !== programme.id) ||
            (!profile.programmeID && profile.programme !== programme.name)) {
          throw new HttpsError('failed-precondition', 'The existing student profile belongs to a different cohort or programme.');
        }
        if (!profile.programmeID) {
          transaction.update(studentProfileRef, {programmeID: programme.id});
          changed = true;
        }
      } else {
        transaction.create(studentProfileRef, {
          id: authUser.uid,
          programme: programme.name,
          programmeID: programme.id,
          cohortID: cohort.id,
          contactEmail: email,
          introduction: '',
          interests: [],
          skills: [],
          developmentGoal: null,
          cv: null,
          recommendationConsent: false,
          updatedAt: now
        });
        changed = true;
      }
    }

    if (relationshipSnapshot.exists) {
      const relationship = relationshipSnapshot.data();
      const expectedRoleID = role === 'student' ? relationship.studentID : relationship.supervisorID;
      if (relationship.id !== relationshipRef.id || expectedRoleID !== authUser.uid ||
          relationship.cohortID !== cohort.id || relationship.programmeID !== programme.id ||
          relationship.status !== 'active') {
        throw new HttpsError('failed-precondition', 'The existing participation record is inactive or incompatible.');
      }
    } else if (role === 'student') {
      transaction.create(relationshipRef, {
        id: relationshipRef.id,
        studentID: authUser.uid,
        programmeID: programme.id,
        cohortID: cohort.id,
        status: 'active',
        createdBy: uid,
        updatedBy: uid,
        createdAt: now,
        updatedAt: now
      });
      changed = true;
    } else {
      transaction.create(relationshipRef, {
        id: relationshipRef.id,
        supervisorID: authUser.uid,
        cohortID: cohort.id,
        status: 'active',
        createdBy: uid,
        updatedBy: uid,
        createdAt: now,
        updatedAt: now
      });
      changed = true;
    }

    if (createdAuthUser) return 'created';
    if (createdUfuqAccount) return 'linked_existing_auth';
    return changed ? 'updated' : 'already_provisioned';
  });

  return {email, status: outcome};
}
