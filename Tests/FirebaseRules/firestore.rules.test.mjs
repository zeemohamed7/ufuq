import { readFile } from 'node:fs/promises';
import { before, after, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc } from 'firebase/firestore';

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
    await setDoc(doc(db, 'users/alice'), { id: 'alice', roles: ['student'], status: 'active' });
    await setDoc(doc(db, 'users/bob'), { id: 'bob', roles: ['coordinator'], status: 'active' });
    await setDoc(doc(db, 'opportunities/example'), { title: 'Local test only' });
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
