import test from 'node:test';
import assert from 'node:assert/strict';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getFirestore, FieldValue} from 'firebase-admin/firestore';
import {processPartnerRequest} from './partner-contacts.js';

test('scoped partner access, revocation and atomic transfer', {
  skip: !/^127[.]0[.]0[.]1:\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST ?? '')
}, async () => {
  const app = initializeApp({projectId:'demo-ufuq-contacts'}, 'contacts');
  try {
    const db = getFirestore(app);
    const read = async path => (await db.doc(path).get()).data();
    const run = async (action,extra={}) => {
      const ref = await db.collection('partnerContactRequests').add({
        action, actorID:'c',sourceID:'old',targetID:'next',postingIDs:[],projectIDs:[],status:'pending',...extra
      });
      await processPartnerRequest(db,ref,()=>FieldValue.serverTimestamp());
      await processPartnerRequest(db,ref,()=>FieldValue.serverTimestamp());
      return (await ref.get()).data();
    };
    await db.doc('users/c').set({roles:['coordinator'],status:'active'});
    for(const id of ['old','next','other','off']) {
      await db.doc('users/'+id).set({displayName:id,email:id+'@example.org',roles:['industryPartner'],status:id==='off'?'suspended':'active'});
      await db.doc('industryPartnerRegistrations/'+id).set({status:'approved',organizationName:id==='other'?'B':'A'});
    }
    await db.doc('opportunities/a').set({title:'A',publisherID:'old'});
    await db.doc('opportunities/b').set({title:'B',publisherID:'other'});
    await db.doc('projects/p').set({title:'P',opportunityID:'a',industryPartnerIDs:['old']});
    await db.doc('partnerProjectDecisions/d').set({partnerID:'old'});
    assert.deepEqual((await run('inventory')).contacts.map(c=>c.id),['next']);
    for (const extra of [{actorID:'old'},{targetID:'other'},{targetID:'off'},{targetID:'old'}])
      assert.equal((await run('transfer',extra)).status,'failed');
    assert.equal((await run('add',{postingIDs:['a','b']})).status,'failed');
    assert.equal((await read('opportunities/a')).contactIDs,undefined);
    assert.equal((await run('add',{projectIDs:['p']})).status,'done');
    assert.deepEqual((await read('projects/p')).industryPartnerIDs,['old','next']);
    assert.equal((await read('opportunities/a')).contactIDs,undefined);
    await run('remove',{projectIDs:['p']});
    await run('add',{postingIDs:['a']});
    assert.deepEqual((await read('projects/p')).industryPartnerIDs,['old']);
    assert.deepEqual((await read('opportunities/a')).contactIDs,['next']);
    assert.equal((await run('transfer')).status,'done');
    assert.equal((await read('users/old')).status,'suspended');
    assert.equal((await read('opportunities/a')).publisherID,'next');
    assert.deepEqual((await read('opportunities/a')).contactIDs,[]);
    assert.deepEqual((await read('projects/p')).industryPartnerIDs,['next']);
    assert.equal((await read('partnerProjectDecisions/d')).partnerID,'old');
  } finally { await deleteApp(app); }
});
