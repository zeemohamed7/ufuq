import assert from 'node:assert/strict';
import {test} from 'node:test';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getFirestore, Timestamp} from 'firebase-admin/firestore';
import {provisionAcceptedPlacement} from './accepted-placement.js';

const emulator = process.env.FIRESTORE_EMULATOR_HOST;
test('provisions one active placement and preserves an existing workspace', {skip: !emulator}, async () => {
  assert.match(emulator, /^(localhost|127\.0\.0\.1):\d+$/);
  const app = initializeApp({projectId: 'demo-ufuq-placement'}, 'accepted-placement-test');
  const db = getFirestore(app);
  const stamp = Timestamp.now();
  const id = 'student_placement';
  const records = {
    ['applications/' + id]: {id, studentID: 'student', opportunityID: 'placement', status: 'offered'},
    'users/student': {id: 'student', status: 'active', roles: ['student']},
    'users/partner': {id: 'partner', status: 'active', roles: ['industryPartner']},
    'studentProfiles/student': {id: 'student', cohortID: 'cohort'},
    'studentEnrollments/student_cohort': {studentID: 'student', cohortID: 'cohort', programmeID: 'programme', status: 'active'},
    'cohorts/cohort': {id: 'cohort', programmeID: 'programme', isActive: true},
    'opportunities/placement': {id: 'placement', publisherID: 'partner', contactIDs: ['second'], title: 'Placement', status: 'closed'}
  };

  try {
    const seed = db.batch();
    for (const [path, data] of Object.entries(records)) seed.set(db.doc(path), data);
    await seed.commit();
    assert.equal((await provisionAcceptedPlacement(db, id)).status, 'ineligible');
    await db.doc('applications/' + id).update({status: 'accepted'});
    assert.deepEqual(await provisionAcceptedPlacement(db, id),
      {status: 'blocked', reason: 'published-journey-unavailable'});
    assert.equal((await db.doc('projects/' + id).get()).exists, false);
    assert.equal((await db.doc('projectMemberships/' + id).get()).exists, false);

    for (const version of [1, 2]) {
      const templateID = 'cohort_v' + version;
      await db.doc('journeyTemplates/' + templateID).set({
        id: templateID, cohortID: 'cohort', version, publishedAt: stamp, stages: [{stage: 'launch'}]
      });
    }
    const results = await Promise.all(Array.from({length: 2}, () => provisionAcceptedPlacement(db, id)));
    assert.deepEqual(results.map(item => item.status).sort(), ['created', 'existing']);
    const project = (await db.doc('projects/' + id).get()).data();
    assert.equal(project.status, 'active');
    assert.equal(project.journeyTemplateID, 'cohort_v2');
    assert.deepEqual(project.studentIDs, ['student']);
    assert.deepEqual(project.industryPartnerIDs, ['partner','second']);
    const membership = (await db.doc('projectMemberships/' + id).get()).data();
    assert.equal(membership.projectID, id);
    assert.equal(membership.applicationID, id);

    await db.doc('projects/' + id).update({status: 'completed'});
    assert.equal((await provisionAcceptedPlacement(db, id)).status, 'existing');
    assert.equal((await db.doc('projects/' + id).get()).get('status'), 'completed');
  } finally {
    await deleteApp(app);
  }
});
