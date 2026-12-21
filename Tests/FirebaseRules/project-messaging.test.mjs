import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds
} from '@firebase/rules-unit-testing';
import {
  Bytes,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where
} from 'firebase/firestore';

let environment;
const ids = {
  student: 'discussion-student',
  peer: 'discussion-peer',
  supervisor: 'discussion-supervisor',
  unassignedSupervisor: 'discussion-unassigned-supervisor',
  revokedStudent: 'discussion-revoked-student',
  partner: 'discussion-partner',
  unassignedPartner: 'discussion-unassigned-partner',
  suspendedPartner: 'discussion-suspended-partner',
  coordinator: 'discussion-coordinator',
  cohort: 'discussion-cohort',
  project: 'discussion-project',
  otherProject: 'discussion-other-project'
};

const db = uid => environment.authenticatedContext(uid).firestore();
const messagePath = (projectID, messageID) => `projects/${projectID}/messages/${messageID}`;
const validMessage = (id, senderID, patch = {}) => ({
  id,
  senderID,
  text: 'A project update',
  createdAt: serverTimestamp(),
  ...patch
});
const withTimeout = async (promise, message) => {
  let timeout;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timeout = setTimeout(() => reject(new Error(message)), 5_000);
      })
    ]);
  } finally {
    clearTimeout(timeout);
  }
};
const seed = records => environment.withSecurityRulesDisabled(async context => {
  for (const [path, data] of Object.entries(records)) {
    await setDoc(doc(context.firestore(), path), data);
  }
});

before(async () => {
  const endpoint = process.env.FIRESTORE_EMULATOR_HOST;
  assert.ok(endpoint, 'Start through npm test to use the local emulator');
  const [host, port] = endpoint.split(':');
  assert.ok(['127.0.0.1', 'localhost'].includes(host));
  environment = await initializeTestEnvironment({
    projectId: 'demo-ufuq',
    firestore: {
      host,
      port: Number(port),
      rules: await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules', 'utf8')
    }
  });
  await seed({
    [`users/${ids.student}`]: { id: ids.student, status: 'active', roles: ['student'] },
    [`users/${ids.peer}`]: { id: ids.peer, status: 'active', roles: ['student'] },
    [`users/${ids.supervisor}`]: { id: ids.supervisor, status: 'active', roles: ['supervisor'] },
    [`users/${ids.unassignedSupervisor}`]: { id: ids.unassignedSupervisor, status: 'active', roles: ['supervisor'] },
    [`users/${ids.revokedStudent}`]: { id: ids.revokedStudent, status: 'active', roles: ['student'] },
    [`users/${ids.partner}`]: { id: ids.partner, status: 'active', roles: ['industryPartner'] },
    [`users/${ids.unassignedPartner}`]: { id: ids.unassignedPartner, status: 'active', roles: ['industryPartner'] },
    [`users/${ids.suspendedPartner}`]: { id: ids.suspendedPartner, status: 'suspended', roles: ['industryPartner'] },
    [`users/${ids.coordinator}`]: { id: ids.coordinator, status: 'active', roles: ['coordinator'] },
    [`studentEnrollments/${ids.student}_${ids.cohort}`]: {
      id: `${ids.student}_${ids.cohort}`, studentID: ids.student, cohortID: ids.cohort, status: 'active'
    },
    [`studentEnrollments/${ids.peer}_${ids.cohort}`]: {
      id: `${ids.peer}_${ids.cohort}`, studentID: ids.peer, cohortID: ids.cohort, status: 'active'
    },
    [`studentEnrollments/${ids.revokedStudent}_${ids.cohort}`]: {
      id: `${ids.revokedStudent}_${ids.cohort}`, studentID: ids.revokedStudent, cohortID: ids.cohort, status: 'inactive'
    },
    [`supervisorParticipations/${ids.supervisor}_${ids.cohort}`]: {
      id: `${ids.supervisor}_${ids.cohort}`, supervisorID: ids.supervisor, cohortID: ids.cohort, status: 'active'
    },
    [`supervisorParticipations/${ids.unassignedSupervisor}_${ids.cohort}`]: {
      id: `${ids.unassignedSupervisor}_${ids.cohort}`,
      supervisorID: ids.unassignedSupervisor, cohortID: ids.cohort, status: 'active'
    },
    [`coordinatorAccess/${ids.coordinator}`]: { cohortIDs: [ids.cohort] },
    [`projects/${ids.project}`]: {
      id: ids.project,
      cohortID: ids.cohort,
      status: 'active',
      studentIDs: [ids.student, ids.peer],
      supervisorIDs: [ids.supervisor],
      industryPartnerIDs: [ids.partner, ids.suspendedPartner],
      coordinatorIDs: [ids.coordinator]
    },
    [`projects/${ids.otherProject}`]: {
      id: ids.otherProject,
      cohortID: ids.cohort,
      status: 'active',
      studentIDs: [ids.peer],
      supervisorIDs: [],
      industryPartnerIDs: [],
      coordinatorIDs: []
    },
    [`projects/${ids.project}/messages/seeded`]: {
      id: 'seeded',
      senderID: ids.student,
      text: 'Earlier message',
      createdAt: Timestamp.fromMillis(1_700_000_000_000)
    }
  });
});

after(async () => {
  await environment?.cleanup();
});

test('assigned participants can read the same project conversation and earlier history', async () => {
  for (const uid of [ids.student, ids.supervisor, ids.partner]) {
    const snapshot = await assertSucceeds(getDocs(collection(db(uid), `projects/${ids.project}/messages`)));
    assert.equal(snapshot.docs.some(message => message.id === 'seeded'), true);
  }
});

test('unassigned accounts and broader project roles cannot read or send messages', async () => {
  for (const uid of [ids.unassignedSupervisor, ids.revokedStudent, ids.unassignedPartner,
    ids.suspendedPartner, ids.coordinator]) {
    await assertFails(getDocs(collection(db(uid), `projects/${ids.project}/messages`)));
    await assertFails(setDoc(doc(db(uid), messagePath(ids.project, `denied-${uid}`)),
      validMessage(`denied-${uid}`, uid)));
  }
  await assertFails(getDocs(collection(db(ids.student), `projects/${ids.otherProject}/messages`)));
  await assertFails(getDoc(doc(db(ids.student), messagePath(ids.otherProject, 'seeded'))));
});

test('authorized participants can send with server timestamps', async () => {
  for (const uid of [ids.student, ids.supervisor, ids.partner]) {
    const id = `sent-${uid}`;
    const reference = doc(db(uid), messagePath(ids.project, id));
    await assertSucceeds(setDoc(reference, validMessage(id, uid)));
    const saved = await assertSucceeds(getDoc(reference));
    assert.equal(saved.data().senderID, uid);
    assert.ok(saved.data().createdAt instanceof Timestamp);
  }
});

test('message writes reject spoofing, invalid text, extra fields and client timestamps', async () => {
  const client = db(ids.student);
  const attempts = [
    ['empty', validMessage('empty', ids.student, { text: '' })],
    ['whitespace', validMessage('whitespace', ids.student, { text: ' \n\t ' })],
    ['untrimmed', validMessage('untrimmed', ids.student, { text: ' message ' })],
    ['too-long', validMessage('too-long', ids.student, { text: 'x'.repeat(2_001) })],
    ['spoofed', validMessage('spoofed', ids.supervisor)],
    ['missing-sender', { id: 'missing-sender', text: 'Missing identity', createdAt: serverTimestamp() }],
    ['role-field', { ...validMessage('role-field', ids.student), senderRole: 'supervisor' }],
    ['client-time', validMessage('client-time', ids.student, { createdAt: Timestamp.now() })],
    ['wrong-id', validMessage('wrong-id', ids.student, { id: 'another-id' })]
  ];
  for (const [id, data] of attempts) {
    await assertFails(setDoc(doc(client, messagePath(ids.project, id)), data));
  }
  await assertFails(setDoc(doc(db(ids.partner), messagePath(ids.project, 'partner-spoof')),
    validMessage('partner-spoof', ids.student)));
});

test('messages are immutable and duplicate creation is denied', async () => {
  const reference = doc(db(ids.student), messagePath(ids.project, 'immutable'));
  await assertSucceeds(setDoc(reference, validMessage('immutable', ids.student)));
  await assertFails(setDoc(reference, validMessage('immutable', ids.student)));
  await assertFails(updateDoc(reference, { text: 'Edited' }));
  await assertFails(deleteDoc(reference));
});

test('completed and cancelled projects retain authorized history but reject new messages', async () => {
  for (const status of ['completed', 'cancelled']) {
    const projectID = `discussion-${status}`;
    await seed({
      [`projects/${projectID}`]: {
        id: projectID,
        cohortID: ids.cohort,
        status,
        studentIDs: [ids.student],
        supervisorIDs: [ids.supervisor],
        industryPartnerIDs: [ids.partner],
        coordinatorIDs: []
      },
      [`projects/${projectID}/messages/history`]: {
        id: 'history',
        senderID: ids.supervisor,
        text: 'Project history',
        createdAt: Timestamp.fromMillis(1_700_000_000_000)
      }
    });
    for (const uid of [ids.student, ids.partner]) {
      await assertSucceeds(getDoc(doc(db(uid), messagePath(projectID, 'history'))));
      await assertFails(setDoc(doc(db(uid), messagePath(projectID, `new-${uid}`)),
        validMessage(`new-${uid}`, uid)));
    }
  }
});

test('partner access follows live assignment and account status', async () => {
  const project = `projects/${ids.project}`;
  const account = `users/${ids.partner}`;
  const update = (path, fields) => environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), path), fields);
  });
  try {
    await update(project, { industryPartnerIDs: [] });
    await assertFails(getDocs(collection(db(ids.partner), `${project}/messages`)));
    await assertFails(setDoc(doc(db(ids.partner), messagePath(ids.project, 'removed-partner')),
      validMessage('removed-partner', ids.partner)));
    await update(project, { industryPartnerIDs: [ids.partner] });
    await update(account, { status: 'suspended' });
    await assertFails(getDocs(collection(db(ids.partner), `${project}/messages`)));
    await assertFails(setDoc(doc(db(ids.partner), messagePath(ids.project, 'inactive-partner')),
      validMessage('inactive-partner', ids.partner)));
  } finally {
    await update(account, { status: 'active' });
    await update(project, { industryPartnerIDs: [ids.partner] });
  }
});

test('revoked project assignments and cohort access immediately deny later reads and sends', async () => {
  await environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), `projects/${ids.project}`), {
      supervisorIDs: []
    });
  });
  await assertFails(getDocs(collection(db(ids.supervisor), `projects/${ids.project}/messages`)));
  await assertFails(setDoc(doc(db(ids.supervisor), messagePath(ids.project, 'revoked-supervisor')),
    validMessage('revoked-supervisor', ids.supervisor)));

  await environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), `projects/${ids.project}`), {
      supervisorIDs: [ids.supervisor],
      studentIDs: [ids.peer]
    });
  });
  await assertFails(getDocs(collection(db(ids.student), `projects/${ids.project}/messages`)));
  await assertFails(setDoc(doc(db(ids.student), messagePath(ids.project, 'revoked-student')),
    validMessage('revoked-student', ids.student)));

  await environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), `projects/${ids.project}`), {
      studentIDs: [ids.student, ids.peer]
    });
    await updateDoc(doc(context.firestore(), `studentEnrollments/${ids.student}_${ids.cohort}`), {
      status: 'inactive'
    });
  });
  await assertFails(getDocs(collection(db(ids.student), `projects/${ids.project}/messages`)));
  await assertFails(setDoc(doc(db(ids.student), messagePath(ids.project, 'revoked-enrollment')),
    validMessage('revoked-enrollment', ids.student)));

  await environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), `supervisorParticipations/${ids.supervisor}_${ids.cohort}`), {
      status: 'inactive'
    });
  });
  await assertFails(getDocs(collection(db(ids.supervisor), `projects/${ids.project}/messages`)));

  await seed({
    [`studentEnrollments/${ids.student}_${ids.cohort}`]: {
      id: `${ids.student}_${ids.cohort}`, studentID: ids.student, cohortID: ids.cohort, status: 'active'
    },
    [`supervisorParticipations/${ids.supervisor}_${ids.cohort}`]: {
      id: `${ids.supervisor}_${ids.cohort}`, supervisorID: ids.supervisor, cohortID: ids.cohort, status: 'active'
    },
    [`projects/${ids.project}`]: {
      id: ids.project,
      cohortID: ids.cohort,
      status: 'active',
      studentIDs: [ids.student, ids.peer],
      supervisorIDs: [ids.supervisor],
      industryPartnerIDs: [ids.partner],
      coordinatorIDs: [ids.coordinator]
    }
  });
});

test('authorized participant receives messages through the real-time listener', async t => {
  const client = db(ids.student);
  const reference = collection(client, `projects/${ids.project}/messages`);
  let unsubscribe;
  let sawInitialSnapshot = false;
  let resolveReady;
  let resolveMessage;
  let rejectMessage;
  const ready = new Promise(resolve => { resolveReady = resolve; });
  const arrived = new Promise((resolve, reject) => {
    resolveMessage = resolve;
    rejectMessage = reject;
  });
  unsubscribe = onSnapshot(query(reference, orderBy('createdAt', 'desc')), snapshot => {
    if (!sawInitialSnapshot) {
      sawInitialSnapshot = true;
      resolveReady();
    }
    if (snapshot.docs.some(message => message.id === 'realtime')) resolveMessage(true);
  }, rejectMessage);
  t.after(() => unsubscribe());
  await withTimeout(ready, 'Listener did not become ready');
  await assertSucceeds(setDoc(doc(db(ids.partner), messagePath(ids.project, 'realtime')),
    validMessage('realtime', ids.partner)));
  await withTimeout(arrived, 'Listener did not receive the new message');
});

const blocker = (uid, id) => doc(db(uid), 'projects', ids.project, 'blockers', id);
const report = id => ({ id, studentID: ids.student, text: 'Need repository access',
  createdAt: serverTimestamp(), status: 'open' });
const resolution = () => ({ status: 'resolved', resolvedBy: ids.supervisor, resolvedAt: serverTimestamp() });

test('students see only their own reports and only assigned supervisors resolve once', async () => {
  const id = 'private-report';
  const student = blocker(ids.student, id);
  const supervisor = blocker(ids.supervisor, id);
  await assertSucceeds(setDoc(student, report(id)));
  await assertSucceeds(getDoc(student));
  await assertFails(getDocs(student.parent));
  await assertSucceeds(getDocs(query(student.parent, where('studentID', '==', ids.student))));
  await assertSucceeds(getDocs(supervisor.parent));
  for (const uid of [ids.peer, ids.unassignedSupervisor, ids.coordinator, ids.partner]) {
    await assertFails(getDoc(blocker(uid, id)));
    await assertFails(updateDoc(blocker(uid, id), { ...resolution(), resolvedBy: uid }));
  }
  await assertFails(setDoc(student, report(id)));
  await assertFails(updateDoc(student, { ...resolution(), resolvedBy: ids.student }));
  await assertFails(updateDoc(supervisor, { ...resolution(), text: 'Changed' }));
  await assertFails(updateDoc(supervisor, { ...resolution(), resolvedBy: ids.peer }));
  await assertSucceeds(updateDoc(supervisor, resolution()));
  assert.equal((await getDoc(student)).data().status, 'resolved');
  await assertFails(updateDoc(supervisor, { status: 'open' }));
  await assertFails(deleteDoc(supervisor));
});

test('reject spoofed, malformed and unauthorized blocker reports', async () => {
  const id = 'invalid';
  for (const patch of [{ text: ' ' }, { text: 'x'.repeat(2001) }, { studentID: ids.peer },
    { id: 'fake' }, { status: 'resolved' }, { resolvedBy: ids.student }, { createdAt: Timestamp.now() }]) {
    await assertFails(setDoc(blocker(ids.student, id), { ...report(id), ...patch }));
  }
  for (const uid of [ids.supervisor, ids.partner, ids.coordinator]) {
    await assertFails(setDoc(blocker(uid, id), { ...report(id), studentID: uid }));
  }
});

test('blocker classification accepts paired known values and stays immutable on resolution', async () => {
  const categories = ['technicalIssue', 'supervisorRelatedIssue', 'workplaceIssue',
    'teamConflict', 'timeManagement', 'other'];
  const urgencies = ['low', 'medium', 'high'];
  for (const [index, category] of categories.entries()) {
    const id = `classified-${index}`;
    await assertSucceeds(setDoc(blocker(ids.student, id), {
      ...report(id), category, urgency: urgencies[index % urgencies.length]
    }));
  }
  const id = 'bad-classification';
  for (const patch of [
    {category: 'invented', urgency: 'high'}, {category: 'other', urgency: 'urgent'},
    {category: 'other'}, {urgency: 'low'}, {category: null, urgency: 'low'},
    {category: 'other', urgency: null}
  ]) {
    await assertFails(setDoc(blocker(ids.student, id), {...report(id), ...patch}));
  }
  await assertFails(updateDoc(blocker(ids.supervisor, 'classified-0'), {
    ...resolution(), category: 'other'
  }));
  await assertFails(updateDoc(blocker(ids.supervisor, 'classified-0'), {
    ...resolution(), urgency: 'high'
  }));
  await assertSucceeds(updateDoc(blocker(ids.supervisor, 'classified-0'), resolution()));
  await assertSucceeds(setDoc(blocker(ids.student, 'legacy-report'), report('legacy-report')));
  await assertSucceeds(updateDoc(blocker(ids.supervisor, 'legacy-report'), resolution()));
});

test('blocker permissions follow live enrolment, participation and project status', async () => {
  const id = 'lifecycle';
  const student = blocker(ids.student, id);
  const supervisor = blocker(ids.supervisor, id);
  await assertSucceeds(setDoc(student, report(id)));
  const change = (path, status) => environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), path), { status });
  });
  const enrollment = 'studentEnrollments/' + ids.student + '_' + ids.cohort;
  const participation = 'supervisorParticipations/' + ids.supervisor + '_' + ids.cohort;
  const project = 'projects/' + ids.project;
  try {
    await change(enrollment, 'inactive');
    await assertFails(getDoc(student));
    await assertFails(setDoc(blocker(ids.student, 'inactive'), report('inactive')));
    await change(participation, 'inactive');
    await assertFails(getDoc(supervisor));
    await assertFails(updateDoc(supervisor, resolution()));
    await change(participation, 'active');
    await change(enrollment, 'active');
    await change(project, 'completed');
    await assertSucceeds(getDoc(student));
    await assertFails(setDoc(blocker(ids.student, 'closed'), report('closed')));
    await assertFails(updateDoc(supervisor, resolution()));
  } finally {
    for (const path of [enrollment, participation, project]) await change(path, 'active');
  }
});

test('only the resolving supervisor can attach a valid immutable note', async () => {
  const id = 'resolution-note';
  const student = blocker(ids.student, id);
  const supervisor = blocker(ids.supervisor, id);
  await assertFails(setDoc(student, { ...report(id), resolutionNote: 'fake' }));
  await assertSucceeds(setDoc(student, report(id)));
  for (const resolutionNote of ['', '  ', ' leading', 'x'.repeat(2001), 123, null]) {
    await assertFails(updateDoc(supervisor, { ...resolution(), resolutionNote }));
  }
  const resolutionNote = 'Access restored. Please sign in again.';
  await assertFails(updateDoc(student, { ...resolution(), resolutionNote }));
  await assertSucceeds(updateDoc(supervisor, { ...resolution(), resolutionNote }));
  assert.equal((await getDoc(student)).data().resolutionNote, resolutionNote);
  await assertFails(getDoc(blocker(ids.peer, id)));
  await assertFails(updateDoc(supervisor, { resolutionNote: 'changed' }));
});

const meeting = (uid, id) => doc(db(uid), 'projects', ids.project, 'meetingRequests', id);
const request = id => ({
  id, projectID: ids.project, studentID: ids.student, supervisorID: ids.supervisor,
  status: 'pending', mode: 'teams', agenda: 'Review proposal',
  startsAt: Timestamp.fromMillis(Date.now() + 3600000), createdAt: serverTimestamp()
});
const decision = status => ({ status, updatedAt: serverTimestamp() });

const scheduled = id => ({ ...request(id), status: 'accepted', scheduledBySupervisor: true });

test('only supervisors can attach Teams invitations when scheduling or accepting online meetings', async () => {
  const id = 'invite-link';
  const student = meeting(ids.student, id);
  const supervisor = meeting(ids.supervisor, id);
  const teamsLink = 'https://teams.microsoft.com/meet/123?p=abc';
  await assertFails(setDoc(student, { ...request(id), teamsLink }));
  await assertFails(setDoc(supervisor, { ...scheduled(id), mode: 'campus', teamsLink }));
  await assertSucceeds(setDoc(student, request(id)));
  await assertFails(updateDoc(supervisor, { ...decision('declined'), teamsLink }));
  await assertFails(updateDoc(supervisor, { ...decision('accepted'), teamsLink: 'https://teams.microsoft.com.other.org/meet/12' }));
  await assertSucceeds(updateDoc(supervisor, { ...decision('accepted'), teamsLink }));
  assert.equal((await getDoc(student)).data().teamsLink, teamsLink);
  await assertFails(updateDoc(student, { ...decision('cancelled'), teamsLink: 'https://teams.live.com/meet/123' }));
  await assertSucceeds(updateDoc(student, decision('cancelled')));
  await assertSucceeds(setDoc(meeting(ids.supervisor, 'linked'), { ...scheduled('linked'), teamsLink }));
});

test('only assigned supervisors can schedule directly and cancel their own scheduled meetings', async () => {
  const id = 'scheduled';
  const supervisor = meeting(ids.supervisor, id);
  const student = meeting(ids.student, id);
  for (const uid of [ids.student, ids.unassignedSupervisor, ids.partner, ids.coordinator]) {
    await assertFails(setDoc(meeting(uid, id), scheduled(id)));
  }
  await assertFails(setDoc(student, { ...request(id), scheduledBySupervisor: true }));
  for (const patch of [{ studentID: ids.revokedStudent }, { studentID: ids.partner },
    { supervisorID: ids.unassignedSupervisor }, { status: 'pending' }, { scheduledBySupervisor: false },
    { startsAt: Timestamp.fromMillis(1) }, { agenda: '' }, { reply: 'fake' }]) {
    await assertFails(setDoc(supervisor, { ...scheduled(id), ...patch }));
  }
  await assertSucceeds(setDoc(supervisor, scheduled(id)));
  assert.equal((await getDoc(student)).data().status, 'accepted');
  await assertFails(getDoc(meeting(ids.peer, id)));
  await assertFails(updateDoc(supervisor, decision('declined')));
  await assertFails(updateDoc(supervisor, { ...decision('cancelled'), studentID: ids.peer }));
  await assertSucceeds(updateDoc(supervisor, decision('cancelled')));
  await assertFails(updateDoc(supervisor, decision('accepted')));
  await assertSucceeds(setDoc(meeting(ids.supervisor, 'second'), scheduled('second')));
  await assertSucceeds(updateDoc(meeting(ids.student, 'second'), decision('cancelled')));
});

test('meeting requests stay private to the two participants and permit one decision', async () => {
  const id = 'private-meeting';
  const student = meeting(ids.student, id);
  const supervisor = meeting(ids.supervisor, id);
  await assertSucceeds(setDoc(student, request(id)));
  await assertFails(setDoc(student, request(id)));
  await assertSucceeds(getDocs(query(student.parent, where('studentID', '==', ids.student))));
  await assertSucceeds(getDocs(query(supervisor.parent, where('supervisorID', '==', ids.supervisor))));
  await assertFails(getDocs(supervisor.parent));
  for (const uid of [ids.peer, ids.unassignedSupervisor, ids.partner, ids.coordinator]) {
    await assertFails(getDoc(meeting(uid, id)));
    await assertFails(updateDoc(meeting(uid, id), decision('accepted')));
  }
  await assertFails(updateDoc(student, decision('accepted')));
  await assertFails(updateDoc(supervisor, { ...decision('accepted'), agenda: 'edited' }));
  await assertFails(updateDoc(supervisor, { ...decision('accepted'), reply: ' ' }));
  await assertSucceeds(updateDoc(supervisor, { ...decision('accepted'), reply: 'See you there' }));
  assert.equal((await getDoc(student)).data().reply, 'See you there');
  await assertFails(updateDoc(supervisor, decision('declined')));
  await assertSucceeds(updateDoc(student, decision('cancelled')));
  await assertFails(updateDoc(supervisor, decision('accepted')));
  await assertFails(deleteDoc(student));
});

test('meeting invites validate participants, content, future time and terminal states', async () => {
  const id = 'decline-meeting';
  const student = meeting(ids.student, id);
  for (const patch of [{ studentID: ids.peer }, { supervisorID: ids.unassignedSupervisor },
    { mode: 'unknown' }, { agenda: ' ' }, { agenda: 'a'.repeat(1001) }, { status: 'accepted' },
    { startsAt: Timestamp.fromMillis(1) }, { reply: 'fake' }, { projectID: ids.otherProject }]) {
    await assertFails(setDoc(student, { ...request(id), ...patch }));
  }
  await assertFails(setDoc(meeting(ids.supervisor, id), request(id)));
  await assertSucceeds(setDoc(student, { ...request(id), mode: 'campus' }));
  await assertSucceeds(updateDoc(meeting(ids.supervisor, id), decision('declined')));
  await assertFails(updateDoc(student, decision('cancelled')));
  await assertSucceeds(setDoc(meeting(ids.student, 'cancel'), request('cancel')));
  await assertSucceeds(updateDoc(meeting(ids.student, 'cancel'), decision('cancelled')));
});

test('meeting access follows live participant grants and project closure', async () => {
  const change = (path, status) => environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), path), { status });
  });
  const enrollment = 'studentEnrollments/' + ids.student + '_' + ids.cohort;
  const participation = 'supervisorParticipations/' + ids.supervisor + '_' + ids.cohort;
  const project = 'projects/' + ids.project;
  const student = meeting(ids.student, 'changes');
  const supervisor = meeting(ids.supervisor, 'changes');
  await assertSucceeds(setDoc(student, request('changes')));
  try {
    await change(participation, 'inactive');
    await assertFails(setDoc(meeting(ids.supervisor, 'blocked'), scheduled('blocked')));
    await assertFails(getDoc(supervisor));
    await assertFails(setDoc(meeting(ids.student, 'inactive'), request('inactive')));
    await change(participation, 'active');
    await change(enrollment, 'inactive');
    await assertFails(setDoc(meeting(ids.supervisor, 'blocked'), scheduled('blocked')));
    await assertFails(getDoc(student));
    await assertFails(updateDoc(supervisor, decision('accepted')));
    await change(enrollment, 'active');
    await change(project, 'completed');
    await assertFails(setDoc(meeting(ids.supervisor, 'blocked'), scheduled('blocked')));
    await assertFails(setDoc(meeting(ids.student, 'completed'), request('completed')));
    await assertFails(updateDoc(supervisor, decision('accepted')));
  } finally {
    for (const path of [enrollment, participation, project]) await change(path, 'active');
  }
});

const fileProject = 'brief-project';
const fileRef = (uid, id) => doc(db(uid), 'projects', fileProject, 'files', id);
const fileData = (id, uid) => ({
  fileName: 'Requirements.pdf', byteCount: 512, contentType: 'application/pdf',
  uploadedBy: uid, uploaderName: uid, uploadedAt: serverTimestamp(),
  encryptedURL: 'https://res.cloudinary.com/test/raw/upload/v1/project-files/' + id + '.json',
  key: Bytes.fromUint8Array(new Uint8Array(32))
});
const fileMembers = {
  studentIDs: [ids.student, ids.revokedStudent], supervisorIDs: [ids.supervisor],
  industryPartnerIDs: [ids.partner], cohortID: ids.cohort, opportunityID: 'brief-listing', status: 'active'
};
test('brief is an immutable exact projection of the linked closed listing', async () => {
  const brief = { organizationName: 'ACME', description: 'Project', objectives: 'Learn', deliverables: 'Report' };
  await seed({
    ['projects/' + fileProject]: fileMembers,
    'opportunities/brief-listing': { ...brief, publisherID: ids.partner, status: 'closed' }
  });
  const ref = uid => doc(db(uid), 'projects', fileProject, 'brief', 'original');
  await assertFails(setDoc(ref(ids.peer), brief));
  await assertFails(setDoc(ref(ids.student), { ...brief, description: 'Fake' }));
  await assertFails(setDoc(ref(ids.student), { ...brief, private: 'extra' }));
  await assertSucceeds(setDoc(ref(ids.partner), brief));
  await assertSucceeds(getDoc(ref(ids.supervisor)));
  await assertFails(getDoc(ref(ids.coordinator)));
  await assertFails(updateDoc(ref(ids.partner), { description: 'Changed' }));
  await assertFails(deleteDoc(ref(ids.partner)));
});
test('only assigned staff upload PDFs, participants read and only the uploader deletes', async () => {
  await seed({
    ['projects/' + fileProject]: fileMembers,
    ['users/' + ids.student]: { id: ids.student, displayName: ids.student, status: 'active', roles: ['student'] },
    ['users/' + ids.coordinator]: { id: ids.coordinator, displayName: ids.coordinator, status: 'active', roles: ['coordinator'] },
    ['users/' + ids.unassignedSupervisor]: { id: ids.unassignedSupervisor, displayName: ids.unassignedSupervisor, status: 'active', roles: ['supervisor'] },
    ['users/' + ids.supervisor]: { id: ids.supervisor, displayName: ids.supervisor, status: 'active', roles: ['supervisor'] },
    ['users/' + ids.partner]: { id: ids.partner, displayName: ids.partner, status: 'active', roles: ['industryPartner'] }
  });
  for (const owner of [ids.supervisor, ids.partner]) {
    const id = 'file-' + owner;
    const ref = fileRef(owner, id);
    const data = fileData(id, owner);
    for (const bad of [{ uploaderName: 'Other' }, { uploadedBy: ids.student }, { contentType: 'image/jpeg' },
      { fileName: '../a.pdf' }, { fileName: 'test.txt' }, { byteCount: 7340033 }, { key: 'fake' },
      { encryptedURL: 'https://example.org/example' }, { extra: true }, { uploadedAt: Timestamp.fromMillis(1) }]) {
      await assertFails(setDoc(ref, { ...data, ...bad }));
    }
    await assertSucceeds(setDoc(ref, data));
    await assertFails(updateDoc(ref, { fileName: 'change.pdf' }));
    for (const uid of [ids.supervisor, ids.partner, ids.student]) {
      await assertSucceeds(getDoc(fileRef(uid, id)));
      await assertSucceeds(getDocs(query(fileRef(uid, id).parent, orderBy('uploadedAt','desc'))));
      if (uid !== owner) await assertFails(deleteDoc(fileRef(uid, id)));
    }
    for (const uid of [ids.coordinator, ids.revokedStudent, ids.peer, ids.unassignedSupervisor]) {
      await assertFails(getDoc(fileRef(uid, id)));
      await assertFails(getDocs(fileRef(uid, id).parent));
      await assertFails(setDoc(fileRef(uid, 'other'), fileData('other', uid)));
    }
    await assertFails(setDoc(fileRef(ids.student, 'other'), fileData('other', ids.student)));
    await assertSucceeds(deleteDoc(ref));
  }
});
test('project file permissions follow live assignments and closure', async () => {
  const uid = ids.supervisor;
  const ref = fileRef(uid, 'revocation');
  const path = 'projects/' + fileProject;
  await seed({[path]: fileMembers, ['users/' + uid]: {id: uid, displayName: uid, roles: ['supervisor'], status: 'active'}});
  await assertSucceeds(setDoc(ref, fileData('revocation', uid)));
  await seed({[path]: {...fileMembers, supervisorIDs: []}});
  await assertFails(getDoc(ref));
  await assertFails(deleteDoc(ref));
  await seed({[path]: {...fileMembers, status: 'completed'}});
  await assertSucceeds(getDoc(ref));
  await assertFails(deleteDoc(ref));
  await assertFails(setDoc(fileRef(uid, 'new'), fileData('new', uid)));
});

test('revoked cohort grants immediately block file reads, uploads and removal', async () => {
  const uid = ids.supervisor;
  const path = 'supervisorParticipations/' + uid + '_' + ids.cohort;
  const grant = { id: uid + '_' + ids.cohort, supervisorID: uid, cohortID: ids.cohort };
  const ref = fileRef(uid, 'grant-check');
  await seed({['projects/' + fileProject]: fileMembers,
    ['users/' + uid]: { id: uid, displayName: uid, roles: ['supervisor'], status: 'active' }});
  await assertSucceeds(setDoc(ref, fileData('grant-check', uid)));
  try {
    await seed({[path]: {...grant, status: 'inactive'}});
    await assertFails(getDoc(ref));
    await assertFails(getDocs(ref.parent));
    await assertFails(setDoc(fileRef(uid, 'revoked'), fileData('revoked', uid)));
    await assertFails(deleteDoc(ref));
  } finally {
    await seed({[path]: {...grant, status: 'active'}});
  }
});
