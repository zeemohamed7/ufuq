import assert from 'node:assert/strict';
import {test} from 'node:test';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getFirestore, Timestamp} from 'firebase-admin/firestore';
import {evaluateAndCloseProject} from './project-closure.js';

const emulator = process.env.FIRESTORE_EMULATOR_HOST;

async function clearNamespace(projectId) {
  assert.match(projectId, /^demo-ufuq-closure-/);
  await fetch(`http://${emulator}/emulator/v1/projects/${projectId}/databases/(default)/documents`, {
    method: 'DELETE'
  });
}

async function seedAll(db, records) {
  const batch = db.batch();
  for (const [path, data] of Object.entries(records)) {
    batch.set(db.doc(path), data);
  }
  await batch.commit();
}

test('closes single-student project automatically once academic milestones and partner final sign-off are complete', {skip: !emulator}, async () => {
  assert.match(emulator, /^(localhost|127\.0\.0\.1):\d+$/);
  const projectId = 'demo-ufuq-closure-single';
  await clearNamespace(projectId);
  const app = initializeApp({projectId}, 'project-closure-single');
  const db = getFirestore(app);
  const stamp = Timestamp.now();

  try {
    await seedAll(db, {
      'cohorts/c1': {id: 'c1', createdBy: 'coord1', isActive: true},
      'journeyTemplates/tpl1': {
        id: 'tpl1',
        cohortID: 'c1',
        version: 1,
        publishedAt: stamp,
        stages: [{stage: 'launch'}, {stage: 'orbit'}, {stage: 'landing'}]
      },
      'projects/p1': {
        id: 'p1',
        title: 'Library seat finder',
        cohortID: 'c1',
        journeyTemplateID: 'tpl1',
        status: 'active',
        studentIDs: ['s1'],
        supervisorIDs: ['sup1'],
        industryPartnerIDs: ['ip1']
      },
      'activePlacements/s1': {projectID: 'p1'},
      'milestones/m_launch': {
        id: 'm_launch', projectID: 'p1', studentID: 's1', stage: 'launch',
        status: 'approved', currentSubmissionID: 'sub_launch'
      },
      'milestones/m_orbit': {
        id: 'm_orbit', projectID: 'p1', studentID: 's1', stage: 'orbit',
        status: 'inProgress'
      },
      'milestones/m_landing': {
        id: 'm_landing', projectID: 'p1', studentID: 's1', stage: 'landing',
        status: 'approved', currentSubmissionID: 'sub_landing'
      },
      'partnerProjectDecisions/sub_launch': {
        id: 'sub_launch', submissionID: 'sub_launch', milestoneID: 'm_launch',
        projectID: 'p1', studentID: 's1', partnerID: 'ip1', partnerName: 'Palm',
        kind: 'proposalApproval', feedback: 'Approved', proposalMilestoneID: 'm_launch', createdAt: stamp
      }
    });

    // Incomplete: orbit is still inProgress and landing lacks finalSignOff.
    const r1 = await evaluateAndCloseProject(db, 'p1');
    assert.equal(r1.status, 'incomplete');
    assert.equal((await db.doc('projects/p1').get()).get('status'), 'active');

    // Approve orbit, still missing partner finalSignOff.
    await db.doc('milestones/m_orbit').update({status: 'approved'});
    const r2 = await evaluateAndCloseProject(db, 'p1');
    assert.equal(r2.status, 'incomplete');
    assert.equal(r2.reason, 'partner-signoff-incomplete');
    assert.equal((await db.doc('projects/p1').get()).get('status'), 'active');

    // Record valid partner finalSignOff -> project closes automatically.
    await db.doc('partnerProjectDecisions/sub_landing').set({
      id: 'sub_landing', submissionID: 'sub_landing', milestoneID: 'm_landing',
      projectID: 'p1', studentID: 's1', partnerID: 'ip1', partnerName: 'Palm',
      kind: 'finalSignOff', feedback: 'Signed off', proposalMilestoneID: 'm_launch', createdAt: stamp
    });
    const r3 = await evaluateAndCloseProject(db, 'p1');
    assert.equal(r3.status, 'closed');
    assert.equal(r3.studentCount, 1);
    assert.equal(r3.notifiedCount, 4);

    const project = (await db.doc('projects/p1').get()).data();
    assert.equal(project.status, 'completed');
    assert.ok(project.completedAt);

    // All 4 roles receive one deterministic completion notification.
    for (const uid of ['s1', 'sup1', 'ip1', 'coord1']) {
      const note = await db.doc(`users/${uid}/notifications/p1_projectCompleted`).get();
      assert.equal(note.exists, true);
      assert.equal(note.get('title'), 'Project completed');
      assert.equal(note.get('destination'), 'project');
      assert.equal(note.get('recordID'), 'p1');
    }

    // Historical records and activePlacements document remain intact.
    assert.equal((await db.doc('activePlacements/s1').get()).get('projectID'), 'p1');
    assert.equal((await db.doc('partnerProjectDecisions/sub_landing').get()).get('kind'), 'finalSignOff');

    // Repeated/concurrent requests are idempotent and do not duplicate notifications.
    const r4 = await evaluateAndCloseProject(db, 'p1');
    assert.equal(r4.status, 'unchanged');
    assert.equal(r4.reason, 'not-active');
  } finally {
    await deleteApp(app);
    await clearNamespace(projectId);
  }
});

test('keeps shared multi-student project active until every student completes milestones and receives partner final sign-off', {skip: !emulator}, async () => {
  assert.match(emulator, /^(localhost|127\.0\.0\.1):\d+$/);
  const projectId = 'demo-ufuq-closure-shared';
  await clearNamespace(projectId);
  const app = initializeApp({projectId}, 'project-closure-shared');
  const db = getFirestore(app);
  const stamp = Timestamp.now();

  try {
    await seedAll(db, {
      'cohorts/c2': {id: 'c2', createdBy: 'coord2', isActive: true},
      'journeyTemplates/tpl2': {
        id: 'tpl2',
        cohortID: 'c2',
        version: 1,
        publishedAt: stamp,
        stages: [{stage: 'launch'}, {stage: 'landing'}]
      },
      'projects/p_shared': {
        id: 'p_shared',
        title: 'Network monitoring dashboard',
        cohortID: 'c2',
        journeyTemplateID: 'tpl2',
        status: 'active',
        studentIDs: ['s1', 's2'],
        supervisorIDs: ['sup1'],
        industryPartnerIDs: ['ip1']
      },
      // Student 1 fully complete + signed off
      'milestones/s1_launch': {id: 's1_launch', projectID: 'p_shared', studentID: 's1', stage: 'launch', status: 'approved', currentSubmissionID: 's1_sub_l'},
      'milestones/s1_landing': {id: 's1_landing', projectID: 'p_shared', studentID: 's1', stage: 'landing', status: 'approved', currentSubmissionID: 's1_sub_d'},
      'partnerProjectDecisions/s1_sub_l': {id: 's1_sub_l', submissionID: 's1_sub_l', milestoneID: 's1_launch', projectID: 'p_shared', studentID: 's1', partnerID: 'ip1', partnerName: 'Pearl', kind: 'proposalApproval', feedback: '', proposalMilestoneID: 's1_launch', createdAt: stamp},
      'partnerProjectDecisions/s1_sub_d': {id: 's1_sub_d', submissionID: 's1_sub_d', milestoneID: 's1_landing', projectID: 'p_shared', studentID: 's1', partnerID: 'ip1', partnerName: 'Pearl', kind: 'finalSignOff', feedback: '', proposalMilestoneID: 's1_launch', createdAt: stamp},
      // Student 2 approved academically, proposal approved, awaiting finalSignOff
      'milestones/s2_launch': {id: 's2_launch', projectID: 'p_shared', studentID: 's2', stage: 'launch', status: 'approved', currentSubmissionID: 's2_sub_l'},
      'milestones/s2_landing': {id: 's2_landing', projectID: 'p_shared', studentID: 's2', stage: 'landing', status: 'approved', currentSubmissionID: 's2_sub_d'},
      'partnerProjectDecisions/s2_sub_l': {id: 's2_sub_l', submissionID: 's2_sub_l', milestoneID: 's2_launch', projectID: 'p_shared', studentID: 's2', partnerID: 'ip1', partnerName: 'Pearl', kind: 'proposalApproval', feedback: '', proposalMilestoneID: 's2_launch', createdAt: stamp}
    });

    // Must remain active while s2 awaits finalSignOff.
    const beforeS2 = await evaluateAndCloseProject(db, 'p_shared');
    assert.equal(beforeS2.status, 'incomplete');
    assert.deepEqual(beforeS2.incompleteStudentIDs, ['s2']);
    assert.equal((await db.doc('projects/p_shared').get()).get('status'), 'active');

    // Forged/unassigned partner ID must NOT close the project.
    await db.doc('partnerProjectDecisions/s2_sub_d').set({
      id: 's2_sub_d', submissionID: 's2_sub_d', milestoneID: 's2_landing',
      projectID: 'p_shared', studentID: 's2', partnerID: 'unassigned_partner', partnerName: 'Other',
      kind: 'finalSignOff', feedback: '', proposalMilestoneID: 's2_launch', createdAt: stamp
    });
    const badPartner = await evaluateAndCloseProject(db, 'p_shared');
    assert.equal(badPartner.status, 'incomplete');
    assert.equal((await db.doc('projects/p_shared').get()).get('status'), 'active');

    // Replace with valid assigned partner sign-off for s2 -> concurrent calls close cleanly once.
    await db.doc('partnerProjectDecisions/s2_sub_d').update({partnerID: 'ip1'});
    const results = await Promise.all([
      evaluateAndCloseProject(db, 'p_shared'),
      evaluateAndCloseProject(db, 'p_shared')
    ]);
    assert.deepEqual(results.map(r => r.status).sort(), ['closed', 'unchanged']);
    assert.equal((await db.doc('projects/p_shared').get()).get('status'), 'completed');

    for (const uid of ['s1', 's2', 'sup1', 'ip1', 'coord2']) {
      const note = await db.doc(`users/${uid}/notifications/p_shared_projectCompleted`).get();
      assert.equal(note.exists, true);
    }
  } finally {
    await deleteApp(app);
    await clearNamespace(projectId);
  }
});
