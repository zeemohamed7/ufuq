import test from 'node:test';
import assert from 'node:assert/strict';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getFirestore, FieldValue} from 'firebase-admin/firestore';
import {processPartnerRequest} from './partner-contacts.js';

test('organisation-wide partner access, revocation and atomic transfer', {
  skip: !/^127[.]0[.]0[.]1:\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST ?? '')
}, async () => {
  const app = initializeApp({projectId:'demo-ufuq-contacts'}, 'contacts');
  try {
    const db = getFirestore(app);
    const read = async path => (await db.doc(path).get()).data();
    const run = async (action,extra={}) => {
      const ref = await db.collection('partnerOrganisationRequests').add({
        action, actorID:'c',sourceID:'old',targetID:'next',status:'pending',...extra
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
    await db.doc('opportunities/second').set({title:'Second',publisherID:'old'});
    await db.doc('opportunities/personal').set({title:'Existing',publisherID:'next'});
    await db.doc('projects/elsewhere').set({opportunityID:'b',industryPartnerIDs:['other']});
    assert.equal((await run('add')).status,'done');
    assert.deepEqual((await read('projects/p')).industryPartnerIDs,['old','next']);
    assert.deepEqual((await read('projects/elsewhere')).industryPartnerIDs,['other']);
    assert.equal((await read('opportunities/b')).contactIDs,undefined);
    assert.equal((await read('opportunities/personal')).publisherID,'old');
    assert.deepEqual((await read('opportunities/second')).contactIDs,['next']);
    assert.equal((await run('inventory')).contacts[0].member,true);
    assert.deepEqual(await read('partnerMemberships/next'),{ownerID:'old',contactIDs:['next']});
    assert.equal((await run('add',{sourceID:'next',targetID:'old'})).status,'failed');
    assert.equal((await run('remove')).status,'done');
    assert.equal(await read('partnerMemberships/next'),undefined);
    assert.deepEqual((await read('projects/p')).industryPartnerIDs,['old']);
    assert.deepEqual((await read('opportunities/a')).contactIDs,[]);
    await run('add');
    await db.doc('users/third').set({displayName:'Third',email:'third@example.org',roles:['industryPartner'],status:'active'});
    await db.doc('industryPartnerRegistrations/third').set({status:'approved',organizationName:'A'});
    await run('add',{targetID:'third'});
    assert.equal((await run('transfer')).status,'done');
    assert.equal((await read('users/old')).status,'suspended');
    assert.equal((await read('opportunities/a')).publisherID,'next');
    assert.deepEqual((await read('opportunities/a')).contactIDs,['third']);
    assert.deepEqual((await read('projects/p')).industryPartnerIDs,['next','third']);
    assert.deepEqual(await read('partnerMemberships/third'),{ownerID:'next',contactIDs:['third']});
    assert.equal(await read('partnerMemberships/old'),undefined);
    assert.equal((await read('partnerProjectDecisions/d')).partnerID,'old');
  } finally { await deleteApp(app); }
});
