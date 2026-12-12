import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,query,where,serverTimestamp,Timestamp} from 'firebase/firestore';
let env;
const stamp=Timestamp.fromMillis(1700000000000);
const db=uid=>env.authenticatedContext(uid).firestore();
const read=(uid,id)=>getDoc(doc(db(uid),'applicationReviews/'+id));
const queryNote=(uid,applicationID,reviewerID=uid)=>getDocs(query(collection(db(uid),'applicationReviews'),
 where('applicationID','==',applicationID),where('reviewerID','==',reviewerID)));
const seed=values=>env.withSecurityRulesDisabled(async ctx=>{for(const [path,value] of Object.entries(values))await setDoc(doc(ctx.firestore(),path),value)});
async function fixture(applicationID='application',status='submitted') {
 await seed({['applications/'+applicationID]:{id:applicationID,studentID:'student',opportunityID:'listing',status},
  'opportunities/listing':{id:'listing',publisherID:'partner',status:'published'}});
}
const fields=(applicationID,reviewerID='partner',patch={})=>({id:applicationID+'_'+reviewerID,applicationID,reviewerID,
 internalNote:'Private assessment',createdAt:serverTimestamp(),updatedAt:serverTimestamp(),...patch});
const create=(applicationID,{uid='partner',patch={},id=applicationID+'_'+uid}={})=>
 setDoc(doc(db(uid),'applicationReviews/'+id),fields(applicationID,uid,patch));
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');assert.ok(['127.0.0.1','localhost'].includes(host));
 env=await initializeTestEnvironment({projectId:'demo-ufuq-private-notes',firestore:{host,port:Number(port),
  rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await seed({'users/partner':{status:'active',roles:['industryPartner']},
  'users/otherPartner':{status:'active',roles:['industryPartner']},'users/student':{status:'active',roles:['student']},
  'users/supervisor':{status:'active',roles:['supervisor']},'users/coordinator':{status:'active',roles:['coordinator']},
  'users/suspended':{status:'suspended',roles:['industryPartner']},
  'users/self':{status:'active',roles:['student','industryPartner']}});
});
after(async()=>env?.cleanup());
test('author can query an absent note then create, read, edit and clear it without changing the application',async()=>{
 await fixture();assert.equal((await ok(queryNote('partner','application'))).size,0);
 await ok(create('application'));
 const before=(await ok(read('partner','application_partner'))).data();
 await ok(updateDoc(doc(db('partner'),'applicationReviews/application_partner'),{internalNote:'Updated private note',updatedAt:serverTimestamp()}));
 const saved=(await read('partner','application_partner')).data();
 assert.ok(saved.createdAt.isEqual(before.createdAt));assert.equal(saved.internalNote,'Updated private note');
 await ok(updateDoc(doc(db('partner'),'applicationReviews/application_partner'),{internalNote:'',updatedAt:serverTimestamp()}));
 assert.equal((await getDoc(doc(db('student'),'applications/application'))).data().status,'submitted');
 await no(deleteDoc(doc(db('partner'),'applicationReviews/application_partner')));
});
test('students other partners supervisors coordinators suspended and anonymous users cannot read or query the private note',async()=>{
 await fixture('privacy');await ok(create('privacy'));
 for(const uid of ['student','otherPartner','supervisor','coordinator','suspended']) {
  await no(read(uid,'privacy_partner'));await no(queryNote(uid,'privacy','partner'));
 }
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'applicationReviews/privacy_partner')));
 await no(getDocs(collection(db('partner'),'applicationReviews')));
 await no(queryNote('otherPartner','privacy'));
});
test('only a current owning IP can write their own note for a real non-draft application',async()=>{
 await fixture('actors');
 for(const uid of ['student','otherPartner','supervisor','coordinator','suspended'])await no(create('actors',{uid}));
 await no(create('missing'));
 await fixture('draft','draft');await no(create('draft'));
 await seed({'opportunities/self-listing':{publisherID:'self',status:'published'},
  'applications/self':{studentID:'self',opportunityID:'self-listing',status:'submitted'}});
 await no(create('self',{uid:'self'}));
});
test('note identity size timestamps and allowed fields are enforced; existing metadata is immutable',async()=>{
 await fixture('validation');
 for(const patch of [{id:'wrong'},{applicationID:'missing'},{reviewerID:'otherPartner'},
  {internalNote:7},{internalNote:'x'.repeat(5001)},{createdAt:stamp},{updatedAt:stamp},{studentVisibleMessage:'leak'}])
  await no(create('validation',{patch}));
 await no(create('validation',{id:'random'}));
 await ok(create('validation',{patch:{internalNote:'x'.repeat(5000)}}));
 for(const patch of [{id:'other'},{applicationID:'application'},{reviewerID:'otherPartner'},
  {createdAt:serverTimestamp()},{internalNote:'x'.repeat(5001)},{internalNote:null},{updatedAt:stamp},{roles:['coordinator']}])
  await no(updateDoc(doc(db('partner'),'applicationReviews/validation_partner'),{...patch,updatedAt:patch.updatedAt??serverTimestamp()}));
 // Two devices that both loaded an absent note cannot replace createdAt on the second first-save.
 await no(create('validation'));
});
test('ownership and role revocation immediately prevent access to an already saved note',async()=>{
 await fixture('revoked');await ok(create('revoked'));
 await seed({'opportunities/listing':{publisherID:'otherPartner',status:'published'}});
 await no(read('partner','revoked_partner'));await no(read('otherPartner','revoked_partner'));
 await no(updateDoc(doc(db('partner'),'applicationReviews/revoked_partner'),{internalNote:'Changed',updatedAt:serverTimestamp()}));
 await fixture('revoked');
 await seed({'users/partner':{status:'suspended',roles:['industryPartner']}});
 await no(read('partner','revoked_partner'));
 await seed({'users/partner':{status:'active',roles:['industryPartner']}});
});
test('author can edit their single legacy note; closed and historical applications remain reviewable',async()=>{
 await fixture('legacy');
 await seed({'applicationReviews/legacy-id':{id:'legacy-id',applicationID:'legacy',reviewerID:'partner',internalNote:'Old note',createdAt:stamp}});
 await ok(queryNote('partner','legacy'));
 await ok(updateDoc(doc(db('partner'),'applicationReviews/legacy-id'),{internalNote:'Edited',updatedAt:serverTimestamp()}));
 for(const status of ['reviewing','shortlisted','offered','accepted','rejected','declined','withdrawn']) {
  const id='history-'+status;await fixture(id,status);await ok(create(id));
 }
 await seed({'opportunities/listing':{publisherID:'partner',status:'closed'}});
 await ok(read('partner','legacy-id'));
 await seed({'opportunities/listing':{publisherID:'partner',status:'draft'}});
 await no(read('partner','legacy-id'));
});
test('listing ownership alone does not grant supervisors or coordinators note access',async()=>{
 for(const uid of ['supervisor','coordinator']) {
  await seed({['opportunities/staff-'+uid]:{publisherID:uid,status:'published'},
   ['applications/staff-'+uid]:{studentID:'student',opportunityID:'staff-'+uid,status:'submitted'},
   ['applicationReviews/staff-'+uid+'_'+uid]:{...fields('staff-'+uid,uid),createdAt:stamp,updatedAt:stamp}});
  await no(read(uid,'staff-'+uid+'_'+uid));await no(queryNote(uid,'staff-'+uid));
  await no(updateDoc(doc(db(uid),'applicationReviews/staff-'+uid+'_'+uid),{internalNote:'Changed',updatedAt:serverTimestamp()}));
 }
});
