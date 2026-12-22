import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,query,where,serverTimestamp,Timestamp,writeBatch} from 'firebase/firestore';
let env;
const db=(uid,email=uid+'@example.test')=>env.authenticatedContext(uid,{email}).firestore();
const record=(uid,patch={})=>({id:uid,contactName:'Contact',email:uid+'@example.test',organizationName:'Organisation',
 jobTitle:'Manager',phone:'',website:'https://example.test',organizationDescription:'Design placements',
 status:'pending',createdAt:serverTimestamp(),updatedAt:serverTimestamp(),...patch});
const create=(uid,patch={})=>setDoc(doc(db(uid),'industryPartnerRegistrations/'+uid),record(uid,patch));
const seed=records=>env.withSecurityRulesDisabled(async ctx=>{
 for(const [path,value] of Object.entries(records))await setDoc(doc(ctx.firestore(),path),value);
});
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');assert.ok(['127.0.0.1','localhost'].includes(host));
 env=await initializeTestEnvironment({projectId:'demo-ufuq-registration',firestore:{host,port:Number(port),
  rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await seed({'users/coordinator':{id:'coordinator',roles:['coordinator'],status:'active'},
  'users/partner':{id:'partner',roles:['industryPartner'],status:'active'},
  'users/student':{id:'student',roles:['student'],status:'active'},
  'users/inactive':{id:'inactive',roles:['coordinator'],status:'suspended'}});
});
after(async()=>env?.cleanup());
test('an Auth-only applicant can submit and read their own pending registration without active access',async()=>{
 await ok(create('new'));
 await ok(getDoc(doc(db('new'),'industryPartnerRegistrations/new')));
 await no(getDocs(query(collection(db('new'),'opportunities'),where('status','==','published'))));
 await no(setDoc(doc(db('new'),'users/new'),{id:'new',roles:['industryPartner'],status:'active'}));
 await no(setDoc(doc(db('new'),'industryPartnerProfiles/new'),{id:'new'}));
 await no(create('partner'));await no(create('student'));
});
test('signup rejects forged identity, email, role, approval metadata and invalid required fields',async()=>{
 for(const patch of [{id:'other'},{email:'someone@example.test'},{status:'approved'},{roles:['coordinator']},
  {reviewedBy:'coordinator'},{reviewedAt:Timestamp.now()},{rejectionReason:'fake'},
  {contactName:' '},{organizationName:''},{jobTitle:42},{organizationDescription:''},
  {phone:'x'.repeat(41)},{website:'javascript:bad'},{createdAt:Timestamp.fromMillis(1)}]) await no(create('invalid',patch));
 await no(setDoc(doc(db('other'),'industryPartnerRegistrations/victim'),record('victim')));
 await no(setDoc(doc(env.unauthenticatedContext().firestore(),'industryPartnerRegistrations/anon'),record('anon')));
});
test('only active coordinators can list requests; applicants cannot see other submissions',async()=>{
 await ok(create('private'));
 await ok(getDocs(query(collection(db('coordinator'),'industryPartnerRegistrations'),where('status','==','pending'))));
 for(const uid of ['private','partner','student','inactive']) {
  await no(getDocs(collection(db(uid),'industryPartnerRegistrations')));
 }
 await no(getDoc(doc(db('partner'),'industryPartnerRegistrations/private')));
 await no(getDoc(doc(db('new'),'industryPartnerRegistrations/private')));
});
test('only active coordinators can read partner accounts, including inactive accounts',async()=>{
 await seed({
  'users/directory-active':{id:'directory-active',roles:['industryPartner'],status:'active'},
  'users/directory-mixed':{id:'directory-mixed',roles:['student','industryPartner'],status:'active'},
  'users/directory-suspended':{id:'directory-suspended',roles:['industryPartner'],status:'suspended'},
  'users/directory-coordinator':{id:'directory-coordinator',roles:['coordinator'],status:'active'}
 });
 const activePartners=client=>query(collection(client,'users'),
  where('roles','array-contains','industryPartner'),where('status','==','active'));
 const allPartners=client=>query(collection(client,'users'),where('roles','array-contains','industryPartner'));
 const results=await ok(getDocs(activePartners(db('coordinator'))));
 const ids=results.docs.map(item=>item.id).sort();
 assert.deepEqual(ids,['directory-active','directory-mixed','partner']);
 await no(getDocs(collection(db('coordinator'),'users')));
 const all=await ok(getDocs(allPartners(db('coordinator'))));
 assert.ok(all.docs.some(item=>item.id==='directory-suspended'));
 await no(getDocs(query(collection(db('coordinator'),'users'),where('status','==','active'))));
 await no(getDocs(query(collection(db('coordinator'),'users'),
  where('roles','array-contains','student'),where('status','==','active'))));
 await ok(getDocs(query(collection(db('coordinator'),'users'),
  where('roles','array-contains','industryPartner'),where('status','==','suspended'))));
 await ok(getDoc(doc(db('coordinator'),'users/directory-active')));
 await no(getDoc(doc(db('coordinator'),'users/student')));
 for(const uid of ['partner','student','inactive']) {
  await no(getDocs(activePartners(db(uid))));await no(getDocs(allPartners(db(uid))));
 }
 await no(getDocs(activePartners(env.unauthenticatedContext().firestore())));
 await seed({'users/directory-active':{id:'directory-active',roles:['industryPartner'],status:'suspended'}});
 const afterSuspension=await ok(getDocs(activePartners(db('coordinator'))));
 assert.equal(afterSuspension.docs.some(item=>item.id==='directory-active'),false);
 await seed({'users/directory-coordinator':{id:'directory-coordinator',roles:['coordinator'],status:'suspended'}});
 await no(getDocs(activePartners(db('directory-coordinator'))));
});
async function changePartnerAccess(target,from,to,{actor='coordinator',operation='op-'+target+'-'+to,
 audit=true,accountPatch={},auditPatch={}}={}) {
 const client=db(actor),batch=writeBatch(client);
 batch.update(doc(client,'users/'+target),{status:to,updatedAt:serverTimestamp(),
  partnerAccessOperationID:operation,...accountPatch});
 if(audit)batch.set(doc(client,'partnerAccountAccessOperations/'+operation),{
  id:operation,targetUID:target,actorID:actor,fromStatus:from,toStatus:to,createdAt:serverTimestamp(),...auditPatch
 });
 return batch.commit();
}
test('coordinators can revoke and restore only partner-only accounts with an immutable audit',async()=>{
 await seed({
  'users/access-partner':{id:'access-partner',roles:['industryPartner'],status:'active'},
  'users/access-mixed':{id:'access-mixed',roles:['industryPartner','student'],status:'active'},
  'users/access-pending':{id:'access-pending',roles:['industryPartner'],status:'pending'},
  'industryPartnerProfiles/access-partner':{id:'access-partner'}
 });
 await ok(getDoc(doc(db('access-partner'),'industryPartnerProfiles/access-partner')));
 await no(updateDoc(doc(db('coordinator'),'users/access-partner'),{status:'suspended',updatedAt:serverTimestamp()}));
 await no(changePartnerAccess('access-partner','active','suspended',{audit:false}));
 await no(changePartnerAccess('access-partner','active','suspended',{auditPatch:{actorID:'other'}}));
 await no(changePartnerAccess('access-partner','active','suspended',{auditPatch:{fromStatus:'suspended'}}));
 await no(changePartnerAccess('access-partner','active','suspended',{accountPatch:{roles:['coordinator']}}));
 await no(changePartnerAccess('access-partner','active','suspended',{accountPatch:{displayName:'Forged'}}));
 for(const actor of ['partner','student','inactive','access-partner']) {
  await no(changePartnerAccess('access-partner','active','suspended',{actor,operation:'bad-'+actor}));
 }
 await no(changePartnerAccess('access-mixed','active','suspended'));
 await no(changePartnerAccess('access-pending','pending','active'));
 await ok(changePartnerAccess('access-partner','active','suspended'));
 await no(getDoc(doc(db('access-partner'),'industryPartnerProfiles/access-partner')));
 const audit=doc(db('coordinator'),'partnerAccountAccessOperations/op-access-partner-suspended');
 await ok(getDoc(audit));await no(updateDoc(audit,{toStatus:'active'}));await no(deleteDoc(audit));
 await no(changePartnerAccess('access-partner','suspended','active',{operation:'op-access-partner-suspended'}));
 await ok(changePartnerAccess('access-partner','suspended','active'));
 await ok(getDoc(doc(db('access-partner'),'industryPartnerProfiles/access-partner')));
});
test('standalone role grants and reviews remain denied, including for coordinators',async()=>{
 await ok(create('review'));
 for(const uid of ['review','coordinator','partner','student']) {
  await no(updateDoc(doc(db(uid),'industryPartnerRegistrations/review'),{status:'approved',reviewedBy:uid,updatedAt:serverTimestamp()}));
  if(uid!=='review')await no(updateDoc(doc(db(uid),'industryPartnerRegistrations/review'),{contactName:'Changed',updatedAt:serverTimestamp()}));
  await no(deleteDoc(doc(db(uid),'industryPartnerRegistrations/review')));
  await no(setDoc(doc(db(uid),'users/review'),{id:'review',roles:['industryPartner'],status:'active'}));
  await no(setDoc(doc(db(uid),'industryPartnerRegistrationReviews/review'),{status:'approved'}));
 }
 await seed({'industryPartnerRegistrations/rejected':{...record('rejected'),status:'rejected',rejectionReason:'Not verified'}});
 await ok(getDoc(doc(db('rejected'),'industryPartnerRegistrations/rejected')));
});

const proof=uid=>updateDoc(doc(env.authenticatedContext(uid,{email:uid+'@example.test',email_verified:true}).firestore(),
 'industryPartnerRegistrations/'+uid),{emailVerifiedAt:serverTimestamp(),updatedAt:serverTimestamp()});
async function review(uid,{actor='coordinator',approve=true,reason='Organisation could not be verified',
 audit=true,user=true,profile=true,userPatch={},profilePatch={},reviewPatch={},auditPatch={}}={}) {
 const client=db(actor),batch=writeBatch(client),status=approve?'approved':'rejected';
 batch.update(doc(client,'industryPartnerRegistrations/'+uid),{status,reviewedBy:actor,
  reviewedAt:serverTimestamp(),updatedAt:serverTimestamp(),rejectionReason:approve?null:reason,...reviewPatch});
 if(approve&&user)batch.set(doc(client,'users/'+uid),{id:uid,displayName:'Contact',email:uid+'@example.test',
  roles:['industryPartner'],status:'active',createdAt:serverTimestamp(),updatedAt:serverTimestamp(),...userPatch});
 if(approve&&profile)batch.set(doc(client,'industryPartnerProfiles/'+uid),{id:uid,organizationName:'Organisation',
  jobTitle:'Manager',phone:'',website:'https://example.test',organizationDescription:'Design placements',
  createdAt:serverTimestamp(),updatedAt:serverTimestamp(),...profilePatch});
 if(audit)batch.set(doc(client,'industryPartnerRegistrationReviews/'+uid),{id:uid,registrationID:uid,actorID:actor,
  status,reason:approve?null:reason,createdAt:serverTimestamp(),...auditPatch});
 return batch.commit();
}
test('email verification proof requires the matching verified Auth token and cannot be forged or edited',async()=>{
 await ok(create('proof'));
 const fields={emailVerifiedAt:serverTimestamp(),updatedAt:serverTimestamp()};
 await no(updateDoc(doc(db('proof'),'industryPartnerRegistrations/proof'),fields));
 await no(updateDoc(doc(env.authenticatedContext('proof',{email:'other@example.test',email_verified:true}).firestore(),
  'industryPartnerRegistrations/proof'),fields));
 await no(updateDoc(doc(db('coordinator'),'industryPartnerRegistrations/proof'),fields));
 await no(create('fake-proof',{emailVerifiedAt:serverTimestamp()}));
 await ok(proof('proof'));
 await no(proof('proof'));
 await no(updateDoc(doc(db('proof'),'industryPartnerRegistrations/proof'),{emailVerifiedAt:null,updatedAt:serverTimestamp()}));
});
test('coordinator atomically approves only a verified pending partner with matching account profile and audit',async()=>{
 await ok(create('approved'));
 await no(review('approved'));
 await ok(proof('approved'));
 for(const patch of [{audit:false},{user:false},{profile:false},
  {userPatch:{roles:['coordinator']}},{userPatch:{roles:['student']}},{userPatch:{roles:['industryPartner','student']}},
  {userPatch:{email:'other@example.test'}},{userPatch:{displayName:'Changed'}},
  {profilePatch:{organizationName:'Changed'}},{auditPatch:{actorID:'other'}},
  {reviewPatch:{contactName:'Changed'}},{reviewPatch:{reviewedAt:Timestamp.fromMillis(1)}}]) await no(review('approved',patch));
 await ok(review('approved'));
 const saved=(await ok(getDoc(doc(db('approved'),'users/approved')))).data();
 assert.deepEqual(saved.roles,['industryPartner']);assert.equal(saved.status,'active');
 await ok(getDoc(doc(db('approved'),'industryPartnerProfiles/approved')));
 await ok(getDoc(doc(db('coordinator'),'industryPartnerRegistrationReviews/approved')));
 await no(getDoc(doc(db('approved'),'industryPartnerRegistrationReviews/approved')));
 await no(review('approved'));
 await no(updateDoc(doc(db('coordinator'),'users/approved'),{roles:['coordinator']}));
 await no(updateDoc(doc(db('coordinator'),'industryPartnerRegistrationReviews/approved'),{status:'rejected'}));
 await no(deleteDoc(doc(db('coordinator'),'industryPartnerRegistrationReviews/approved')));
});
test('unverified registrations may be rejected atomically without creating a user and cannot later be approved',async()=>{
 await ok(create('rejection'));
 await no(review('rejection',{approve:false,audit:false}));
 await no(review('rejection',{approve:false,reason:' '}));
 await ok(review('rejection',{approve:false}));
 assert.equal((await ok(getDoc(doc(db('rejection'),'users/rejection')))).exists(),false);
 assert.equal((await ok(getDoc(doc(db('rejection'),'industryPartnerRegistrations/rejection')))).data().status,'rejected');
 await no(proof('rejection'));await no(review('rejection'));
});
test('pending applicants, other roles and suspended coordinators cannot provision accounts or review themselves',async()=>{
 await ok(create('restricted'));await ok(proof('restricted'));
 for(const actor of ['restricted','partner','student','inactive'])await no(review('restricted',{actor}));
 await ok(create('collision'));await ok(proof('collision'));
 await seed({'users/collision':{id:'collision',roles:['student'],status:'active'}});
 await no(review('collision'));
});

test('owners can correct pending details while identity verification and review metadata remain unchanged',async()=>{
 const uid='editable';await ok(create(uid));await ok(proof(uid));
 const reference=doc(db(uid),'industryPartnerRegistrations/'+uid);
 const before=(await getDoc(reference)).data();
 await ok(updateDoc(reference,{contactName:'Corrected contact',organizationName:'Corrected organisation',
  jobTitle:'Director',phone:'+973 12345678',website:'https://updated.example.test',
  organizationDescription:'Updated description',updatedAt:serverTimestamp()}));
 const after=(await getDoc(reference)).data();
 assert.equal(after.contactName,'Corrected contact');assert.equal(after.status,'pending');
 assert.equal(after.email,before.email);assert.ok(after.createdAt.isEqual(before.createdAt));
 assert.ok(after.emailVerifiedAt.isEqual(before.emailVerifiedAt));
 for(const patch of [{id:'other'},{email:'other@example.test'},{status:'approved'},
  {emailVerifiedAt:null},{reviewedBy:'coordinator'},{roles:['industryPartner']},
  {createdAt:serverTimestamp()},{contactName:' '},{organizationName:42},{jobTitle:''},
  {phone:'x'.repeat(41)},{website:'javascript:bad'},{organizationDescription:''}]) {
  await no(updateDoc(reference,{...patch,updatedAt:serverTimestamp()}));
 }
 for(const actor of ['coordinator','partner','student','new']) {
  await no(updateDoc(doc(db(actor),'industryPartnerRegistrations/'+uid),{contactName:'Forged',updatedAt:serverTimestamp()}));
 }
 // An approval based on old displayed details cannot provision mismatched records.
 await no(review(uid));
 await ok(review(uid,{userPatch:{displayName:'Corrected contact'},profilePatch:{
  organizationName:'Corrected organisation',jobTitle:'Director',phone:'+973 12345678',
  website:'https://updated.example.test',organizationDescription:'Updated description'}}));
 await no(updateDoc(reference,{contactName:'Late edit',updatedAt:serverTimestamp()}));
});
test('reviewed registrations cannot be edited and corrections must use server timestamps',async()=>{
 await ok(create('edit-rejected'));
 const ref=doc(db('edit-rejected'),'industryPartnerRegistrations/edit-rejected');
 await no(updateDoc(ref,{contactName:'Corrected',updatedAt:Timestamp.fromMillis(1)}));
 await ok(updateDoc(ref,{contactName:'Corrected',updatedAt:serverTimestamp()}));
 await ok(review('edit-rejected',{approve:false}));
 await no(updateDoc(ref,{contactName:'Reopened',updatedAt:serverTimestamp()}));
});
