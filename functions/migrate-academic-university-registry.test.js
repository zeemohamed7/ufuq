import {test} from 'node:test';
import assert from 'node:assert/strict';
import {buildManagementProjection, buildUniversityAccount, runMigration} from './migrate-academic-university-registry.js';

test('registry migration produces normalized email-keyed account records without cohort eligibility', () => {
  const account = buildUniversityAccount({
    uid: 'student-1',
    source: {
      id: 'student-1',
      normalizedEmail: '  STUDENT@UNIVERSITY.TEST ',
      permittedRole: 'student',
      isEnabled: true,
      eligibleCohortIDs: ['old-cohort']
    },
    displayName: '  Student One '
  });
  assert.deepEqual(account, {
    id: 'student-1',
    normalizedEmail: 'student@university.test',
    permittedRole: 'student',
    isEnabled: true,
    displayName: 'Student One'
  });
});

test('registry migration rejects malformed identities and unsupported roles', () => {
  assert.throws(() => buildUniversityAccount({
    uid: 'student-1',
    source: {id: 'different-uid', email: 'student@university.test', permittedRole: 'student', isEnabled: true}
  }));
  assert.throws(() => buildUniversityAccount({
    uid: 'student-1',
    source: {id: 'student-1', email: 'student@university.test', permittedRole: 'coordinator', isEnabled: true}
  }));
});

test('management projection migration preserves user status and limits fields', () => {
  const projection = buildManagementProjection({
    uid: 'student-1',
    cohortID: 'cohort-1',
    registry: {
      id: 'student-1',
      normalizedEmail: 'student@university.test',
      permittedRole: 'student',
      isEnabled: true,
      displayName: 'Student One'
    },
    user: {
      id: 'student-1',
      email: 'student@university.test',
      status: 'active',
      roles: ['student'],
      privateField: 'not copied'
    }
  });
  assert.deepEqual(projection, {
    id: 'student-1',
    cohortID: 'cohort-1',
    email: 'student@university.test',
    displayName: 'Student One',
    accountStatus: 'active',
    isProvisioned: true,
    role: 'student'
  });
});

test('rerunning migration preserves the registry and the synchronized user name independently', async () => {
  const id = 'student-1';
  const email = 'student@university.test';
  const legacy = {id, normalizedEmail: email, permittedRole: 'student', isEnabled: true};
  const registry = {...legacy, displayName: 'University name'};
  const user = {id, email, status: 'active', roles: ['student'], displayName: 'Chosen name'};
  const projection = {id, email, cohortID: 'one', displayName: user.displayName,
    accountStatus: 'active', isProvisioned: true, role: 'student'};
  const records = (key, path, data) => ({get: async () => ({
    size: 1, docs: [{id: key, ref: {path}, data: () => data}]
  })});
  const collections = {
    academicAccountRegistry: records(id, 'academicAccountRegistry/' + id, legacy),
    universityAccounts: records(email, 'universityAccounts/' + email, registry),
    academicDirectorySync: records(id, 'academicDirectorySync/' + id, {id, cohortIDs: ['one']})
  };
  const db = {
    collection: name => collections[name],
    collectionGroup: () => records(id, 'academicAccountManagement/one/accounts/' + id, projection),
    doc: () => ({get: async () => ({exists: true, data: () => user})})
  };
  const options = {projectID: 'demo-ufuq', db, auth: {getUser: async () => ({email})}};
  const summary = await runMigration(options);
  assert.equal(summary.universityRegistryWrites, 0);
  assert.equal(summary.managementProjectionWrites, 0);
  legacy.permittedRole = 'supervisor';
  await assert.rejects(runMigration(options), /conflicting registry/);
});
