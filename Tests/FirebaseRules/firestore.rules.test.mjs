import { readFile } from 'node:fs/promises';
import { before, after, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc, serverTimestamp, Timestamp, query, where } from 'firebase/firestore';

let environment;
before(async () => {
  // Never use the real cloud project. Refuse to run unless the CLI started a local emulator.
  const endpoint = process.env.FIRESTORE_EMULATOR_HOST;
  assert.ok(endpoint, 'Start through npm test to use the local emulator');
  const [host, port] = endpoint.split(':');
  assert.ok(['127.0.0.1', 'localhost'].includes(host));
  environment = await initializeTestEnvironment({
    projectId: 'demo-ufuq',
    firestore: {
      host, port: Number(port),
      rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8')
    }
  });
  await environment.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    await setDoc(doc(db, 'users/alice'), { id: 'alice', displayName: 'Alice', roles: ['student'], status: 'active' });
    await setDoc(doc(db, 'users/bob'), { id: 'bob', roles: ['coordinator'], status: 'active' });
    await setDoc(doc(db, 'opportunities/example'), { title: 'Local test only', status: 'published', cvRequired: true });
    await setDoc(doc(db, 'opportunities/draft'), { status: 'draft', cvRequired: false });
    await setDoc(doc(db, 'opportunities/closed'), { status: 'closed', cvRequired: false });
    await setDoc(doc(db, 'opportunities/expired'), {
      status: 'published', cvRequired: false, applicationDeadline: Timestamp.fromMillis(1)
    });
    await setDoc(doc(db, 'users/eve'), { displayName: 'Eve', roles: ['student'], status: 'active' });
    await setDoc(doc(db, 'users/suspended'), { roles: ['student'], status: 'suspended' });
    await setDoc(doc(db, 'studentProfiles/alice'), {
      id: 'alice', programme: 'ICT', skills: ['technology'], cv: { id: 'cv-v1', storagePath: 'private/alice/cv-v1' }
    });
  });
});
after(async () => { if (environment) await environment.cleanup(); });
const alice = () => environment.authenticatedContext('alice').firestore();

test('authenticated user can get their own account', async () => {
  const snapshot = await assertSucceeds(getDoc(doc(alice(), 'users/alice')));
  assert.equal(snapshot.data().id, 'alice');
});
test('unauthenticated user cannot get an account', async () => {
  await assertFails(getDoc(doc(environment.unauthenticatedContext().firestore(), 'users/alice')));
});
test('authenticated user cannot get another account', async () => {
  await assertFails(getDoc(doc(alice(), 'users/bob')));
});
test('client cannot list accounts', async () => {
  await assertFails(getDocs(collection(alice(), 'users')));
});
test('new client cannot create their own account or grant a role', async () => {
  const db = environment.authenticatedContext('charlie').firestore();
  await assertFails(setDoc(doc(db, 'users/charlie'), { id: 'charlie', roles: ['coordinator'] }));
});
test('client cannot elevate their own role', async () => {
  await assertFails(updateDoc(doc(alice(), 'users/alice'), { roles: ['coordinator'] }));
});
test('client cannot overwrite their own account', async () => {
  await assertFails(setDoc(doc(alice(), 'users/alice'), { id: 'alice', status: 'active' }));
});
test('client cannot delete their own account', async () => {
  await assertFails(deleteDoc(doc(alice(), 'users/alice')));
});
test('own-user subcollections are not implicitly readable or writable', async () => {
  await assertFails(getDoc(doc(alice(), 'users/alice/notifications/example')));
  await assertFails(setDoc(doc(alice(), 'users/alice/notifications/example'), { title: 'Injected' }));
});
test('other collections remain inaccessible, even with a claimed staff role', async () => {
  const db = environment.authenticatedContext('bob', { role: 'coordinator' }).firestore();
  await assertFails(getDoc(doc(db, 'opportunities/example')));
  await assertFails(setDoc(doc(db, 'projects/example'), { studentIDs: ['alice'] }));
});

const snapshot = { displayName: 'Alice', programme: 'ICT', skills: ['technology'],
  cv: { id: 'cv-v1', storagePath: 'private/alice/cv-v1' } };
function draft(opportunityID = 'example') {
  return { id: 'alice__' + opportunityID, studentID: 'alice', opportunityID, snapshot,
    motivation: 'Build useful software', relevantExperience: '', status: 'draft',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp() };
}
const submission = () => ({ status: 'submitted', updatedAt: serverTimestamp(),
  submittedAt: serverTimestamp(), consentedAt: serverTimestamp() });

test('students can read published listings and their own profile', async () => {
  await assertSucceeds(getDocs(query(collection(alice(), 'opportunities'), where('status', '==', 'published'))));
  await assertSucceeds(getDoc(doc(alice(), 'studentProfiles/alice')));
  await assertFails(getDoc(doc(alice(), 'opportunities/draft')));
  await assertFails(getDoc(doc(environment.authenticatedContext('eve').firestore(), 'studentProfiles/alice')));
});
test('missing application can be read before transactional creation', async () => {
  await assertSucceeds(getDoc(doc(alice(), 'applications/alice__missing')));
});
test('draft saves and submitted snapshots are protected', async () => {
  const ref = doc(alice(), 'applications/alice__example');
  await assertSucceeds(setDoc(ref, draft()));
  await assertSucceeds(updateDoc(ref, { motivation: 'Updated motivation', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { status: 'accepted', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { snapshot: { ...snapshot, displayName: 'Forged' }, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { ...submission(), consentedAt: null }));
  await assertFails(updateDoc(ref, { ...submission(), motivation: '   ' }));
  await assertFails(updateDoc(ref, { ...submission(), snapshot: { ...snapshot, cv: null } }));
  await assertFails(updateDoc(ref, { ...submission(), motivation: ' \n\t ' }));
  await assertFails(updateDoc(ref, { ...submission(), motivation: 'x'.repeat(10001) }));
  await assertSucceeds(updateDoc(ref, { ...submission(), motivation: 'Why I apply\nRelevant experience' }));
  await assertFails(updateDoc(ref, { motivation: 'Edit submitted', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(ref, draft()));
  await assertFails(deleteDoc(ref));
});
test('other students and suspended accounts cannot access applications', async () => {
  const eve = environment.authenticatedContext('eve').firestore();
  await assertFails(getDoc(doc(eve, 'applications/alice__example')));
  await assertFails(getDocs(collection(alice(), 'applications')));
  await assertSucceeds(getDocs(query(collection(alice(), 'applications'), where('studentID', '==', 'alice'))));
  await assertFails(setDoc(doc(eve, 'applications/alice__example'), draft()));
  await assertFails(getDoc(doc(environment.authenticatedContext('suspended').firestore(), 'opportunities/example')));
});
test('alternate IDs, forged CVs, and untrusted audit timestamps are rejected', async () => {
  await assertFails(setDoc(doc(alice(), 'applications/random'), { ...draft(), id: 'random' }));
  await assertFails(setDoc(doc(alice(), 'applications/alice__closed'), {
    ...draft('closed'), snapshot: { ...snapshot, cv: { id: 'forged' } }
  }));
  await assertFails(setDoc(doc(alice(), 'applications/alice__closed'), {
    ...draft('closed'), createdAt: Timestamp.fromMillis(1)
  }));
});
test('closed and expired opportunities cannot receive submissions', async () => {
  for (const opportunityID of ['closed', 'expired']) {
    const ref = doc(alice(), 'applications/alice__' + opportunityID);
    await assertSucceeds(setDoc(ref, draft(opportunityID)));
    await assertFails(updateDoc(ref, submission()));
  }
});
test('private reviewer data and profile writes remain denied', async () => {
  await assertFails(getDoc(doc(alice(), 'applicationReviews/example')));
  await assertFails(updateDoc(doc(alice(), 'studentProfiles/alice'), { programme: 'Forged' }));
});
