import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {after, before, test} from 'node:test';
import {assertFails, assertSucceeds, initializeTestEnvironment} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where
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
    'users/s-other': {id: 's-other', roles: ['student'], status: 'active'},
    'users/t': {id: 't', roles: ['supervisor'], status: 'active'},
    'users/t-unassigned': {id: 't-unassigned', roles: ['supervisor'], status: 'active'},
    'users/t-inactive': {id: 't-inactive', roles: ['supervisor'], status: 'active'},
    'users/p': {id: 'p', roles: ['industryPartner'], status: 'active'},
    'users/c': {id: 'c', roles: ['coordinator'], status: 'active', coordinatorCohortIDs: ['c1']},
    'users/c-other': {id: 'c-other', roles: ['coordinator'], status: 'active', coordinatorCohortIDs: ['c2']},
    'coordinatorAccess/c': {coordinatorID: 'c', cohortIDs: ['c1']},
    'coordinatorAccess/c-other': {coordinatorID: 'c-other', cohortIDs: ['c2']},
    'studentEnrollments/s_c1': {studentID: 's', cohortID: 'c1', status: 'active'},
    'supervisorParticipations/t_c1': {supervisorID: 't', cohortID: 'c1', status: 'active'},
    'supervisorParticipations/t-unassigned_c1': {supervisorID: 't-unassigned', cohortID: 'c1', status: 'active'},
    'supervisorParticipations/t-inactive_c1': {supervisorID: 't-inactive', cohortID: 'c1', status: 'inactive'},
    'projects/proj1': {
      id: 'proj1',
      cohortID: 'c1',
      title: 'Campus Companion',
      studentIDs: ['s'],
      supervisorIDs: ['t', 't-inactive'],
      industryPartnerIDs: ['p'],
      status: 'active',
      createdAt: stamp
    },
    'projects/proj-closed': {
      id: 'proj-closed',
      cohortID: 'c1',
      title: 'Archived Project',
      studentIDs: ['s'],
      supervisorIDs: ['t'],
      industryPartnerIDs: ['p'],
      status: 'completed',
      createdAt: stamp
    },
    'milestones/m-missed': {
      id: 'm-missed',
      projectID: 'proj1',
      studentID: 's',
      stage: 'checkpoint',
      status: 'inProgress',
      dueAt: Timestamp.fromDate(new Date('2026-10-15T10:00:00Z'))
    },
    'milestones/m-other-project': {
      id: 'm-other-project',
      projectID: 'proj-closed',
      studentID: 's',
      stage: 'checkpoint',
      status: 'inProgress',
      dueAt: Timestamp.fromDate(new Date('2026-10-15T10:00:00Z'))
    }
  });
});

after(async () => {
  await env.cleanup();
});

function createSupervisorEscalation({
  uid = 't',
  projectID = 'proj1',
  studentID = 's',
  milestoneID = 'm-missed',
  reportID = milestoneID ? `sup_${milestoneID}` : `sup_${studentID}`,
  text = 'Student missed two consecutive milestone deadlines without responding to reminders.',
  category = 'timeManagement',
  urgency = 'high',
  patch = {}
} = {}) {
  const payload = {
    id: reportID,
    studentID,
    reportedBy: uid,
    text,
    category,
    urgency,
    status: 'open',
    createdAt: serverTimestamp(),
    escalated: true,
    escalatedAt: serverTimestamp(),
    escalatedBy: uid,
    ...(milestoneID ? {milestoneID} : {}),
    ...patch
  };
  return setDoc(doc(db(uid), `projects/${projectID}/blockers/${reportID}`), payload);
}

test('assigned supervisor creates milestone-linked escalation, coordinator queries and resolves it', async () => {
  await ok(createSupervisorEscalation({milestoneID: 'm-missed'}));

  const created = (await ok(read('t', 'projects/proj1/blockers/sup_m-missed'))).data();
  assert.equal(created.reportedBy, 't');
  assert.equal(created.studentID, 's');
  assert.equal(created.milestoneID, 'm-missed');
  assert.equal(created.escalated, true);
  assert.equal(created.escalatedBy, 't');
  assert.equal(created.status, 'open');

  // Existing coordinator escalated queue query sees it immediately.
  const coordQuery = query(
    collection(db('c'), 'projects/proj1/blockers'),
    where('escalated', '==', true)
  );
  const coordSnap = await ok(getDocs(coordQuery));
  assert.equal(coordSnap.docs.some(d => d.id === 'sup_m-missed'), true);

  // Duplicate escalation for the same milestone must fail (overwrite rejected by rules).
  await no(createSupervisorEscalation({milestoneID: 'm-missed'}));

  // Coordinator resolves the escalation with a resolution note.
  await ok(updateDoc(doc(db('c'), 'projects/proj1/blockers/sup_m-missed'), {
    status: 'resolved',
    resolvedAt: serverTimestamp(),
    resolvedBy: 'c',
    resolutionNote: 'Met with the student and agreed on a recovery schedule.'
  }));

  const resolved = (await ok(read('t', 'projects/proj1/blockers/sup_m-missed'))).data();
  assert.equal(resolved.status, 'resolved');
  assert.equal(resolved.resolvedBy, 'c');
  assert.equal(resolved.resolutionNote, 'Met with the student and agreed on a recovery schedule.');

  // Supervisor cannot delete the record.
  await no(deleteDoc(doc(db('t'), 'projects/proj1/blockers/sup_m-missed')));
});

test('assigned supervisor can create a project-level escalation without milestoneID', async () => {
  await ok(createSupervisorEscalation({milestoneID: null, text: 'Repeated missed check-ins.'}));
  const record = (await ok(read('t', 'projects/proj1/blockers/sup_s'))).data();
  assert.equal(record.reportedBy, 't');
  assert.equal(record.milestoneID, undefined);
  assert.equal(record.escalated, true);

  // Duplicate project-level escalation for same student fails.
  await no(createSupervisorEscalation({milestoneID: null, text: 'Duplicate concern.'}));
});

test('rejects invalid supervisor escalations, false student attribution, and mismatched milestones', async () => {
  // False attribution (reportedBy == studentID).
  await no(createSupervisorEscalation({
    milestoneID: null,
    reportID: 'sup_bad_attr',
    patch: {reportedBy: 's'}
  }));

  // Non-deterministic reportID.
  await no(createSupervisorEscalation({
    milestoneID: 'm-missed',
    reportID: 'random-id-123'
  }));

  // Milestone belonging to another project.
  await no(createSupervisorEscalation({
    milestoneID: 'm-other-project',
    reportID: 'sup_m-other-project'
  }));

  // Empty or untrimmed text.
  await no(createSupervisorEscalation({
    milestoneID: null,
    reportID: 'sup_s_empty',
    text: '   '
  }));

  // Closed project.
  await no(createSupervisorEscalation({
    projectID: 'proj-closed',
    milestoneID: 'm-other-project'
  }));
});

test('rejects unauthorized roles, unassigned supervisors, and inactive cohorts', async () => {
  for (const uid of ['s', 'p', 'c', 't-unassigned', 't-inactive']) {
    await no(createSupervisorEscalation({
      uid,
      milestoneID: null,
      reportID: 'sup_unauth_' + uid
    }));
  }

  // Unscoped coordinator (c2) cannot read c1 escalation.
  await no(read('c-other', 'projects/proj1/blockers/sup_m-missed'));
});
