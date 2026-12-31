import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,getDoc,setDoc,writeBatch,serverTimestamp,Timestamp,Bytes} from 'firebase/firestore';

let env;
const stamp = Timestamp.fromMillis(1700000000000);
const db = uid => env.authenticatedContext(uid).firestore();
const read = (uid, path) => getDoc(doc(db(uid), path));
const seed = records => env.withSecurityRulesDisabled(async ctx => {
  for (const [path, data] of Object.entries(records)) {
    await setDoc(doc(ctx.firestore(), path), data);
  }
});

before(async () => {
  const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST || '').split(':');
  assert.ok(['127.0.0.1', 'localhost'].includes(host));
  env = await initializeTestEnvironment({
    projectId: 'demo-ufuq-supervisor-reviews',
    firestore: {
      host,
      port: Number(port),
      rules: await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules', 'utf8')
    }
  });
  await seed({
    'users/s': {id: 's', status: 'active', roles: ['student']},
    'users/t': {id: 't', status: 'active', roles: ['supervisor']},
    'users/t2': {id: 't2', status: 'active', roles: ['supervisor']},
    'users/tInactive': {id: 'tInactive', status: 'active', roles: ['supervisor']},
    'users/ip': {id: 'ip', status: 'active', roles: ['industryPartner']},
    'users/c': {id: 'c', status: 'active', roles: ['coordinator']},
    'coordinatorAccess/c': {cohortIDs: ['cohort1']},
    'studentEnrollments/s_cohort1': {studentID: 's', cohortID: 'cohort1', status: 'active'},
    'supervisorParticipations/t_cohort1': {supervisorID: 't', cohortID: 'cohort1', status: 'active'},
    'supervisorParticipations/t2_cohort1': {supervisorID: 't2', cohortID: 'cohort1', status: 'active'},
    'supervisorParticipations/tInactive_cohort1': {supervisorID: 'tInactive', cohortID: 'cohort1', status: 'inactive'},
    'projects/proj1': {
      id: 'proj1',
      title: 'Campus Companion',
      studentIDs: ['s'],
      supervisorIDs: ['t'],
      industryPartnerIDs: ['ip'],
      coordinatorIDs: ['c'],
      cohortID: 'cohort1',
      status: 'active'
    }
  });
});

after(async () => { await env?.cleanup(); });

async function seedPendingMilestone(milestoneID, submissionID, {stage = 'checkpoint', reviewerID = '', version = 1} = {}) {
  const milestoneData = {
    id: milestoneID,
    projectID: 'proj1',
    studentID: 's',
    stage,
    status: 'pendingReview',
    currentSubmissionID: submissionID,
    currentVersion: version
  };
  if (reviewerID !== undefined) {
    milestoneData.reviewerID = reviewerID;
  }
  await seed({
    ['milestones/' + milestoneID]: milestoneData,
    ['progressSubmissions/' + submissionID]: {
      id: submissionID,
      projectID: 'proj1',
      milestoneID,
      studentID: 's',
      version,
      completedWork: 'Completed checkpoint deliverables.',
      nextAction: 'Prepare alignment review.',
      individualContribution: 'Built and tested navigation screens.',
      evidence: [],
      images: [],
      createdAt: stamp,
      submittedAt: stamp
    }
  });
}

function submitDecision({
  uid = 't',
  milestoneID,
  submissionID,
  stageLabel = 'Biweekly Reflection 3',
  decision,
  feedback,
  requestedChanges = [],
  verifiedSkills = [],
  includeNotification = true,
  milestonePatch = {},
  reviewPatch = {},
  notificationPatch = {}
}) {
  const client = db(uid);
  const batch = writeBatch(client);
  const milestoneUpdate = {
    status: decision,
    ...(decision === 'approved' ? {approvedAt: serverTimestamp()} : {}),
    ...milestonePatch
  };
  batch.update(doc(client, 'milestones/' + milestoneID), milestoneUpdate);
  batch.set(doc(client, 'submissionReviews/' + submissionID), {
    id: submissionID,
    submissionID,
    reviewerID: uid,
    decision,
    feedback,
    requestedChanges,
    verifiedSkills,
    createdAt: serverTimestamp(),
    ...reviewPatch
  });
  if (includeNotification) {
    const notificationID = submissionID + '_reviewed';
    const title = decision === 'approved' ? 'Milestone approved' : 'Revision requested';
    const message = decision === 'approved'
      ? `Your ${stageLabel} submission for Campus Companion was approved.`
      : `Your supervisor requested changes on ${stageLabel} for Campus Companion.`;
    batch.set(doc(client, 'users/s/notifications/' + notificationID), {
      id: notificationID,
      recipientID: 's',
      title,
      message,
      destination: 'submission',
      recordID: milestoneID,
      createdAt: serverTimestamp(),
      readAt: null,
      ...notificationPatch
    });
  }
  return batch.commit();
}

test('authorized supervisor approves milestone with verified skills and atomic student notification', async () => {
  await seedPendingMilestone('m-approve', 'sub-approve-1', {stage: 'checkpoint'});
  await ok(submitDecision({
    milestoneID: 'm-approve',
    submissionID: 'sub-approve-1',
    decision: 'approved',
    feedback: 'Clear milestone progress and strong technical execution.',
    verifiedSkills: ['problemSolving', 'communication']
  }));

  const milestone = (await ok(read('s', 'milestones/m-approve'))).data();
  assert.equal(milestone.status, 'approved');
  assert.ok(milestone.approvedAt);

  const review = (await ok(read('s', 'submissionReviews/sub-approve-1'))).data();
  assert.deepEqual(review.verifiedSkills, ['problemSolving', 'communication']);
  assert.deepEqual(review.requestedChanges, []);

  const note = (await ok(read('s', 'users/s/notifications/sub-approve-1_reviewed'))).data();
  assert.equal(note.title, 'Milestone approved');
  assert.equal(note.destination, 'submission');
  assert.equal(note.recordID, 'm-approve');
  assert.equal(note.readAt, null);
});

test('authorized supervisor requests changes with structured requestedChanges and preserves student resubmission', async () => {
  await env.withSecurityRulesDisabled(async ctx => {
    await setDoc(doc(ctx.firestore(), 'milestones/m-launch-prereq'), {
      id: 'm-launch-prereq',
      projectID: 'proj1',
      studentID: 's',
      stage: 'launch',
      title: 'Project proposal',
      order: 1,
      status: 'approved',
      currentSubmissionID: 'sub-launch-prereq',
      currentVersion: 1,
      reviewerID: 'sup1'
    });
  });
  await seedPendingMilestone('m-revise', 'sub-revise-1', {stage: 'orbit'});
  await seed({
    'partnerProjectDecisions/sub-launch-prereq': {
      kind: 'proposalApproval', projectID: 'proj1', studentID: 's',
      milestoneID: 'm-launch-prereq', submissionID: 'sub-launch-prereq'
    }
  });
  await ok(submitDecision({
    milestoneID: 'm-revise',
    submissionID: 'sub-revise-1',
    stageLabel: 'Biweekly Reflection 1',
    decision: 'changesRequested',
    feedback: 'Please expand test evidence and clarify individual contribution.',
    requestedChanges: ['Attach test evidence', 'Clarify individual contribution']
  }));

  const milestone = (await ok(read('s', 'milestones/m-revise'))).data();
  assert.equal(milestone.status, 'changesRequested');
  assert.equal(milestone.approvedAt ?? null, null);

  const review = (await ok(read('s', 'submissionReviews/sub-revise-1'))).data();
  assert.deepEqual(review.requestedChanges, ['Attach test evidence', 'Clarify individual contribution']);
  assert.deepEqual(review.verifiedSkills, []);

  // Duplicate review on same submission must be rejected.
  await no(submitDecision({
    milestoneID: 'm-revise',
    submissionID: 'sub-revise-1',
    decision: 'approved',
    feedback: 'Attempting duplicate review'
  }));

  // Existing student resubmission flow remains compatible (changesRequested -> pendingReview).
  const studentClient = db('s');
  const resubmit = writeBatch(studentClient);
  resubmit.update(doc(studentClient, 'milestones/m-revise'), {
    status: 'pendingReview',
    currentSubmissionID: 'sub-revise-2',
    currentVersion: 2
  });
  resubmit.set(doc(studentClient, 'progressSubmissions/sub-revise-2'), {
    id: 'sub-revise-2',
    launchMilestoneID: 'm-launch-prereq',
    projectID: 'proj1',
    milestoneID: 'm-revise',
    studentID: 's',
    version: 2,
    previousSubmissionID: 'sub-revise-1',
    completedWork: 'Added full test evidence.',
    nextAction: 'Proceed to alignment.',
    individualContribution: 'Implemented and verified test cases.',
    evidence: [],
    images: [],
    createdAt: serverTimestamp(),
    submittedAt: serverTimestamp()
  });
  await ok(resubmit.commit());

  // Historical submission v1 cannot be reviewed once v2 is current.
  await no(submitDecision({
    milestoneID: 'm-revise',
    submissionID: 'sub-revise-1',
    decision: 'approved',
    feedback: 'Stale revision review'
  }));

  // Latest revision v2 can be approved.
  await ok(submitDecision({
    milestoneID: 'm-revise',
    submissionID: 'sub-revise-2',
    stageLabel: 'Biweekly Reflection 1',
    decision: 'approved',
    feedback: 'All requested changes addressed.',
    verifiedSkills: ['technology']
  }));
});

test('authorized supervisor can submit maximum 10 valid requestedChanges within rule expression budget', async () => {
  await seedPendingMilestone('m-max-changes', 'sub-max-changes-1', {stage: 'checkpoint'});
  const tenChanges = Array.from({length: 10}, (_, i) => `Requested change #${i + 1}`);
  await ok(submitDecision({
    milestoneID: 'm-max-changes',
    submissionID: 'sub-max-changes-1',
    decision: 'changesRequested',
    feedback: 'Please address all 10 checklist items.',
    requestedChanges: tenChanges
  }));
  const review = (await ok(read('s', 'submissionReviews/sub-max-changes-1'))).data();
  assert.equal(review.requestedChanges.length, 10);
});

test('backward-compatible teammate review payload (empty requestedChanges and verifiedSkills) continues to work', async () => {
  await seedPendingMilestone('m-compat', 'sub-compat-1', {stage: 'launch'});
  await ok(submitDecision({
    milestoneID: 'm-compat',
    submissionID: 'sub-compat-1',
    stageLabel: 'Project Proposal',
    decision: 'changesRequested',
    feedback: 'Clarify scope.',
    requestedChanges: [],
    verifiedSkills: []
  }));
});

test('rejects invalid skills, duplicate skills, skills on revision requests, and invalid requestedChanges', async () => {
  await seedPendingMilestone('m-invalid', 'sub-invalid-1', {stage: 'checkpoint'});

  // Invalid SkillCluster value.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'approved',
    feedback: 'Good work.',
    verifiedSkills: ['notARealSkill']
  }));

  // Duplicate skills.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'approved',
    feedback: 'Good work.',
    verifiedSkills: ['technology', 'technology']
  }));

  // Verified skills attached when requesting changes.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: ['Fix architecture diagram'],
    verifiedSkills: ['technology']
  }));

  // requestedChanges attached when approving.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'approved',
    feedback: 'Approved.',
    requestedChanges: ['Should not be here']
  }));

  // Empty string inside requestedChanges.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: ['']
  }));

  // Whitespace-only string inside requestedChanges.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: ['   \n\t  ']
  }));

  // Non-string value inside requestedChanges.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: [123]
  }));

  // Overly long entry (> 300 chars) inside requestedChanges.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: ['a'.repeat(301)]
  }));

  // List exceeding maximum allowed size (> 10 items).
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: Array.from({length: 11}, (_, i) => `Required change ${i + 1}`)
  }));

  // Duplicate entries inside requestedChanges.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'changesRequested',
    feedback: 'Needs revision.',
    requestedChanges: ['Add tests', 'Add tests']
  }));

  // Protected milestone field mutation.
  await no(submitDecision({
    milestoneID: 'm-invalid',
    submissionID: 'sub-invalid-1',
    decision: 'approved',
    feedback: 'Approved.',
    milestonePatch: {instructions: 'Tampered'}
  }));
});

test('rejects unauthorized roles, unassigned supervisors, inactive cohorts, and outdated reviewerID; allows explicit null reviewerID', async () => {
  // Unassigned supervisor, inactive cohort supervisor, student, industry partner, coordinator must all fail.
  await seedPendingMilestone('m-auth', 'sub-auth-1', {stage: 'checkpoint'});
  for (const uid of ['t2', 'tInactive', 's', 'ip', 'c']) {
    await no(submitDecision({
      uid,
      milestoneID: 'm-auth',
      submissionID: 'sub-auth-1',
      decision: 'approved',
      feedback: 'Unauthorized attempt'
    }));
  }

  // Explicit null reviewerID is permitted for the assigned active cohort supervisor.
  await seedPendingMilestone('m-null-rev', 'sub-null-rev-1', {stage: 'launch', reviewerID: null});
  await seed({
    'launchProposalPDFs/sub-null-rev-1': {
      encryptedURL: 'https://res.cloudinary.com/test/raw/upload/v1/launch-proposals/sub-null-rev-1.json',
      key: Bytes.fromUint8Array(new Uint8Array(32))
    }
  });
  await ok(read('t', 'launchProposalPDFs/sub-null-rev-1'));
  await ok(submitDecision({
    milestoneID: 'm-null-rev',
    submissionID: 'sub-null-rev-1',
    stageLabel: 'Project Proposal',
    decision: 'approved',
    feedback: 'Approved with null reviewerID.'
  }));

  // Outdated / different reviewerID remains denied (private PDF restrictions preserved).
  await seedPendingMilestone('m-other-rev', 'sub-other-rev-1', {stage: 'launch', reviewerID: 't2'});
  await seed({
    'launchProposalPDFs/sub-other-rev-1': {
      encryptedURL: 'https://res.cloudinary.com/test/raw/upload/v1/launch-proposals/sub-other-rev-1.json',
      key: Bytes.fromUint8Array(new Uint8Array(32))
    }
  });
  await no(read('t', 'launchProposalPDFs/sub-other-rev-1'));
  await no(submitDecision({
    milestoneID: 'm-other-rev',
    submissionID: 'sub-other-rev-1',
    stageLabel: 'Project Proposal',
    decision: 'approved',
    feedback: 'Should be blocked when another reviewerID is pinned.'
  }));
});
