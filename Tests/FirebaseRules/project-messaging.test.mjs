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
  arrayUnion,
  FieldPath,
  collection,
  deleteField,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  startAfter,
  Timestamp,
  updateDoc,
  where,
  writeBatch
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
  unassignedCoordinator: 'discussion-unassigned-coordinator',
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
function membershipActivityBatch(client, roomID, members, revision, kind, subjectID, senderID) {
  const room = doc(client, 'projects', ids.project, 'rooms', roomID);
  const batch = writeBatch(client);
  const id = 'membership_' + revision;
  batch.update(room, {memberIDs: members, membershipRevision: revision});
  batch.set(doc(room, 'messages', id), {id, senderID, text: kind === 'added' ? 'Member added' : 'Member removed',
    createdAt: serverTimestamp(), membershipEvent: {kind, subjectID}});
  return batch;
}

test('membership activity is atomic, readable by members and immutable', async () => {
  const roomID = 'group_activity';
  const members = [ids.student, ids.peer, ids.supervisor];
  const client = db(ids.student);
  const room = doc(client, 'projects', ids.project, 'rooms', roomID);
  await assertSucceeds(setDoc(room, {memberIDs: members, adminID: ids.student, title: 'Activity', createdAt: serverTimestamp()}));
  await assertFails(updateDoc(room, {memberIDs: [...members, ids.partner], membershipRevision: 1}));
  await assertSucceeds(membershipActivityBatch(client, roomID, [...members, ids.partner], 1, 'added', ids.partner, ids.student).commit());
  const event = doc(room, 'messages', 'membership_1');
  await assertSucceeds(getDoc(doc(db(ids.partner), event.path)));
  await assertFails(updateDoc(event, {text: 'Rewritten', editedAt: serverTimestamp()}));
  await assertFails(deleteDoc(event));
  // Once a room has an activity revision, membership-only writes cannot bypass its log.
  await assertFails(updateDoc(room, {memberIDs: members}));
  await assertSucceeds(membershipActivityBatch(client, roomID, members, 2, 'removed', ids.partner, ids.student).commit());
  await assertFails(getDoc(doc(db(ids.partner), event.path)));
  const records = await assertSucceeds(getDocs(query(collection(room, 'messages'), orderBy('createdAt'))));
  assert.equal(records.size, 2);
});

test('membership activity cannot be forged, replayed or written by another member', async () => {
  const roomID = 'group_forged-activity';
  const members = [ids.student, ids.peer, ids.supervisor];
  const client = db(ids.student);
  const room = doc(client, 'projects', ids.project, 'rooms', roomID);
  await assertSucceeds(setDoc(room, {memberIDs: members, adminID: ids.student, title: 'Activity', createdAt: serverTimestamp()}));
  const fake = {id:'membership_1', senderID:ids.student, text:'Member added', createdAt:serverTimestamp(),
    membershipEvent:{kind:'added',subjectID:ids.partner}};
  await assertFails(setDoc(doc(room,'messages','membership_1'), fake));
  await assertFails(setDoc(doc(room,'messages','membership_1'), validMessage('membership_1', ids.student)));
  await assertFails(membershipActivityBatch(db(ids.peer), roomID, [...members,ids.partner], 1, 'added', ids.partner, ids.peer).commit());
  await assertFails(membershipActivityBatch(client, roomID, [...members,ids.partner], 1, 'added', ids.peer, ids.student).commit());
  await assertFails(membershipActivityBatch(client, roomID, [...members,ids.partner], 2, 'added', ids.partner, ids.student).commit());
  await assertFails(membershipActivityBatch(client, roomID, [...members,ids.partner], 1, 'removed', ids.partner, ids.student).commit());
  await assertSucceeds(membershipActivityBatch(client, roomID, [...members,ids.partner], 1, 'added', ids.partner, ids.student).commit());
  await assertFails(membershipActivityBatch(client, roomID, [...members,ids.partner], 1, 'added', ids.partner, ids.student).commit());
});

test('membership activity records voluntary leave without allowing an active admin to abandon members', async () => {
  const roomID = 'group_leave-activity';
  const members = [ids.student, ids.peer, ids.supervisor];
  const client = db(ids.student);
  const room = doc(client, 'projects', ids.project, 'rooms', roomID);
  await assertSucceeds(setDoc(room, {memberIDs: members, adminID:ids.student, title:'Activity', createdAt:serverTimestamp()}));
  await assertFails(membershipActivityBatch(client, roomID, [ids.peer,ids.supervisor], 1, 'removed', ids.student, ids.student).commit());
  await assertSucceeds(membershipActivityBatch(db(ids.peer), roomID, [ids.student,ids.supervisor], 1, 'removed', ids.peer, ids.peer).commit());
  const event = doc(room,'messages','membership_1');
  await assertSucceeds(getDoc(event));
  await assertFails(getDoc(doc(db(ids.peer), event.path)));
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
    [`users/${ids.unassignedCoordinator}`]: {
      id: ids.unassignedCoordinator, status: 'active', roles: ['coordinator']
    },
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
    [`coordinatorAccess/${ids.unassignedCoordinator}`]: { cohortIDs: [] },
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

test('project read markers are owner-written, message-bound and monotonic', async () => {
  const project = ids.project;
  const time = Timestamp.fromMillis(1_700_000_100_000);
  const earlier = Timestamp.fromMillis(1_700_000_000_000);
  await seed({
    [messagePath(project, 'read-a')]: { id: 'read-a', senderID: ids.supervisor, text: 'First', createdAt: time },
    [messagePath(project, 'read-b')]: { id: 'read-b', senderID: ids.supervisor, text: 'Second', createdAt: time }
  });
  const ref = doc(db(ids.student), `projects/${project}/messageReadStates/${ids.student}`);
  await assertSucceeds(setDoc(ref, { messageID: 'read-a', createdAt: time }));
  await assertSucceeds(setDoc(ref, { messageID: 'read-b', createdAt: time }));
  await assertFails(setDoc(ref, { messageID: 'read-a', createdAt: time }));
  await assertFails(setDoc(ref, { messageID: 'seeded', createdAt: earlier }));
  await assertFails(setDoc(ref, { messageID: 'read-b', createdAt: earlier }));
  await assertFails(setDoc(doc(db(ids.supervisor), ref.path), { messageID: 'read-b', createdAt: time }));
  await assertFails(getDoc(doc(db(ids.coordinator), ref.path)));
  await assertFails(getDocs(collection(db(ids.student), `projects/${project}/messageReadStates`)));
});

test('message listener rejects new messages after enrolment is revoked', async () => {
  const uid = 'chat-listener-student';
  const projectID = 'chat-listener-project';
  const enrollment = `studentEnrollments/${uid}_${ids.cohort}`;
  await seed({
    [`users/${uid}`]: { id: uid, status: 'active', roles: ['student'] },
    [enrollment]: { studentID: uid, cohortID: ids.cohort, status: 'active' },
    [`projects/${projectID}`]: {
      id: projectID, cohortID: ids.cohort, status: 'active',
      studentIDs: [uid], supervisorIDs: [], industryPartnerIDs: []
    },
    [messagePath(projectID, 'message')]: {
      id: 'message', senderID: uid, text: 'Hello', createdAt: Timestamp.now()
    }
  });
  const client = db(uid);
  const messages = collection(client, `projects/${projectID}/messages`);
  let ready, finish;
  const initial = new Promise(resolve => { ready = resolve; });
  const outcome = new Promise(resolve => { finish = resolve; });
  const unsubscribe = onSnapshot(messages, { includeMetadataChanges: true }, snapshot => {
    if (snapshot.metadata.fromCache) return;
    if (snapshot.docs.some(message => message.id === 'after-revocation')) {
      finish('message leaked');
    } else if (snapshot.docs.some(message => message.id === 'message')) {
      ready('ready');
    }
  }, error => finish(error.code));
  try {
    const first = await withTimeout(Promise.race([initial, outcome]), 'Initial discussion snapshot did not arrive');
    assert.equal(first, 'ready');
    await seed({ [enrollment]: { studentID: uid, cohortID: ids.cohort, status: 'inactive' } });
    // The app observes the grant directly. Exercise the message listener separately
    // by changing its result set after revocation, even on emulators that leave idle queries open.
    await seed({ [messagePath(projectID, 'after-revocation')]:
      validMessage('after-revocation', ids.supervisor) });
    const result = await withTimeout(outcome, 'Listener did not reject the post-revocation update');
    assert.equal(result, 'permission-denied');
  } finally {
    unsubscribe();
  }
});

test('private conversation participants cannot read each other’s account and coordinator access records', async () => {
  await assertFails(getDoc(doc(db(ids.student), `users/${ids.coordinator}`)));
  await assertFails(getDoc(doc(db(ids.student), `coordinatorAccess/${ids.coordinator}`)));
  await assertFails(getDoc(doc(db(ids.coordinator), `users/${ids.student}`)));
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

test('messages reject unversioned edits and duplicate creation', async () => {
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

test('students and supervisors can escalate; only scoped coordinators can resolve escalations', async () => {
  const id = 'coordinator-escalation';
  const student = blocker(ids.student, id);
  const supervisor = blocker(ids.supervisor, id);
  const coordinator = blocker(ids.coordinator, id);
  await assertSucceeds(setDoc(student, report(id)));
  await assertFails(getDoc(coordinator));
  await assertFails(getDocs(coordinator.parent));
  await assertFails(updateDoc(student, {
    escalated: true, escalatedBy: ids.peer, escalatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(blocker(ids.unassignedCoordinator, id), {
    status: 'resolved', resolvedBy: ids.unassignedCoordinator, resolvedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(student, {
    escalated: true, escalatedBy: ids.student, escalatedAt: serverTimestamp()
  }));
  assert.equal((await assertSucceeds(getDoc(coordinator))).data().escalated, true);
  const escalated = await assertSucceeds(getDocs(query(coordinator.parent, where('escalated', '==', true))));
  assert.equal(escalated.docs.some(item => item.id === id), true);
  await assertFails(updateDoc(coordinator, {
    status: 'resolved', resolvedBy: ids.peer, resolvedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(coordinator, {
    status: 'resolved', resolvedBy: ids.coordinator, resolvedAt: serverTimestamp(),
    resolutionNote: 'Coordinator contacted the placement office.'
  }));
  assert.equal((await getDoc(student)).data().resolvedBy, ids.coordinator);

  const supervisorReport = blocker(ids.student, 'supervisor-escalation');
  await assertSucceeds(setDoc(supervisorReport, report('supervisor-escalation')));
  await assertSucceeds(updateDoc(blocker(ids.supervisor, 'supervisor-escalation'), {
    escalated: true, escalatedBy: ids.supervisor, escalatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(blocker(ids.peer, 'supervisor-escalation'), {
    escalated: true, escalatedBy: ids.peer, escalatedAt: serverTimestamp()
  }));
});

test('private blocker conversations are pair-scoped and require atomic notifications', async () => {
  const blockerID = 'private-conversation';
  const otherCoordinator = 'private-other-coordinator';
  const path = `projects/${ids.project}/blockers/${blockerID}/conversations/${ids.coordinator}`;
  await seed({
    [`users/${otherCoordinator}`]: { id: otherCoordinator, status: 'active', roles: ['coordinator'] },
    [`coordinatorAccess/${otherCoordinator}`]: { cohortIDs: [ids.cohort] },
    [`projects/${ids.project}/blockers/${blockerID}`]: {
      id: blockerID, studentID: ids.student, text: 'Need help', status: 'open',
      createdAt: Timestamp.now(), escalated: true, escalatedBy: ids.student, escalatedAt: Timestamp.now()
    }
  });
  const message = (store, id) => doc(store, `${path}/messages/${id}`);
  const note = (id, recipient) => ({
    id, recipientID: recipient, title: 'New private message',
    message: 'You have a new private blocker message.', destination: 'blockerMessage',
    recordID: ids.project, blockerID, coordinatorID: ids.coordinator,
    createdAt: serverTimestamp(), readAt: null
  });
  const coordinator = db(ids.coordinator);
  const student = db(ids.student);
  await assertSucceeds(getDoc(doc(coordinator, path)));
  await assertSucceeds(getDoc(message(coordinator, 'private-one')));
  await assertFails(setDoc(doc(student, path), {
    id: ids.coordinator, studentID: ids.student, coordinatorName: 'Coordinator', createdAt: serverTimestamp()
  }));
  const withoutEscalation = 'private-unreported';
  await seed({
    [`projects/${ids.project}/blockers/${withoutEscalation}`]: {
      id: withoutEscalation, studentID: ids.student, text: 'Not escalated', status: 'open', createdAt: Timestamp.now()
    }
  });
  await assertFails(getDocs(collection(coordinator,
    `projects/${ids.project}/blockers/${withoutEscalation}/conversations/${ids.coordinator}/messages`)));
  const first = writeBatch(coordinator);
  first.set(doc(coordinator, path), {
    id: ids.coordinator, studentID: ids.student, coordinatorName: 'Coordinator', createdAt: serverTimestamp()
  });
  first.set(message(coordinator, 'private-one'), validMessage('private-one', ids.coordinator));
  first.set(doc(coordinator, `users/${ids.student}/notifications/private-one`), note('private-one', ids.student));
  await assertSucceeds(first.commit());
  assert.equal((await assertSucceeds(getDocs(collection(student, `${path}/messages`)))).size, 1);
  const firstMessage = await assertSucceeds(getDoc(message(student, 'private-one')));
  const studentMarker = doc(student, `${path}/readStates/${ids.student}`);
  const firstPosition = { messageID: 'private-one', createdAt: firstMessage.data().createdAt };
  await assertSucceeds(setDoc(studentMarker, firstPosition));
  await assertSucceeds(getDoc(studentMarker));
  await assertFails(getDoc(doc(coordinator, studentMarker.path)));
  await assertFails(setDoc(doc(coordinator, studentMarker.path), firstPosition));
  await assertFails(getDocs(collection(student, `${path}/readStates`)));
  await assertFails(setDoc(studentMarker, { ...firstPosition, messageID: 'not-a-message' }));
  await assertFails(getDoc(doc(db(ids.supervisor), `${path}/readStates/${ids.supervisor}`)));
  assert.equal((await assertSucceeds(getDocs(collection(student,
    `projects/${ids.project}/blockers/${blockerID}/conversations`)))).size, 1);
  for (const uid of [ids.peer, ids.supervisor, ids.partner, ids.unassignedCoordinator, otherCoordinator]) {
    await assertFails(getDocs(collection(db(uid), `${path}/messages`)));
  }
  await assertFails(setDoc(message(student, 'missing-note'), validMessage('missing-note', ids.student)));
  await assertFails(setDoc(doc(student, `users/${ids.coordinator}/notifications/forged-note`),
    note('forged-note', ids.coordinator)));
  const forged = writeBatch(student);
  forged.set(message(student, 'forged-recipient'), validMessage('forged-recipient', ids.student));
  forged.set(doc(student, `users/${ids.peer}/notifications/forged-recipient`), note('forged-recipient', ids.peer));
  await assertFails(forged.commit());
  const reply = writeBatch(student);
  reply.set(message(student, 'private-reply'), validMessage('private-reply', ids.student));
  reply.set(doc(student, `users/${ids.coordinator}/notifications/private-reply`), note('private-reply', ids.coordinator));
  await assertSucceeds(reply.commit());
  await assertFails(updateDoc(message(coordinator, 'private-one'), { text: 'changed' }));
  await assertFails(deleteDoc(message(coordinator, 'private-one')));
  await seed({ [`coordinatorAccess/${ids.coordinator}`]: { cohortIDs: [] } });
  await assertFails(getDocs(collection(coordinator, `${path}/messages`)));
  await assertFails(getDocs(collection(student, `${path}/messages`)));
  await assertFails(getDoc(studentMarker));
  await seed({ [`coordinatorAccess/${ids.coordinator}`]: { cohortIDs: [ids.cohort] } });
  await seed({ [`studentEnrollments/${ids.student}_${ids.cohort}`]: {
    studentID: ids.student, cohortID: ids.cohort, status: 'inactive'
  } });
  await assertFails(getDocs(collection(coordinator, `${path}/messages`)));
  await assertFails(getDocs(collection(student, `${path}/messages`)));
  await seed({ [`studentEnrollments/${ids.student}_${ids.cohort}`]: {
    studentID: ids.student, cohortID: ids.cohort, status: 'active'
  } });
});

const meeting = (uid, id) => doc(db(uid), 'projects', ids.project, 'meetingRequests', id);
const teamMeeting = (uid, id) => doc(db(uid), 'projects', ids.project, 'teamMeetings', id);
const teamRequest = (id, organizerID, invitees, patch = {}) => ({
  id, projectID: ids.project, organizerID, participantIDs: [organizerID, ...invitees],
  responses: Object.fromEntries(invitees.map(uid => [uid, 'pending'])),
  startsAt: Timestamp.fromMillis(Date.now() + 3600000), mode: 'teams',
  agenda: 'Discuss the project', createdAt: serverTimestamp(), cancelled: false, ...patch
});

const meetingNotes = {
  invited: ['Meeting invitation', 'You have been invited to a project meeting.'],
  scheduled: ['Meeting scheduled', 'A project meeting has been scheduled for you.'],
  accepted: ['Meeting accepted', 'A participant accepted your meeting invitation.'],
  declined: ['Meeting declined', 'A participant declined your meeting invitation.'],
  cancelled: ['Meeting cancelled', 'A project meeting has been cancelled.'],
  link: ['Teams link added', 'A Teams link was added to a project meeting.'],
  rescheduleProposed: ['Meeting time proposed', 'A new time was proposed for a project meeting.'],
  rescheduleAccepted: ['Meeting time accepted', 'A participant accepted the proposed meeting time.'],
  rescheduleDeclined: ['Meeting time declined', 'A participant declined the proposed time; the original time remains.'],
  rescheduled: ['Meeting rescheduled', 'The new meeting time was confirmed.']
};
const addMeetingNote = (batch, store, recipient, eventID, meetingID, kind, event, patch = {}) => {
  const [title, message] = meetingNotes[event];
  batch.set(doc(store, 'users', recipient, 'notifications', eventID), {
    id: eventID, recipientID: recipient, title, message, destination: 'meeting',
    recordID: ids.project, meetingID, meetingKind: kind,
    createdAt: serverTimestamp(), readAt: null, ...patch
  });
};

test('meeting notifications accompany team invitations, responses, links and cancellations', async () => {
  const id = 'notification-team';
  const partner = db(ids.partner);
  let batch = writeBatch(partner);
  batch.set(doc(partner, 'projects', ids.project, 'teamMeetings', id),
    teamRequest(id, ids.partner, [ids.student, ids.supervisor], {notificationEventID: 'team-invite'}));
  for (const recipient of [ids.student, ids.supervisor]) {
    addMeetingNote(batch, partner, recipient, 'team-invite', id, 'team', 'invited');
  }
  await assertSucceeds(batch.commit());

  const student = db(ids.student);
  batch = writeBatch(student);
  batch.update(doc(student, 'projects', ids.project, 'teamMeetings', id),
    new FieldPath('responses', ids.student), 'accepted',
    'updatedAt', serverTimestamp(), 'notificationEventID', 'team-accept');
  addMeetingNote(batch, student, ids.partner, 'team-accept', id, 'team', 'accepted');
  await assertSucceeds(batch.commit());

  const supervisor = db(ids.supervisor);
  batch = writeBatch(supervisor);
  batch.update(doc(supervisor, 'projects', ids.project, 'teamMeetings', id),
    new FieldPath('responses', ids.supervisor), 'declined',
    'updatedAt', serverTimestamp(), 'notificationEventID', 'team-decline');
  addMeetingNote(batch, supervisor, ids.partner, 'team-decline', id, 'team', 'declined');
  await assertSucceeds(batch.commit());

  batch = writeBatch(student);
  batch.update(doc(student, 'projects', ids.project, 'teamMeetings', id), {
    teamsLink: 'https://teams.microsoft.com/meet/123', updatedAt: serverTimestamp(),
    notificationEventID: 'team-link-note'
  });
  for (const recipient of [ids.partner, ids.supervisor]) {
    addMeetingNote(batch, student, recipient, 'team-link-note', id, 'team', 'link');
  }
  await assertSucceeds(batch.commit());

  batch = writeBatch(partner);
  batch.update(doc(partner, 'projects', ids.project, 'teamMeetings', id), {
    cancelled: true, updatedAt: serverTimestamp(), notificationEventID: 'team-cancel'
  });
  for (const recipient of [ids.student, ids.supervisor]) {
    addMeetingNote(batch, partner, recipient, 'team-cancel', id, 'team', 'cancelled');
  }
  await assertSucceeds(batch.commit());
  for (const [recipient, eventID] of [[ids.student, 'team-invite'], [ids.partner, 'team-accept'],
    [ids.partner, 'team-decline'], [ids.supervisor, 'team-link-note'], [ids.student, 'team-cancel']]) {
    assert.equal((await assertSucceeds(getDoc(doc(db(recipient), 'users', recipient, 'notifications', eventID)))).exists(), true);
  }
});

test('meeting notifications accompany legacy requests, decisions and cancellations', async () => {
  const student = db(ids.student);
  const supervisor = db(ids.supervisor);
  let batch = writeBatch(student);
  batch.set(doc(student, 'projects', ids.project, 'meetingRequests', 'notification-legacy'),
    {...request('notification-legacy'), notificationEventID: 'legacy-invite'});
  addMeetingNote(batch, student, ids.supervisor, 'legacy-invite', 'notification-legacy', 'legacy', 'invited');
  await assertSucceeds(batch.commit());
  batch = writeBatch(supervisor);
  batch.update(doc(supervisor, 'projects', ids.project, 'meetingRequests', 'notification-legacy'), {
    status: 'accepted', updatedAt: serverTimestamp(), notificationEventID: 'legacy-accept'
  });
  addMeetingNote(batch, supervisor, ids.student, 'legacy-accept', 'notification-legacy', 'legacy', 'accepted');
  await assertSucceeds(batch.commit());
  batch = writeBatch(student);
  batch.update(doc(student, 'projects', ids.project, 'meetingRequests', 'notification-legacy'), {
    status: 'cancelled', updatedAt: serverTimestamp(), notificationEventID: 'legacy-cancel'
  });
  addMeetingNote(batch, student, ids.supervisor, 'legacy-cancel', 'notification-legacy', 'legacy', 'cancelled');
  await assertSucceeds(batch.commit());

  batch = writeBatch(supervisor);
  batch.set(doc(supervisor, 'projects', ids.project, 'meetingRequests', 'notification-direct'), {
    ...request('notification-direct'), status: 'accepted', scheduledBySupervisor: true,
    notificationEventID: 'legacy-scheduled'
  });
  addMeetingNote(batch, supervisor, ids.student, 'legacy-scheduled', 'notification-direct', 'legacy', 'scheduled');
  await assertSucceeds(batch.commit());

  await assertSucceeds(setDoc(meeting(ids.student, 'notification-old'), request('notification-old')));
  batch = writeBatch(supervisor);
  batch.update(doc(supervisor, 'projects', ids.project, 'meetingRequests', 'notification-old'), {
    status: 'declined', updatedAt: serverTimestamp(), notificationEventID: 'legacy-decline'
  });
  addMeetingNote(batch, supervisor, ids.student, 'legacy-decline', 'notification-old', 'legacy', 'declined');
  await assertSucceeds(batch.commit());
});

test('legacy rescheduling allows student proposals and preserves the old time when declined', async () => {
  const projectID = ids.project;
  const meetingID = 'legacy-reschedule';
  const supervisor = db(ids.supervisor);
  const student = db(ids.student);
  const supervisorRef = doc(supervisor, 'projects', projectID, 'meetingRequests', meetingID);
  const studentRef = doc(student, 'projects', projectID, 'meetingRequests', meetingID);
  const original = Timestamp.fromMillis(Date.now() + 3600000);
  const proposed = Timestamp.fromMillis(Date.now() + 7200000);
  await assertSucceeds(setDoc(supervisorRef, {
    ...request(meetingID), status: 'accepted', scheduledBySupervisor: true,
    startsAt: original, notificationEventID: 'legacy-base'
  }));
  let batch = writeBatch(supervisor);
  batch.update(supervisorRef, {
    rescheduleStartsAt: proposed, rescheduleProposedBy: ids.supervisor,
    rescheduleResponses: {[ids.student]: 'pending'}, reschedulePendingCount: 1,
    updatedAt: serverTimestamp(), notificationEventID: 'legacy-reschedule-proposal'
  });
  addMeetingNote(batch, supervisor, ids.student, 'legacy-reschedule-proposal', meetingID,
    'legacy', 'rescheduleProposed');
  await assertSucceeds(batch.commit());

  batch = writeBatch(student);
  batch.update(studentRef, new FieldPath('rescheduleResponses', ids.student), 'declined',
    'rescheduleStartsAt', deleteField(), 'rescheduleProposedBy', deleteField(),
    'reschedulePendingCount', deleteField(), 'updatedAt', serverTimestamp(),
    'notificationEventID', 'legacy-reschedule-declined');
  addMeetingNote(batch, student, ids.supervisor, 'legacy-reschedule-declined', meetingID,
    'legacy', 'rescheduleDeclined');
  await assertSucceeds(batch.commit());
  assert.equal((await getDoc(studentRef)).data().startsAt.toMillis(), original.toMillis());

  batch = writeBatch(supervisor);
  batch.update(supervisorRef, {
    rescheduleStartsAt: proposed, rescheduleProposedBy: ids.supervisor,
    rescheduleResponses: {[ids.student]: 'pending'}, reschedulePendingCount: 1,
    updatedAt: serverTimestamp(), notificationEventID: 'legacy-reschedule-proposal-2'
  });
  addMeetingNote(batch, supervisor, ids.student, 'legacy-reschedule-proposal-2', meetingID,
    'legacy', 'rescheduleProposed');
  await assertSucceeds(batch.commit());
  batch = writeBatch(student);
  batch.update(studentRef, new FieldPath('rescheduleResponses', ids.student), 'accepted',
    'startsAt', proposed, 'rescheduleStartsAt', deleteField(), 'rescheduleProposedBy', deleteField(),
    'reschedulePendingCount', deleteField(), 'updatedAt', serverTimestamp(),
    'notificationEventID', 'legacy-reschedule-accepted');
  addMeetingNote(batch, student, ids.supervisor, 'legacy-reschedule-accepted', meetingID,
    'legacy', 'rescheduled');
  await assertSucceeds(batch.commit());
  assert.equal((await getDoc(studentRef)).data().startsAt.toMillis(), proposed.toMillis());
  await assertSucceeds(updateDoc(studentRef, {
    rescheduleStartsAt: original, rescheduleProposedBy: ids.student,
    rescheduleResponses: {[ids.supervisor]: 'pending'}, reschedulePendingCount: 1,
    updatedAt: serverTimestamp(), notificationEventID: 'student-proposal'
  }));
});

test('team rescheduling applies only after every invitee accepts', async () => {
  const meetingID = 'team-reschedule';
  const organizer = db(ids.partner);
  const student = db(ids.student);
  const supervisor = db(ids.supervisor);
  const stores = {[ids.partner]: organizer, [ids.student]: student, [ids.supervisor]: supervisor};
  const ref = uid => doc(stores[uid], 'projects', ids.project, 'teamMeetings', meetingID);
  const original = Timestamp.fromMillis(Date.now() + 3600000);
  const proposed = Timestamp.fromMillis(Date.now() + 7200000);
  await assertSucceeds(setDoc(ref(ids.partner), teamRequest(meetingID, ids.partner, [ids.student, ids.supervisor], {
    startsAt: original
  })));
  await assertSucceeds(updateDoc(ref(ids.student), {
    responses: {[ids.student]: 'accepted', [ids.supervisor]: 'pending'}, updatedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(ref(ids.supervisor), {
    responses: {[ids.student]: 'accepted', [ids.supervisor]: 'accepted'}, updatedAt: serverTimestamp()
  }));
  let batch = writeBatch(organizer);
  batch.update(ref(ids.partner), {
    rescheduleStartsAt: proposed, rescheduleProposedBy: ids.partner,
    rescheduleResponses: {[ids.student]: 'pending', [ids.supervisor]: 'pending'},
    reschedulePendingCount: 2, updatedAt: serverTimestamp(),
    notificationEventID: 'team-reschedule-proposal'
  });
  for (const recipient of [ids.student, ids.supervisor]) {
    addMeetingNote(batch, organizer, recipient, 'team-reschedule-proposal', meetingID,
      'team', 'rescheduleProposed');
  }
  await assertSucceeds(batch.commit());

  batch = writeBatch(student);
  batch.update(ref(ids.student), new FieldPath('rescheduleResponses', ids.student), 'accepted',
    'reschedulePendingCount', 1, 'updatedAt', serverTimestamp(),
    'notificationEventID', 'team-reschedule-first');
  addMeetingNote(batch, student, ids.partner, 'team-reschedule-first', meetingID,
    'team', 'rescheduleAccepted');
  await assertSucceeds(batch.commit());
  assert.equal((await getDoc(ref(ids.partner))).data().startsAt.toMillis(), original.toMillis());

  batch = writeBatch(supervisor);
  batch.update(ref(ids.supervisor), new FieldPath('rescheduleResponses', ids.supervisor), 'accepted',
    'startsAt', proposed, 'rescheduleStartsAt', deleteField(), 'rescheduleProposedBy', deleteField(),
    'reschedulePendingCount', deleteField(), 'updatedAt', serverTimestamp(),
    'notificationEventID', 'team-reschedule-final');
  for (const recipient of [ids.partner, ids.student]) {
    addMeetingNote(batch, supervisor, recipient, 'team-reschedule-final', meetingID,
      'team', 'rescheduled');
  }
  await assertSucceeds(batch.commit());
  assert.equal((await getDoc(ref(ids.partner))).data().startsAt.toMillis(), proposed.toMillis());
  const studentProposal = {
    rescheduleStartsAt: original, rescheduleProposedBy: ids.student,
    rescheduleResponses: {[ids.partner]: 'pending', [ids.supervisor]: 'pending'},
    reschedulePendingCount: 2, updatedAt: serverTimestamp(), notificationEventID: 'student-time'
  };
  await assertFails(updateDoc(ref(ids.student), {...studentProposal,
    rescheduleResponses: {[ids.supervisor]: 'pending'}, reschedulePendingCount: 1}));
  batch = writeBatch(student);
  batch.update(ref(ids.student), studentProposal);
  for (const recipient of [ids.partner, ids.supervisor]) {
    addMeetingNote(batch, student, recipient, 'student-time', meetingID, 'team', 'rescheduleProposed');
  }
  await assertSucceeds(batch.commit());
  batch = writeBatch(organizer);
  batch.update(ref(ids.partner), new FieldPath('rescheduleResponses', ids.partner), 'accepted',
    'reschedulePendingCount', 1, 'updatedAt', serverTimestamp(), 'notificationEventID', 'organizer-reply');
  addMeetingNote(batch, organizer, ids.student, 'organizer-reply', meetingID, 'team', 'rescheduleAccepted');
  await assertSucceeds(batch.commit());
  assert.equal((await getDoc(ref(ids.student))).data().startsAt.toMillis(), proposed.toMillis());
});

test('meeting notifications reject unrelated recipients, forged content and replay', async () => {
  const student = db(ids.student);
  for (const [eventID, recipient, patch] of [
    ['fake-recipient', ids.peer, {}],
    ['fake-content', ids.supervisor, {message: 'Forged message'}],
    ['fake-kind', ids.supervisor, {meetingKind: 'team'}]
  ]) {
    const batch = writeBatch(student);
    batch.set(doc(student, 'projects', ids.project, 'meetingRequests', eventID),
      {...request(eventID), notificationEventID: eventID});
    addMeetingNote(batch, student, recipient, eventID, eventID, 'legacy', 'invited', patch);
    await assertFails(batch.commit());
    await assertFails(getDoc(doc(student, 'projects', ids.project, 'meetingRequests', eventID)));
  }
  const replay = writeBatch(student);
  addMeetingNote(replay, student, ids.supervisor, 'legacy-invite', 'notification-legacy', 'legacy', 'invited');
  await assertFails(replay.commit());
  const outsider = db(ids.peer);
  const forged = writeBatch(outsider);
  addMeetingNote(forged, outsider, ids.supervisor, 'fake-actor', 'notification-legacy', 'legacy', 'invited');
  await assertFails(forged.commit());
});

test('meeting notifications preserve simultaneous responses', async () => {
  const id = 'notification-concurrent';
  const partner = db(ids.partner);
  await assertSucceeds(setDoc(doc(partner, 'projects', ids.project, 'teamMeetings', id),
    teamRequest(id, ids.partner, [ids.student, ids.supervisor])));
  await Promise.all([[ids.student, 'accepted'], [ids.supervisor, 'declined']].map(async ([uid, decision]) => {
    const store = db(uid);
    const batch = writeBatch(store);
    batch.update(doc(store, 'projects', ids.project, 'teamMeetings', id),
      new FieldPath('responses', uid), decision, 'updatedAt', serverTimestamp(), 'notificationEventID', `concurrent-${uid}`);
    addMeetingNote(batch, store, ids.partner, `concurrent-${uid}`, id, 'team', decision);
    await assertSucceeds(batch.commit());
  }));
  const result = await getDoc(doc(partner, 'projects', ids.project, 'teamMeetings', id));
  assert.deepEqual(result.data().responses, {[ids.student]: 'accepted', [ids.supervisor]: 'declined'});

});

test('assigned participants can organise meetings with individual responses', async () => {
  const id = 'team-participation';
  const invitees = [ids.student, ids.supervisor];
  await assertSucceeds(setDoc(teamMeeting(ids.partner, id), teamRequest(id, ids.partner, invitees)));
  for (const uid of [ids.partner, ...invitees]) {
    await assertSucceeds(getDoc(teamMeeting(uid, id)));
    await assertSucceeds(getDocs(query(teamMeeting(uid, id).parent, where('participantIDs', 'array-contains', uid))));
  }
  await assertFails(getDoc(teamMeeting(ids.peer, id)));
  await assertFails(getDoc(teamMeeting(ids.coordinator, id)));
  await assertFails(getDocs(teamMeeting(ids.peer, id).parent));
  await assertFails(updateDoc(teamMeeting(ids.student, id), {
    responses: { [ids.student]: 'accepted', [ids.supervisor]: 'accepted' }, updatedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(teamMeeting(ids.student, id), {
    responses: { [ids.student]: 'accepted', [ids.supervisor]: 'pending' }, updatedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(teamMeeting(ids.supervisor, id), {
    responses: { [ids.student]: 'accepted', [ids.supervisor]: 'declined' }, updatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(teamMeeting(ids.supervisor, id), {
    responses: { [ids.student]: 'accepted', [ids.supervisor]: 'accepted' }, updatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(teamMeeting(ids.student, id), { cancelled: true, updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(teamMeeting(ids.partner, id), { cancelled: true, updatedAt: serverTimestamp() }));
  await assertFails(deleteDoc(teamMeeting(ids.partner, id)));
});

test('independent concurrent responses preserve other invitees, including UIDs with dots', async () => {
  const projectID = 'team-concurrent-project';
  const dotted = 'student.with.dots';
  const id = 'concurrent';
  await seed({
    [`users/${dotted}`]: { id: dotted, status: 'active', roles: ['student'] },
    [`studentEnrollments/${dotted}_${ids.cohort}`]: {
      studentID: dotted, cohortID: ids.cohort, status: 'active'
    },
    [`projects/${projectID}`]: {
      id: projectID, cohortID: ids.cohort, status: 'active',
      studentIDs: [dotted], supervisorIDs: [ids.supervisor], industryPartnerIDs: [ids.partner]
    }
  });
  const ref = uid => doc(db(uid), 'projects', projectID, 'teamMeetings', id);
  await assertSucceeds(setDoc(ref(ids.partner), teamRequest(id, ids.partner, [dotted, ids.supervisor], {
    projectID
  })));
  await Promise.all([
    assertSucceeds(updateDoc(ref(dotted), new FieldPath('responses', dotted), 'accepted',
      'updatedAt', serverTimestamp())),
    assertSucceeds(updateDoc(ref(ids.supervisor), new FieldPath('responses', ids.supervisor), 'declined',
      'updatedAt', serverTimestamp()))
  ]);
  assert.deepEqual((await getDoc(ref(ids.partner))).data().responses, {
    [dotted]: 'accepted', [ids.supervisor]: 'declined'
  });
});

test('team invitations cap notifyable invitees and protect older oversized meetings', async () => {
  const projectID = 'team-large-project';
  const students = Array.from({ length: 12 }, (_, index) => `team-large-student-${index}`);
  const id = 'maximum-notifyable';
  await seed({
    [`projects/${projectID}`]: {
      id: projectID, cohortID: ids.cohort, status: 'active',
      studentIDs: students, supervisorIDs: [ids.supervisor], industryPartnerIDs: [ids.partner]
    }
  });
  const organizer = db(ids.supervisor);
  const invitees = [ids.partner, ...students.slice(0, 9)];
  const reference = doc(organizer, 'projects', projectID, 'teamMeetings', id);
  const batch = writeBatch(organizer);
  batch.set(reference, teamRequest(id, ids.supervisor, invitees, {
    projectID, notificationEventID: 'maximum-invite'
  }));
  for (const recipient of invitees) {
    addMeetingNote(batch, organizer, recipient, 'maximum-invite', id, 'team', 'invited', {recordID: projectID});
  }
  await assertSucceeds(batch.commit());
  await assertSucceeds(getDoc(doc(db(ids.partner), 'projects', projectID, 'teamMeetings', id)));

  const oversizedID = 'too-many-invitees';
  const oversized = doc(organizer, 'projects', projectID, 'teamMeetings', oversizedID);
  await assertFails(setDoc(oversized, teamRequest(oversizedID, ids.supervisor, [ids.partner, ...students], {
    projectID
  })));

  const existingID = 'existing-oversized';
  const participants = [ids.supervisor, ids.partner, ...students];
  await environment.withSecurityRulesDisabled(async context => {
    await setDoc(doc(context.firestore(), 'projects', projectID, 'teamMeetings', existingID),
      teamRequest(existingID, ids.supervisor, participants.slice(1), {projectID}));
  });
  await assertFails(updateDoc(doc(organizer, 'projects', projectID, 'teamMeetings', existingID), {
    cancelled: true, updatedAt: serverTimestamp(), notificationEventID: 'oversized-cancel'
  }));
  await assertFails(updateDoc(doc(organizer, 'projects', projectID, 'teamMeetings', existingID), {
    teamsLink: 'https://teams.microsoft.com/meet/123', updatedAt: serverTimestamp(),
    notificationEventID: 'oversized-link'
  }));
});

test('coordinator schedules a private academic meeting, receives a response and loses access on revocation', async () => {
  const id = 'coordinator-academic';
  const coordinator = db(ids.coordinator);
  const ref = doc(coordinator, 'projects', ids.project, 'teamMeetings', id);
  const invitees = [ids.student, ids.supervisor];
  const batch = writeBatch(coordinator);
  batch.set(ref, teamRequest(id, ids.coordinator, invitees, {
    coordinatorOrganized: true, notificationEventID: 'coord-invite'
  }));
  for (const uid of invitees) addMeetingNote(batch, coordinator, uid, 'coord-invite', id, 'team', 'invited');
  await assertSucceeds(batch.commit());
  const inbox = query(ref.parent, where('organizerID', '==', ids.coordinator), where('coordinatorOrganized', '==', true));
  assert.equal((await assertSucceeds(getDocs(inbox))).size, 1);
  for (const uid of invitees) await assertSucceeds(getDoc(teamMeeting(uid, id)));
  for (const uid of [ids.peer, ids.partner, ids.unassignedCoordinator]) await assertFails(getDoc(teamMeeting(uid, id)));
  const student = db(ids.student);
  const accept = writeBatch(student);
  accept.update(doc(student, 'projects', ids.project, 'teamMeetings', id),
    new FieldPath('responses', ids.student), 'accepted',
    'updatedAt', serverTimestamp(), 'notificationEventID', 'coord-accepted');
  addMeetingNote(accept, student, ids.coordinator, 'coord-accepted', id, 'team', 'accepted');
  await assertSucceeds(accept.commit());
  await assertFails(updateDoc(ref, { coordinatorOrganized: false, updatedAt: serverTimestamp() }));
  await seed({ ['coordinatorAccess/' + ids.coordinator]: {cohortIDs: []} });
  try {
    await assertFails(getDoc(ref));
    await assertFails(getDocs(inbox));
    await assertFails(updateDoc(ref, {cancelled: true, updatedAt: serverTimestamp()}));
  } finally {
    await seed({ ['coordinatorAccess/' + ids.coordinator]: {cohortIDs: [ids.cohort]} });
  }
  await assertSucceeds(updateDoc(ref, {cancelled: true, updatedAt: serverTimestamp()}));
});

test('coordinator invitations require cohort authority and assigned academic invitees', async () => {
  const id = 'coord-scope';
  for (const [organizer, invitee] of [
    [ids.student, ids.supervisor], [ids.unassignedCoordinator, ids.student],
    [ids.coordinator, ids.partner], [ids.coordinator, ids.unassignedSupervisor]
  ]) {
    await assertFails(setDoc(teamMeeting(organizer, id),
      teamRequest(id, organizer, [invitee], {coordinatorOrganized: true})));
  }
  await assertSucceeds(setDoc(teamMeeting(ids.supervisor, id), teamRequest(id, ids.supervisor, [ids.student])));
  await assertFails(getDoc(teamMeeting(ids.coordinator, id)));
});

test('team invitations reject forged, unassigned and invalid participants or decisions', async () => {
  const id = 'team-invalid';
  const reference = teamMeeting(ids.student, id);
  for (const patch of [
    { organizerID: ids.partner }, { participantIDs: [ids.student, ids.student] },
    { participantIDs: [ids.student, ids.partner, ids.coordinator], responses: { [ids.partner]: 'pending', [ids.coordinator]: 'pending' } },
    { responses: { [ids.partner]: 'accepted' } }, { responses: {} },
    { agenda: ' ' }, { startsAt: Timestamp.fromMillis(1) }, { cancelled: true },
    { teamsLink: 'https://other.example/meet/123' }, { mode: 'campus', teamsLink: 'https://teams.live.com/meet/123' }
  ]) {
    await assertFails(setDoc(reference, teamRequest(id, ids.student, [ids.partner], patch)));
  }
  await assertFails(setDoc(teamMeeting(ids.coordinator, id), teamRequest(id, ids.coordinator, [ids.student])));
  await assertSucceeds(setDoc(reference, teamRequest(id, ids.student, [ids.partner])));
  await assertFails(updateDoc(teamMeeting(ids.partner, id), {
    responses: { [ids.partner]: 'accepted' }, agenda: 'Forged', updatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(teamMeeting(ids.student, id), {
    responses: { [ids.partner]: 'accepted' }, updatedAt: serverTimestamp()
  }));
  await assertSucceeds(updateDoc(teamMeeting(ids.partner, id), {
    responses: { [ids.partner]: 'accepted' }, updatedAt: serverTimestamp()
  }));
});

test('team Teams links are validated and only an organiser or accepted invitee may add one', async () => {
  const id = 'team-link';
  const link = 'https://teams.microsoft.com/meet/123?p=abc';
  await assertSucceeds(setDoc(teamMeeting(ids.student, id), teamRequest(id, ids.student, [ids.partner])));
  await assertFails(updateDoc(teamMeeting(ids.partner, id), { teamsLink: link, updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(teamMeeting(ids.partner, id), {
    responses: { [ids.partner]: 'accepted' }, updatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(teamMeeting(ids.partner, id), { teamsLink: 'https://example.org/meet/123', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(teamMeeting(ids.partner, id), { teamsLink: link, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(teamMeeting(ids.student, id), { teamsLink: 'https://teams.live.com/meet/456', updatedAt: serverTimestamp() }));
});

test('team meeting permissions follow live membership, account status and project closure', async () => {
  const id = 'team-revocation';
  const project = `projects/${ids.project}`;
  const account = `users/${ids.partner}`;
  const update = (path, fields) => environment.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(), path), fields);
  });
  await assertSucceeds(setDoc(teamMeeting(ids.student, id), teamRequest(id, ids.student, [ids.partner])));
  try {
    await update(project, { industryPartnerIDs: [] });
    await assertFails(getDoc(teamMeeting(ids.partner, id)));
    await assertFails(updateDoc(teamMeeting(ids.partner, id), {
      responses: { [ids.partner]: 'accepted' }, updatedAt: serverTimestamp()
    }));
    await update(project, { industryPartnerIDs: [ids.partner] });
    await update(account, { status: 'suspended' });
    await assertFails(getDoc(teamMeeting(ids.partner, id)));
    await update(account, { status: 'active' });
    await update(project, { status: 'completed' });
    await assertSucceeds(getDoc(teamMeeting(ids.partner, id)));
    await assertFails(updateDoc(teamMeeting(ids.partner, id), {
      responses: { [ids.partner]: 'accepted' }, updatedAt: serverTimestamp()
    }));
  } finally {
    await update(account, { status: 'active' });
    await update(project, { status: 'active', industryPartnerIDs: [ids.partner] });
  }
});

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
test('assigned project participants upload PDFs and only the uploader deletes', async () => {
  await seed({
    ['projects/' + fileProject]: fileMembers,
    ['users/' + ids.student]: { id: ids.student, displayName: ids.student, status: 'active', roles: ['student'] },
    ['users/' + ids.coordinator]: { id: ids.coordinator, displayName: ids.coordinator, status: 'active', roles: ['coordinator'] },
    ['users/' + ids.unassignedSupervisor]: { id: ids.unassignedSupervisor, displayName: ids.unassignedSupervisor, status: 'active', roles: ['supervisor'] },
    ['users/' + ids.supervisor]: { id: ids.supervisor, displayName: ids.supervisor, status: 'active', roles: ['supervisor'] },
    ['users/' + ids.partner]: { id: ids.partner, displayName: ids.partner, status: 'active', roles: ['industryPartner'] }
  });
  for (const owner of [ids.supervisor, ids.partner, ids.student]) {
    const id = 'file-' + owner;
    const ref = fileRef(owner, id);
    const data = fileData(id, owner);
    for (const bad of [{ uploaderName: 'Other' }, { uploadedBy: ids.peer }, { contentType: 'image/jpeg' },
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
    await assertSucceeds(deleteDoc(ref));
  }
});
test('project file pages handle timestamp ties and recheck membership on every page', async () => {
  const project = 'projects/paged-files';
  const uploadedAt = Timestamp.now();
  const records = { [project]: fileMembers };
  for (let i = 0; i < 12; i++) {
    const id = 'file-' + i;
    records[project + '/files/' + id] = { ...fileData(id, ids.student), uploadedAt };
  }
  await seed(records);
  const files = collection(db(ids.student), project + '/files');
  const page = query(files, orderBy('uploadedAt', 'desc'), limit(11));
  const first = await getDocs(page);
  assert.equal(first.size, 11);
  const next = query(page, startAfter(first.docs[9]));
  const second = await getDocs(next);
  assert.equal(second.size, 2);
  assert.equal(second.docs[0].id, first.docs[10].id);
  assert.equal(new Set([...first.docs.slice(0, 10), ...second.docs].map(d => d.id)).size, 12);
  await seed({ [project]: { ...fileMembers, studentIDs: [] } });
  await assertFails(getDocs(next));
});

test('student project files require continuous membership and active enrolment', async () => {
  const uid = ids.student;
  const project = 'projects/' + fileProject;
  const path = 'studentEnrollments/' + uid + '_' + ids.cohort;
  const grant = {id: uid + '_' + ids.cohort, studentID: uid, cohortID: ids.cohort, status: 'active'};
  const ref = fileRef(uid, 'student-owned');
  const upload = () => setDoc(fileRef(uid, 'second'), fileData('second', uid));
  await seed({[project]: fileMembers, [path]: grant,
    ['users/' + uid]: {id: uid, displayName: uid, status: 'active', roles: ['student']}});
  try {
    await assertSucceeds(setDoc(ref, fileData('student-owned', uid)));
    await seed({[path]: {...grant, status: 'inactive'}});
    await assertFails(upload());
    await assertFails(deleteDoc(ref));
    await seed({[path]: grant, [project]: {...fileMembers, studentIDs: []}});
    await assertFails(upload());
    await assertFails(deleteDoc(ref));
    await seed({[project]: {...fileMembers, status: 'completed'}});
    await assertSucceeds(getDoc(ref));
    await assertFails(upload());
    await assertFails(deleteDoc(ref));
  } finally {
    await seed({[path]: grant, [project]: fileMembers});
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

test('chat controls restrict direct and group access, edits, mentions and receipts', async () => {
  const room = (uid, id) => doc(db(uid), 'projects', ids.project, 'rooms', id);
  const members = [ids.peer, ids.student].sort();
  const direct = 'dm_' + members[0].length + '_' + members.join('');
  const data = { memberIDs: members, title: '', createdAt: serverTimestamp() };
  await assertSucceeds(setDoc(room(ids.student, direct), data));
  await assertFails(setDoc(room(ids.peer, direct), data));
  await assertFails(getDoc(room(ids.supervisor, direct)));
  const group = { ...data, adminID: ids.student, memberIDs: [...members, ids.partner], title: 'Design' };
  await assertFails(setDoc(room(ids.student, 'group_bad'), { ...group, memberIDs: [...members, ids.coordinator] }));
  await assertSucceeds(setDoc(room(ids.student, 'group_design'), group));
  await assertSucceeds(getDocs(query(collection(db(ids.peer), 'projects', ids.project, 'rooms'), where('memberIDs', 'array-contains', ids.peer))));
  const message = uid => doc(room(uid, direct), 'messages', 'hello');
  await assertFails(setDoc(message(ids.student), validMessage('hello', ids.student, { text: '@Other', mentionIDs: [ids.partner] })));
  await assertSucceeds(setDoc(message(ids.student), validMessage('hello', ids.student, { text: '@Peer hi', mentionIDs: [ids.peer] })));
  await assertFails(getDoc(message(ids.supervisor)));
  const change = { text: 'Updated', editedAt: serverTimestamp(), mentionIDs: deleteField() };
  await assertFails(updateDoc(message(ids.peer), change));
  await assertFails(updateDoc(message(ids.student), { ...change, senderID: ids.peer }));
  await assertSucceeds(updateDoc(message(ids.student), change));
  const marker = uid => doc(room(uid, direct), 'messageReadStates', ids.peer);
  const createdAt = (await getDoc(message(ids.peer))).data().createdAt;
  await assertSucceeds(setDoc(marker(ids.peer), { messageID: 'hello', createdAt }));
  await assertSucceeds(getDoc(marker(ids.student)));
  await assertFails(getDoc(marker(ids.supervisor)));
  await assertSucceeds(updateDoc(message(ids.student), { ...change, text: 'Message deleted', deletedAt: serverTimestamp() }));
  await assertFails(updateDoc(message(ids.student), change));
  await assertFails(deleteDoc(message(ids.student)));
});

test('direct cohort grant listeners signal revocation and fresh chat reads are denied', async () => {
  for (const [uid, collectionName, field] of [
    [ids.student, 'studentEnrollments', 'studentID'],
    [ids.supervisor, 'supervisorParticipations', 'supervisorID']
  ]) {
    const path = collectionName + '/' + uid + '_' + ids.cohort;
    const record = { [field]: uid, cohortID: ids.cohort, status: 'active' };
    const client = db(uid);
    const ref = doc(client, path);
    let ready, revoked;
    const initial = new Promise(resolve => { ready = resolve; });
    const inactive = new Promise(resolve => { revoked = resolve; });
    const cancel = onSnapshot(ref, { includeMetadataChanges: true }, snapshot => {
      if (snapshot.metadata.fromCache) return;
      if (snapshot.data()?.status === 'active') ready();
      if (snapshot.data()?.status === 'inactive') revoked();
    });
    try {
      await withTimeout(initial, 'Cohort grant did not load');
      await seed({ [path]: { ...record, status: 'inactive' } });
      await withTimeout(inactive, 'Grant revocation was not delivered');
      await assertFails(getDoc(doc(client, messagePath(ids.project, 'seeded'))));
    } finally {
      cancel();
      await seed({ [path]: record });
    }
  }
});

test('inbox preferences are personal and official conversations cannot be hidden', async () => {
  const preference = (uid, key) => doc(db(uid), 'users', ids.student, 'chatPreferences', key);
  await assertSucceeds(setDoc(preference(ids.student, 'project_one'), { archived: true }));
  await assertFails(getDoc(preference(ids.peer, 'project_one')));
  await assertFails(setDoc(preference(ids.peer, 'project_one'), { archived: false }));
  for (const key of ['project_one','blocker_one']) {
    await assertFails(setDoc(preference(ids.student, key), { archived: false, hiddenAt: serverTimestamp() }));
  }
  const room = preference(ids.student, 'room_one');
  await assertFails(setDoc(room, { archived: false, hiddenAt: Timestamp.fromMillis(1000) }));
  await assertSucceeds(setDoc(room, { archived: false, hiddenAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(room, { archived: true }));
  await assertSucceeds(updateDoc(room, { archived: false }));
  await assertSucceeds(getDocs(collection(db(ids.student), 'users', ids.student, 'chatPreferences')));
});

test('only self-removal from a legacy named chat is allowed and former members lose access', async () => {
  const path = 'projects/' + ids.project + '/rooms/';
  const members = [ids.student, ids.peer, ids.supervisor];
  const group = uid => doc(db(uid), path + 'group_leave');
  await seed({
    [path + 'group_leave']: { memberIDs: members, title: 'Test group', createdAt: Timestamp.now() },
    [path + 'dm_test']: { memberIDs: members.slice(0, 2), title: '', createdAt: Timestamp.now() }
  });
  await assertFails(updateDoc(doc(db(ids.student), path + 'dm_test'), { memberIDs: [ids.peer] }));
  await assertFails(updateDoc(group(ids.student), { memberIDs: [ids.student, ids.supervisor] }));
  await assertFails(updateDoc(group(ids.student), { memberIDs: members.slice(1), title: 'Changed' }));
  await assertFails(updateDoc(group(ids.student), { memberIDs: [...members, ids.partner] }));
  await assertSucceeds(updateDoc(group(ids.student), { memberIDs: members.slice(1) }));
  await assertFails(getDoc(group(ids.student)));
  await assertFails(getDocs(collection(group(ids.student), 'messages')));
  await assertFails(setDoc(doc(group(ids.student), 'messages', 'left'), validMessage('left', ids.student)));
  await assertFails(updateDoc(group(ids.student), { memberIDs: members }));
  await assertSucceeds(getDoc(group(ids.peer)));
  await assertSucceeds(updateDoc(group(ids.peer), { memberIDs: [ids.supervisor] }));
  await assertFails(deleteDoc(group(ids.supervisor)));
});

test('coordinator chat requires cohort scope and explicit room membership without blocker access', async () => {
  await seed({['users/' + ids.coordinator]: {id:ids.coordinator, roles:['coordinator'], status:'active', displayName:'Coordinator'}});
  const path = 'projects/' + ids.project + '/rooms/';
  const members = [ids.coordinator, ids.student].sort();
  const key = 'dm_' + members[0].length + '_' + members.join('');
  const direct = {memberIDs:members, title:'', coordinatorID:ids.coordinator,
    coordinatorName:'Coordinator', createdAt:serverTimestamp()};
  const coord = db(ids.coordinator);
  await assertFails(setDoc(doc(coord, path + key), {...direct, coordinatorName:'Someone else'}));
  await assertFails(setDoc(doc(db(ids.student), path + key), direct));
  await assertSucceeds(setDoc(doc(coord, path + key), direct));
  await assertSucceeds(getDocs(query(collection(coord, 'projects', ids.project, 'rooms'), where('memberIDs','array-contains',ids.coordinator))));
  await assertFails(setDoc(doc(coord,path+'group_outside'), {...direct,adminID:ids.coordinator,title:'Team',memberIDs:[...members,ids.unassignedSupervisor]}));
  await assertSucceeds(setDoc(doc(coord,path+'group_support'), {...direct,adminID:ids.coordinator,title:'Team',memberIDs:[...members,ids.supervisor]}));
  const message = path + key + '/messages/first';
  await assertSucceeds(setDoc(doc(coord, message), validMessage('first',ids.coordinator)));
  await assertSucceeds(getDoc(doc(db(ids.student), message)));
  await assertFails(getDoc(doc(db(ids.supervisor), message)));
  await assertFails(getDocs(collection(coord, 'projects',ids.project,'messages')));
  await assertSucceeds(setDoc(doc(db(ids.student), path+key+'/messages/reply'),
    validMessage('reply',ids.student,{text:'@Coordinator Thanks',mentionIDs:[ids.coordinator]})));
  await seed({['coordinatorAccess/' + ids.coordinator]:{cohortIDs:[]}});
  try { await assertFails(getDoc(doc(coord, message))); }
  finally { await seed({['coordinatorAccess/' + ids.coordinator]:{cohortIDs:[ids.cohort]}}); }
});

test('blocker evidence stays private and only the student can append on escalation', async () => {
  const file = id => ({id, name: 'Screenshot.pdf', byteCount: 1234,
    encryptedURL: 'https://res.cloudinary.com/test/raw/upload/v1/blocker-evidence/' + id + '.json',
    key: Bytes.fromUint8Array(new Uint8Array(32))});
  const first = file('first'), second = file('second');
  const escalate = uid => ({escalated: true, escalatedAt: serverTimestamp(), escalatedBy: uid});
  const id = 'with-evidence', student = blocker(ids.student, id), supervisor = blocker(ids.supervisor, id);
  for (const evidence of [[], [first,second,first,second], [{...first, byteCount:7340033}],
    [{...first, encryptedURL:'https://example.com/file.pdf'}], [{...first,key:'secret'}]]) {
    await assertFails(setDoc(student, {...report(id), evidence}));
  }
  await assertSucceeds(setDoc(student, {...report(id), evidence:[first]}));
  await assertSucceeds(getDoc(supervisor));
  await assertFails(getDoc(blocker(ids.coordinator, id)));
  await assertFails(updateDoc(student,{evidence:[first,second]}));
  await assertFails(updateDoc(supervisor,{...escalate(ids.supervisor),evidence:[first,second]}));
  await assertFails(updateDoc(student,{...escalate(ids.student),evidence:[second,first]}));
  await assertSucceeds(updateDoc(student,{...escalate(ids.student),evidence:arrayUnion(second, file("third"))}));
  assert.equal((await assertSucceeds(getDoc(blocker(ids.coordinator,id)))).data().evidence.length, 3);
  for (const uid of [ids.peer, ids.partner, ids.unassignedCoordinator]) await assertFails(getDoc(blocker(uid,id)));
  await assertFails(updateDoc(supervisor,{...resolution(),evidence:[second]}));
  await assertSucceeds(updateDoc(supervisor,resolution()));
  const legacy = blocker(ids.student,'append-evidence');
  await assertSucceeds(setDoc(legacy,report('append-evidence')));
  await assertSucceeds(updateDoc(legacy,{...escalate(ids.student),evidence:arrayUnion(first)}));
});

test('named groups restrict membership, renaming and transfer to the current admin', async () => {
  const ref = uid => doc(db(uid), 'projects', ids.project, 'rooms', 'group_admin');
  const members = [ids.student, ids.peer, ids.supervisor];
  const admin = ref(ids.student), peer = ref(ids.peer);
  const initial = {memberIDs: members, title: 'Team', createdAt: serverTimestamp()};
  await assertFails(setDoc(admin, initial));
  await assertFails(setDoc(admin, {...initial, adminID: ids.peer}));
  await assertSucceeds(setDoc(admin, {...initial, adminID: ids.student}));
  for (const patch of [{title:'Renamed'}, {adminID:ids.peer}, {memberIDs:arrayUnion(ids.partner)},
                       {memberIDs:members.slice(0,2)}]) await assertFails(updateDoc(peer, patch));
  for (const patch of [{title:' '}, {title:'x'.repeat(61)}, {title:'Untrimmed '}, {adminID:ids.partner},
      {memberIDs:members.slice(1)}, {memberIDs:arrayUnion(ids.suspendedPartner)},
      {memberIDs:arrayUnion(ids.unassignedSupervisor)}, {memberIDs:arrayUnion(ids.partner, ids.unassignedPartner)},
      {memberIDs:[ids.student,ids.peer,ids.partner]}, {title:'Team 2',adminID:ids.peer},
      {createdAt:serverTimestamp()}, {adminID:deleteField()}]) await assertFails(updateDoc(admin,patch));
  await assertSucceeds(updateDoc(admin,{title:'Renamed'}));
  const msg = uid => doc(ref(uid),'messages','history');
  await assertSucceeds(setDoc(msg(ids.student),validMessage('history',ids.student)));
  await assertFails(getDoc(msg(ids.partner)));
  await assertSucceeds(updateDoc(admin,{memberIDs:arrayUnion(ids.partner)}));
  await assertSucceeds(getDoc(msg(ids.partner)));
  await assertSucceeds(updateDoc(admin,{memberIDs:members}));
  await assertFails(getDoc(msg(ids.partner)));
  await assertFails(setDoc(doc(ref(ids.partner),'messages','new'),validMessage('new',ids.partner)));
  await assertSucceeds(updateDoc(admin,{adminID:ids.peer}));
  await assertFails(updateDoc(admin,{title:'Old admin'}));
  await assertSucceeds(updateDoc(peer,{title:'New admin'}));
  await assertSucceeds(updateDoc(admin,{memberIDs:members.slice(1)}));
  await assertFails(getDoc(admin));
});

test('no admin claims on legacy groups or DMs, no group growth past 20', async () => {
  const path = 'projects/' + ids.project + '/rooms/';
  const legacy = {memberIDs:[ids.student,ids.peer,ids.supervisor],title:'Legacy',createdAt:Timestamp.now()};
  await seed({
    [path+'group_old']:legacy,
    [path+'group_full']:{...legacy,adminID:ids.student,memberIDs:[...legacy.memberIDs,...Array.from({length:17},(_,i)=>'former'+i)]}
  });
  const client = db(ids.student);
  await assertFails(updateDoc(doc(client,path+'group_old'),{adminID:ids.student}));
  await assertFails(updateDoc(doc(client,path+'group_full'),{memberIDs:arrayUnion(ids.partner)}));
  const pair = [ids.student,ids.supervisor].sort();
  const dm = doc(client,path+'dm_'+pair[0].length+'_'+pair.join(''));
  await assertFails(setDoc(dm,{memberIDs:pair,title:'',adminID:ids.student,createdAt:serverTimestamp()}));
});

test('admin transfer respects current eligibility and active project scope', async () => {
  const project = 'admin-eligibility';
  const path = 'projects/' + project;
  const group = path + '/rooms/group_scope';
  const listing = {id:project, status:'active', cohortID:ids.cohort, studentIDs:[ids.student,ids.revokedStudent],
    supervisorIDs:[ids.supervisor], industryPartnerIDs:[ids.partner]};
  const memberIDs = [ids.student, ids.supervisor, ids.partner, ids.revokedStudent];
  await seed({[path]:listing, [group]:{adminID:ids.student,memberIDs,title:'Scope',createdAt:Timestamp.now()}});
  const admin = doc(db(ids.student),group);
  await assertFails(updateDoc(admin,{adminID:ids.revokedStudent}));
  await assertSucceeds(updateDoc(admin,{memberIDs:memberIDs.slice(0,3)}));
  await assertFails(updateDoc(admin,{memberIDs:arrayUnion(ids.revokedStudent)}));
  await assertSucceeds(updateDoc(admin,{adminID:ids.supervisor}));
  const supervisor = doc(db(ids.supervisor),group);
  await seed({[path]:{...listing,status:'completed'}});
  await assertFails(updateDoc(supervisor,{title:'Inactive'}));
  await assertFails(updateDoc(supervisor,{adminID:ids.partner}));
  await assertFails(updateDoc(supervisor,{memberIDs:[ids.student,ids.supervisor]}));
});

test('coordinator-created groups can hand off to project roles and restore eligible members', async () => {
  const ref = uid => doc(db(uid), 'projects', ids.project, 'rooms', 'group_handoff');
  const coordinator = ref(ids.coordinator);
  await seed({['users/' + ids.coordinator]: {id:ids.coordinator, roles:['coordinator'], status:'active', displayName:'Coordinator'}});
  await assertSucceeds(setDoc(coordinator, {
    title:'Handoff', createdAt:serverTimestamp(), memberIDs:[ids.coordinator,ids.student,ids.partner],
    coordinatorID:ids.coordinator, coordinatorName:'Coordinator', adminID:ids.coordinator
  }));
  await assertSucceeds(updateDoc(coordinator,{memberIDs:arrayUnion(ids.supervisor)}));
  await assertSucceeds(updateDoc(coordinator,{adminID:ids.partner}));
  await assertFails(updateDoc(coordinator,{title:'Former admin'}));
  await assertSucceeds(updateDoc(ref(ids.partner),{memberIDs:arrayUnion(ids.peer)}));
  await assertSucceeds(updateDoc(ref(ids.partner),{adminID:ids.peer}));
  await assertSucceeds(updateDoc(ref(ids.peer),{adminID:ids.coordinator}));
  await assertSucceeds(updateDoc(coordinator,{title:'Handed back'}));
});

test('group invitations stay on one project and academic groups require the assigned pair and coordinator', async () => {
  const student = 'preplacement';
  const coordinator = ids.coordinator, supervisor = ids.supervisor;
  const enrollment = 'studentEnrollments/' + student + '_' + ids.cohort;
  await seed({
    ['users/' + student]: {status:'active',roles:['student']},
    [enrollment]: {studentID:student,cohortID:ids.cohort,status:'active',academicSupervisorID:supervisor},
    ['cohorts/' + ids.cohort]: {createdBy:coordinator}
  });
  const group = {title:'Support',studentID:student,cohortID:ids.cohort,supervisorID:supervisor,
    coordinatorID:coordinator,memberIDs:[student,supervisor,coordinator],createdAt:serverTimestamp()};
  const create = (id,fields) => setDoc(doc(db(student),'academicGroups',id),{...group,...fields});
  await assertFails(create('extra',{memberIDs:[...group.memberIDs,ids.partner]}));
  await assertFails(create('wrong',{supervisorID:ids.unassignedSupervisor,memberIDs:[student,ids.unassignedSupervisor,coordinator]}));
  await assertFails(create('wrongcoord',{coordinatorID:ids.unassignedCoordinator,memberIDs:[student,supervisor,ids.unassignedCoordinator]}));
  await assertSucceeds(create('support',{}));
  const path = 'academicGroups/support';
  const message = path+'/messages/hello';
  await assertSucceeds(getDocs(query(collection(db(coordinator),'academicGroups'),where('memberIDs','array-contains',coordinator))));
  await assertSucceeds(setDoc(doc(db(supervisor),message),{id:'hello',senderID:supervisor,text:'Hello',createdAt:serverTimestamp()}));
  await assertSucceeds(getDoc(doc(db(coordinator),message)));
  await assertFails(getDoc(doc(db(ids.partner),message)));
  await assertFails(updateDoc(doc(db(supervisor),path),{title:'Other'}));
  await assertSucceeds(updateDoc(doc(db(student),path),{title:'Updates'}));
  const placed = 'placed';
  await seed({['users/'+placed]: {status:'active',roles:['student']},
    ['studentEnrollments/'+placed+'_'+ids.cohort]: {studentID:placed,cohortID:ids.cohort,status:'active',academicSupervisorID:supervisor},
    ['projects/placedTeam']:{studentIDs:[placed],status:'active'},
    ['activePlacements/'+placed]:{projectID:'placedTeam'}});
  await assertFails(setDoc(doc(db(placed),'academicGroups/alreadyplaced'),
    {...group,studentID:placed,memberIDs:[placed,supervisor,coordinator]}));
  await seed({[enrollment]:{studentID:student,cohortID:ids.cohort,status:'inactive',academicSupervisorID:supervisor}});
  await assertFails(getDoc(doc(db(supervisor),message)));
  const projectGroup = {title:'Team',adminID:ids.student,memberIDs:[ids.student,supervisor,coordinator],
    coordinatorID:coordinator,coordinatorName:'Cohort coordinator',createdAt:serverTimestamp()};
  const room = id => doc(db(ids.student),'projects',ids.project,'rooms','group_'+id);
  await assertSucceeds(setDoc(room('teamcoord'),projectGroup));
  await assertSucceeds(getDoc(doc(db(coordinator),'projects',ids.project,'rooms','group_teamcoord')));
  await assertFails(setDoc(room('nofield'),{...projectGroup,memberIDs:[ids.student,ids.peer,supervisor]}));
  await assertFails(setDoc(room('fakeName'),{...projectGroup,coordinatorName:'Other'}));
  await assertFails(setDoc(room('outsider'),{...projectGroup,memberIDs:[ids.student,ids.unassignedPartner,coordinator]}));
  await assertFails(setDoc(room('fakecoord'),{...projectGroup,coordinatorID:ids.unassignedCoordinator,
    memberIDs:[ids.student,supervisor,ids.unassignedCoordinator]}));
});

test('student group admins must record coordinator invitations atomically and respect cohort access', async () => {
  const {student,peer,supervisor,coordinator,cohort} = ids;
  const other = 'other-active-coordinator';
  const project = 'coord-invite';
  const path = 'projects/'+project+'/rooms/group_invite';
  const room = uid => doc(db(uid),path);
  const invite = uid => ({memberIDs:arrayUnion(uid),coordinatorID:uid,coordinatorName:'Cohort coordinator'});
  const data = {status:'active',studentIDs:[student,peer],supervisorIDs:[supervisor],
    industryPartnerIDs:[],coordinatorIDs:[coordinator],cohortID:cohort};
  await seed({
    ['projects/'+project]:data,
    ['users/'+other]:{status:'active',roles:['coordinator']},
    ['coordinatorAccess/'+other]:{programmeID:'invitation-programme',cohortIDs:[cohort]},
    ['coordinatorAccess/'+coordinator]:{programmeID:'invitation-programme',cohortIDs:[cohort]},
    ['cohorts/'+cohort]:{programmeID:'invitation-programme',createdBy:other}
  });
  await assertSucceeds(setDoc(room(student),{memberIDs:[student,peer,supervisor],adminID:student,
    title:'Weekly update',createdAt:serverTimestamp()}));
  const change = (uid, revision, {actor=student, subject=uid, remove=false, extra={}}={}) => {
    const client = db(actor);
    const ref = doc(client,path);
    const batch = writeBatch(client);
    const id = 'membership_'+revision;
    const fields = remove ? {memberIDs:[student,peer,supervisor]} : invite(uid);
    batch.update(ref,{...fields,membershipRevision:revision,...extra});
    batch.set(doc(ref,'messages',id),{id,senderID:actor,createdAt:serverTimestamp(),
      text:remove?'Member removed':'Member added',membershipEvent:{kind:remove?'removed':'added',subjectID:subject}});
    return batch.commit();
  };
  await assertFails(updateDoc(room(student),invite(coordinator)));
  await assertFails(updateDoc(room(student),{...invite(coordinator),membershipRevision:1}));
  await assertFails(change(coordinator,1,{actor:peer}));
  await assertFails(change(other,1));
  await assertFails(change(coordinator,1,{subject:other}));
  await assertFails(change(coordinator,1,{extra:{memberIDs:arrayUnion(coordinator,other)}}));
  await assertFails(change(coordinator,1,{extra:{title:'Also rename'}}));
  await assertSucceeds(change(coordinator,1));
  await assertSucceeds(getDoc(room(coordinator)));
  const event = doc(db(coordinator),path+'/messages/membership_1');
  assert.equal((await assertSucceeds(getDoc(event))).get('membershipEvent.subjectID'),coordinator);
  await assertFails(getDoc(room(other)));
  await assertFails(change(other,2));
  await assertSucceeds(change(coordinator,2,{remove:true}));
  await assertFails(getDoc(room(coordinator)));
  await assertFails(getDoc(event));
  await assertSucceeds(change(coordinator,3));
  await assertSucceeds(change(coordinator,4,{remove:true}));
  await seed({['projects/'+project]:{...data,coordinatorIDs:[ids.unassignedCoordinator]}});
  await assertFails(change(ids.unassignedCoordinator,5));
  await seed({['projects/'+project]:{...data,coordinatorIDs:[]}});
  await assertFails(change(coordinator,5));
  await seed({['users/'+other]:{status:'suspended',roles:['coordinator']}});
  await assertFails(change(other,5));
  await seed({['users/'+other]:{status:'active',roles:['coordinator']}});
  await assertSucceeds(change(other,5));
});
