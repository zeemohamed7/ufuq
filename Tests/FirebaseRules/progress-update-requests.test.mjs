import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {after, before, test} from 'node:test';
import {assertFails, assertSucceeds, initializeTestEnvironment} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  writeBatch
} from 'firebase/firestore';

const rules = readFileSync(process.env.UFUQ_FIRESTORE_RULES_PATH || new URL('../../firestore.rules', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-ufuq',
  firestore: {rules, host: '127.0.0.1', port: 8080}
});

const db = uid => env.authenticatedContext(uid).firestore();
const ok = p => assertSucceeds(p);
const no = p => assertFails(p);
const read = (uid, path) => getDoc(doc(db(uid), path));
const stamp = Timestamp.fromDate(new Date('2026-10-20T10:00:00Z'));

const seed = docs => env.withSecurityRulesDisabled(async ctx => {
  const store = ctx.firestore();
  for (const [path, data] of Object.entries(docs)) {
    await setDoc(doc(store, path), data);
  }
});

before(async () => {
  await env.clearFirestore();
  await seed({
    'users/s': {id: 's', roles: ['student'], status: 'active'},
    'users/s2': {id: 's2', roles: ['student'], status: 'active'},
    'users/t': {id: 't', roles: ['supervisor'], status: 'active'},
    'users/t-unassigned': {id: 't-unassigned', roles: ['supervisor'], status: 'active'},
    'users/t-inactive-cohort': {id: 't-inactive-cohort', roles: ['supervisor'], status: 'active'},
    'users/p': {id: 'p', roles: ['industryPartner'], status: 'active'},
    'users/c': {id: 'c', roles: ['coordinator'], status: 'active', coordinatorCohortIDs: ['c1']},
    'studentEnrollments/s_c1': {studentID: 's', cohortID: 'c1', status: 'active'},
    'supervisorParticipations/t_c1': {supervisorID: 't', cohortID: 'c1', status: 'active'},
    'supervisorParticipations/t-unassigned_c1': {supervisorID: 't-unassigned', cohortID: 'c1', status: 'active'},
    'supervisorParticipations/t-inactive-cohort_c1': {supervisorID: 't-inactive-cohort', cohortID: 'c1', status: 'inactive'},
    'projects/proj1': {
      id: 'proj1',
      cohortID: 'c1',
      title: 'Campus Companion',
      studentIDs: ['s'],
      supervisorIDs: ['t', 't-inactive-cohort'],
      industryPartnerIDs: ['p'],
      status: 'active',
      createdAt: stamp
    }
  });
});

after(async () => {
  await env.cleanup();
});

async function seedMilestone(milestoneID, {
  stage = 'checkpoint',
  status = 'inProgress',
  studentID = 's',
  projectID = 'proj1'
} = {}) {
  await seed({
    ['milestones/' + milestoneID]: {
      id: milestoneID,
      projectID,
      studentID,
      stage,
      status,
      dueAt: Timestamp.fromDate(new Date('2026-10-15T10:00:00Z')),
      instructions: 'Submit biweekly reflection update.'
    }
  });
}

function sendReminder({
  uid = 't',
  projectID = 'proj1',
  milestoneID,
  studentID = 's',
  stageLabel = 'Biweekly Reflection 3',
  projectTitle = 'Campus Companion',
  requestCount = 1,
  isUpdate = false,
  existingCreatedAt = null,
  includeTracker = true,
  includeNotification = true,
  trackerPatch = {},
  notificationPatch = {}
}) {
  const client = db(uid);
  const batch = writeBatch(client);
  const notificationID = `${milestoneID}_reminder_${requestCount}`;

  if (includeTracker) {
    const trackerRef = doc(client, `projects/${projectID}/progressUpdateRequests/${milestoneID}`);
    if (isUpdate) {
      batch.update(trackerRef, {
        requestedBy: uid,
        requestCount,
        lastRequestedAt: serverTimestamp(),
        lastNotificationID: notificationID,
        ...(existingCreatedAt ? {createdAt: existingCreatedAt} : {}),
        ...trackerPatch
      });
    } else {
      batch.set(trackerRef, {
        id: milestoneID,
        projectID,
        milestoneID,
        studentID,
        requestedBy: uid,
        requestCount,
        lastRequestedAt: serverTimestamp(),
        lastNotificationID: notificationID,
        createdAt: serverTimestamp(),
        ...trackerPatch
      });
    }
  }

  if (includeNotification) {
    const notificationRef = doc(client, `users/${studentID}/notifications/${notificationID}`);
    batch.set(notificationRef, {
      id: notificationID,
      recipientID: studentID,
      title: 'Progress update requested',
      message: `Your supervisor requested a progress update on ${stageLabel} for ${projectTitle}.`,
      destination: 'milestone',
      recordID: milestoneID,
      createdAt: serverTimestamp(),
      readAt: null,
      ...notificationPatch
    });
  }

  return batch.commit();
}

test('authorized supervisor sends first progress update request and atomic student notification', async () => {
  await seedMilestone('m-missed-1', {stage: 'checkpoint', status: 'inProgress'});
  await ok(sendReminder({milestoneID: 'm-missed-1', requestCount: 1}));

  const tracker = (await ok(read('t', 'projects/proj1/progressUpdateRequests/m-missed-1'))).data();
  assert.equal(tracker.id, 'm-missed-1');
  assert.equal(tracker.projectID, 'proj1');
  assert.equal(tracker.milestoneID, 'm-missed-1');
  assert.equal(tracker.studentID, 's');
  assert.equal(tracker.requestedBy, 't');
  assert.equal(tracker.requestCount, 1);
  assert.equal(tracker.lastNotificationID, 'm-missed-1_reminder_1');

  const note = (await ok(read('s', 'users/s/notifications/m-missed-1_reminder_1'))).data();
  assert.equal(note.title, 'Progress update requested');
  assert.equal(note.message, 'Your supervisor requested a progress update on Biweekly Reflection 3 for Campus Companion.');
  assert.equal(note.destination, 'milestone');
  assert.equal(note.recordID, 'm-missed-1');
  assert.equal(note.readAt, null);

  // Supports overdue upcoming and changesRequested milestones as well.
  await seedMilestone('m-missed-upcoming', {stage: 'orbit', status: 'upcoming'});
  await ok(sendReminder({
    milestoneID: 'm-missed-upcoming',
    stageLabel: 'Biweekly Reflection 1',
    requestCount: 1
  }));

  await seedMilestone('m-missed-revision', {stage: 'alignment', status: 'changesRequested'});
  await ok(sendReminder({
    milestoneID: 'm-missed-revision',
    stageLabel: 'Biweekly Reflection 4',
    requestCount: 1
  }));
});

test('enforces 24-hour cooldown, duplicate prevention, and maximum 5 reminders per milestone', async () => {
  await seedMilestone('m-cooldown', {stage: 'checkpoint', status: 'inProgress'});
  await ok(sendReminder({milestoneID: 'm-cooldown', requestCount: 1}));

  // Immediate duplicate or within-24h follow-up must fail.
  await no(sendReminder({milestoneID: 'm-cooldown', requestCount: 1}));
  await no(sendReminder({milestoneID: 'm-cooldown', requestCount: 2, isUpdate: true}));

  // Backdate lastRequestedAt by 25 hours -> 2nd reminder succeeds.
  const twentyFiveHoursAgo = Timestamp.fromMillis(Date.now() - 25 * 60 * 60 * 1000);
  await seed({
    'projects/proj1/progressUpdateRequests/m-cooldown': {
      id: 'm-cooldown',
      projectID: 'proj1',
      milestoneID: 'm-cooldown',
      studentID: 's',
      requestedBy: 't',
      requestCount: 1,
      lastRequestedAt: twentyFiveHoursAgo,
      lastNotificationID: 'm-cooldown_reminder_1',
      createdAt: twentyFiveHoursAgo
    }
  });

  // Skipping requestCount (1 -> 3) must fail.
  await no(sendReminder({milestoneID: 'm-cooldown', requestCount: 3, isUpdate: true}));

  // Monotonic update (1 -> 2) after 24h succeeds.
  await ok(sendReminder({milestoneID: 'm-cooldown', requestCount: 2, isUpdate: true}));
  const updated = (await ok(read('t', 'projects/proj1/progressUpdateRequests/m-cooldown'))).data();
  assert.equal(updated.requestCount, 2);
  assert.equal(updated.lastNotificationID, 'm-cooldown_reminder_2');

  // Reminder #5 succeeds after 24h, then #6 is permanently rejected even after 24h.
  await seed({
    'projects/proj1/progressUpdateRequests/m-cooldown': {
      id: 'm-cooldown',
      projectID: 'proj1',
      milestoneID: 'm-cooldown',
      studentID: 's',
      requestedBy: 't',
      requestCount: 4,
      lastRequestedAt: twentyFiveHoursAgo,
      lastNotificationID: 'm-cooldown_reminder_4',
      createdAt: twentyFiveHoursAgo
    }
  });
  await ok(sendReminder({milestoneID: 'm-cooldown', requestCount: 5, isUpdate: true}));

  await seed({
    'projects/proj1/progressUpdateRequests/m-cooldown': {
      id: 'm-cooldown',
      projectID: 'proj1',
      milestoneID: 'm-cooldown',
      studentID: 's',
      requestedBy: 't',
      requestCount: 5,
      lastRequestedAt: twentyFiveHoursAgo,
      lastNotificationID: 'm-cooldown_reminder_5',
      createdAt: twentyFiveHoursAgo
    }
  });
  await no(sendReminder({milestoneID: 'm-cooldown', requestCount: 6, isUpdate: true}));
});

test('rejects progress update requests for pendingReview, approved, and notApplicable milestones', async () => {
  await seedMilestone('m-pending', {stage: 'checkpoint', status: 'pendingReview'});
  await no(sendReminder({milestoneID: 'm-pending', requestCount: 1}));

  await seedMilestone('m-approved', {stage: 'checkpoint', status: 'approved'});
  await no(sendReminder({milestoneID: 'm-approved', requestCount: 1}));

  await seedMilestone('m-na', {stage: 'checkpoint', status: 'notApplicable'});
  await no(sendReminder({milestoneID: 'm-na', requestCount: 1}));
});

test('rejects unauthorized roles, unassigned supervisors, inactive cohorts, and tracker deletion', async () => {
  await seedMilestone('m-auth', {stage: 'checkpoint', status: 'inProgress'});

  for (const uid of ['s', 'p', 'c', 't-unassigned', 't-inactive-cohort']) {
    await no(sendReminder({uid, milestoneID: 'm-auth', requestCount: 1}));
  }

  await ok(sendReminder({uid: 't', milestoneID: 'm-auth', requestCount: 1}));

  // Only assigned active supervisor can read tracker records; nobody can delete them.
  for (const uid of ['s', 'p', 'c', 't-unassigned', 't-inactive-cohort']) {
    await no(read(uid, 'projects/proj1/progressUpdateRequests/m-auth'));
  }
  await no(deleteDoc(doc(db('t'), 'projects/proj1/progressUpdateRequests/m-auth')));
});

test('enforces atomic coupling and notification integrity', async () => {
  await seedMilestone('m-integrity', {stage: 'checkpoint', status: 'inProgress'});

  // Tracker without student notification must fail.
  await no(sendReminder({milestoneID: 'm-integrity', includeNotification: false}));

  // Student notification without tracker must fail.
  await no(sendReminder({milestoneID: 'm-integrity', includeTracker: false}));

  // Tampered notification title must fail.
  await no(sendReminder({
    milestoneID: 'm-integrity',
    notificationPatch: {title: 'Custom spam title'}
  }));

  // Tampered notification message must fail.
  await no(sendReminder({
    milestoneID: 'm-integrity',
    notificationPatch: {message: 'Tampered body'}
  }));

  // Pre-read notification (readAt != null) must fail.
  await no(sendReminder({
    milestoneID: 'm-integrity',
    notificationPatch: {readAt: serverTimestamp()}
  }));

  // Wrong recipientID must fail.
  await no(sendReminder({
    milestoneID: 'm-integrity',
    studentID: 's2'
  }));
});
