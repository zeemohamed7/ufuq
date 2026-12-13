import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildProjection, collectPairs, normalizeEmail, projectionMatches } from './backfill-academic-account-management.js';

test('normalizes and validates email values', () => {
  assert.equal(normalizeEmail('  Person@Example.COM '), 'person@example.com');
  assert.equal(normalizeEmail('not-an-email'), null);
});

test('builds a provisioned projection without unrelated fields', () => {
  const result = buildProjection({uid: 'u', cohortID: 'c', registry: {
    id: 'u', normalizedEmail: 'person@example.com', eligibleCohortIDs: ['c']
  }, user: {id: 'u', email: ' PERSON@example.com ', displayName: ' Person ', status: 'active', roles: ['student'], private: 'omit'}});
  assert.deepEqual(result, {id: 'u', cohortID: 'c', email: 'person@example.com', displayName: 'Person', accountStatus: 'active', isProvisioned: true, roles: ['student']});
});

test('builds an unprovisioned registry projection when the user is missing', () => {
  assert.deepEqual(buildProjection({uid: 'u', cohortID: 'c', registry: {
    id: 'u', normalizedEmail: 'person@example.com', eligibleCohortIDs: ['c']
  }}), {id: 'u', cohortID: 'c', email: 'person@example.com', displayName: 'person@example.com', accountStatus: 'unprovisioned', isProvisioned: false, roles: []});
});

test('rejects malformed users and registry email mismatches', () => {
  const registry = {id: 'u', normalizedEmail: 'person@example.com', eligibleCohortIDs: ['c']};
  assert.throws(() => buildProjection({uid: 'u', cohortID: 'c', registry, user: {id: 'other', email: 'person@example.com', status: 'active', roles: []}}), /malformed user/);
  assert.throws(() => buildProjection({uid: 'u', cohortID: 'c', registry, user: {id: 'u', email: 'person@example.com', status: 'unknown', roles: []}}), /malformed user/);
  assert.throws(() => buildProjection({uid: 'u', cohortID: 'c', registry, user: {id: 'u', email: 'other@example.com', status: 'active', roles: []}}), /mismatch/);
});

test('unions registry and directory-sync pairs idempotently', () => {
  const registry = [{id: 'u', data: () => ({id: 'u', eligibleCohortIDs: ['c']})}];
  const sync = [{id: 'u', data: () => ({id: 'u', cohortIDs: ['c', 'd']})}];
  assert.deepEqual(collectPairs(registry, sync).map(pair => `${pair.cohortID}/${pair.uid}`), ['c/u', 'd/u']);
});

test('already-correct projection is skipped while a conflicting one is not', () => {
  const desired = {id: 'u', cohortID: 'c', email: 'person@example.com', displayName: 'Person', accountStatus: 'active', isProvisioned: true, roles: ['student']};
  assert.equal(projectionMatches({...desired, updatedAt: {seconds: 1}}, desired), true);
  assert.equal(projectionMatches({...desired, accountStatus: 'suspended'}, desired), false);
});
