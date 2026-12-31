import {test} from 'node:test';
import assert from 'node:assert/strict';
import {buildDemo} from './demo-data.mjs';
import {validateDemo} from './demo-validation.mjs';
import {checkExistingDemoAccounts} from './demo-reset.mjs';

const seed = buildDemo('-validation');
const copy = () => new Map(structuredClone([...seed.records]));

test('advanced journeys have both proposal approvals, completed Maryam has eight skills and five awards', () => {
  assert.deepEqual(validateDemo(seed.records), {projects:8,partnerApprovals:10,awards:13});
});

test('later submissions cannot survive a missing partner or supervisor proposal approval', () => {
  for (const collection of ['partnerProjectDecisions','submissionReviews']) {
    const records = copy(); records.delete(collection + '/hiba_sensors_stage_0_v1');
    assert.throws(() => validateDemo(records), /proposal approval|academic approval/);
  }
});

test('both proposal approvals must precede the first reflection', () => {
  for (const collection of ['partnerProjectDecisions','submissionReviews']) {
    const records = copy();
    records.get(collection + '/hiba_sensors_stage_0_v1').createdAt = new Date();
    assert.throws(() => validateDemo(records), /before both proposal approvals/);
  }
});

test('a completed project needs final academic approval and partner sign-off', () => {
  for (const collection of ['partnerProjectDecisions','submissionReviews']) {
    const records = copy(); records.delete(collection + '/maryam_archive_stage_6_v1');
    assert.throws(() => validateDemo(records), /academic approval|missing partner approval/);
  }
});

test('awards and verified skills require membership in an active or completed project', () => {
  const records = copy(); records.get('projects/opportunity_archive').studentIDs = ['yusuf'];
  assert.throws(() => validateDemo(records), /Missing ongoing\/completed project/);
});

test('award evidence must belong to its recipient, not another teammate', () => {
  const records = copy();
  records.get('users/maryam/achievements/firstProjectCompleted_opportunity_archive').supportingReviewIDs = ['yusuf_archive_stage_6_v1'];
  assert.throws(() => validateDemo(records), /Wrong award evidence/);
});

test('partner sign-off cannot predate final academic approval', () => {
  const records = copy(); records.get('partnerProjectDecisions/maryam_archive_stage_6_v1').createdAt = new Date(0);
  assert.throws(() => validateDemo(records), /predates academic approval/);
});

test('missing demo identities require explicit opt-in and existing UID conflicts stop the reset', async () => {
  const demo = {users:[{uid:'present',email:'present@ufuq.test'},{uid:'missing',email:'missing@ufuq.test'}]};
  const missingError = () => Object.assign(Error('Missing'),{code:'auth/user-not-found'});
  const auth = {
    async getUser(uid) { if(uid === 'missing') throw missingError(); return {email:'present@ufuq.test',disabled:false}; },
    async getUserByEmail() { throw missingError(); }
  };
  await assert.rejects(checkExistingDemoAccounts(auth,demo), /Missing/);
  assert.deepEqual(await checkExistingDemoAccounts(auth,demo,{allowMissing:true}),[demo.users[1]]);
  auth.getUserByEmail = async () => ({uid:'other-uid'});
  await assert.rejects(checkExistingDemoAccounts(auth,demo,{allowMissing:true}), /another UID/);
});
