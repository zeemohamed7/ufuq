import {test} from 'node:test';
import assert from 'node:assert/strict';
import {buildManagementProjection, buildUniversityAccount} from './migrate-academic-university-registry.js';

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
