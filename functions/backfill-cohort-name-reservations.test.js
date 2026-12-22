import {test} from 'node:test';
import assert from 'node:assert/strict';
import {planReservations, reservationForCohort, runMigration} from './backfill-cohort-name-reservations.js';

const cohort = (id, name = 'Autumn') => ({
  id, data: {id, programmeID: 'programme', name, academicYear: '2026-2027'}
});

test('plans only missing reservations and preserves matching ones', () => {
  const first = cohort('one');
  const second = cohort('two', 'Spring');
  const existing = reservationForCohort(first.id, first.data);
  assert.deepEqual(planReservations([first, second], [{id: existing.id, data: existing}]),
    [reservationForCohort(second.id, second.data)]);
});

test('rejects duplicate names, mismatched reservations and unsafe legacy data', () => {
  assert.throws(() => planReservations([cohort('one'), cohort('two', ' autumn ')], []), /Duplicate/);
  const item = cohort('one');
  const desired = reservationForCohort(item.id, item.data);
  assert.throws(() => planReservations([item], [{id: desired.id, data: {...desired, cohortID: 'other'}}]),
    /Conflicting/);
  assert.throws(() => reservationForCohort('one', {...item.data, academicYear: ' 2026-2027 '}), /Invalid/);
  assert.throws(() => reservationForCohort('one', {...item.data, name: 'invalid/name'}), /Invalid/);
  assert.throws(() => reservationForCohort('one', {...item.data, programmeID: 'invalid id'}), /Invalid/);
  assert.throws(() => reservationForCohort('one', {...item.data, name: 'İ'.repeat(120)}), /Invalid/);
});

test('dry run does not write, apply is repeatable and changed cohorts are rejected', async () => {
  const records = {
    cohorts: new Map([['one', cohort('one').data]]),
    cohortNameReservations: new Map()
  };
  const ref = (collection, id) => ({collection, id});
  const db = {
    collection(name) {
      return {
        doc: id => ref(name, id),
        get: async () => ({
          size: records[name].size,
          docs: [...records[name]].map(([id, data]) => ({id, data: () => data}))
        })
      };
    },
    async runTransaction(work) {
      const staged = [];
      const result = await work({
        get: async target => ({
          id: target.id, exists: records[target.collection].has(target.id),
          data: () => records[target.collection].get(target.id)
        }),
        create: (target, data) => staged.push({target, data})
      });
      for (const {target, data} of staged) records[target.collection].set(target.id, data);
      return result;
    }
  };
  const options = {projectID: 'demo-ufuq', db};
  assert.equal((await runMigration(options)).missingReservations, 1);
  assert.equal(records.cohortNameReservations.size, 0);
  assert.equal((await runMigration({...options, apply: true})).applied, 1);
  assert.equal((await runMigration({...options, apply: true})).applied, 0);

  records.cohortNameReservations.clear();
  const original = db.runTransaction;
  db.runTransaction = async work => {
    records.cohorts.set('one', cohort('one', 'Changed').data);
    return original(work);
  };
  await assert.rejects(runMigration({...options, apply: true}), /changed during migration/);
  assert.equal(records.cohortNameReservations.size, 0);
});
