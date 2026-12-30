import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,query,where,serverTimestamp,Timestamp} from 'firebase/firestore';
let env;
const db=uid=>env.authenticatedContext(uid).firestore();
const draft=(id,uid)=>({id,publisherID:uid,title:'',organizationName:'',description:'',location:'',arrangement:'onsite',
 eligibility:'',cvRequired:true,skillClusters:[],status:'draft',createdAt:serverTimestamp(),updatedAt:serverTimestamp()});
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-posting',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const [uid,role,status] of [['sup','supervisor','active'],['other','industryPartner','active'],['ip','industryPartner','active'],['s','student','active'],['blocked','supervisor','suspended']])
   await setDoc(doc(ctx.firestore(),'users',uid),{id:uid,roles:[role],status});
  for(const status of ['published','closed']) await setDoc(doc(ctx.firestore(),'opportunities',status),{...draft(status,'ip'),status});
 });
});
after(async()=>{await env?.cleanup()});
test('industry partners create and edit incomplete drafts with no type',async()=>{
 for(const uid of ['ip','other']) {
  const ref=doc(db(uid),'opportunities',uid);
  await ok(setDoc(ref,draft(uid,uid)));
  await ok(updateDoc(ref,{title:'Updated',capacity:2,updatedAt:serverTimestamp()}));
  await no(updateDoc(ref,{type:'clp',updatedAt:serverTimestamp()}));
  await no(updateDoc(ref,{capacity:0,updatedAt:serverTimestamp()}));
  await no(updateDoc(ref,{publisherID:uid==='ip'?'other':'ip',updatedAt:serverTimestamp()}));
  await no(updateDoc(ref,{status:'published',updatedAt:serverTimestamp()}));
  await no(updateDoc(ref,{status:'closed',updatedAt:serverTimestamp()}));
 }
});
test('draft writes require active publisher ownership; direct published creation denied',async()=>{
 for(const uid of ['s','blocked']) await no(setDoc(doc(db(uid),'opportunities',uid),draft(uid,uid)));
 await no(setDoc(doc(db('ip'),'opportunities','forged'),draft('forged','other')));
 await no(setDoc(doc(db('ip'),'opportunities','direct'),{...draft('direct','ip'),status:'published'}));
 await no(updateDoc(doc(db('other'),'opportunities','ip'),{title:'Forged',updatedAt:serverTimestamp()}));
 await no(deleteDoc(doc(db('other'),'opportunities','ip')));
 await ok(deleteDoc(doc(db('other'),'opportunities','other')));
});
test('published/closed listings are read-only to clients and student query sees only published',async()=>{
 for(const id of ['published','closed']) {
  await ok(getDoc(doc(db('ip'),'opportunities',id)));
  await no(updateDoc(doc(db('ip'),'opportunities',id),{title:'Edited',updatedAt:serverTimestamp()}));
  await no(deleteDoc(doc(db('ip'),'opportunities',id)));
 }
 await no(getDoc(doc(db('s'),'opportunities','ip')));
 await no(getDoc(doc(db('s'),'opportunities','closed')));
 const feed=await ok(getDocs(query(collection(db('s'),'opportunities'),where('status','==','published'))));
 assert.deepEqual(feed.docs.map(d=>d.id),['published']);
 const owned=await ok(getDocs(query(collection(db('ip'),'opportunities'),where('publisherID','==','ip'))));
 assert.deepEqual(new Set(owned.docs.map(d=>d.id)),new Set(['ip','published','closed']));
 await no(getDocs(collection(db('ip'),'opportunities')));
});

test('publisher applicant query excludes private drafts and other publishers',async()=>{
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const status of ['draft','submitted','reviewing','accepted'])
   await setDoc(doc(ctx.firestore(),'applications',status),{id:status,opportunityID:'published',studentID:'s',status});
 });
 const applicants=uid=>query(collection(db(uid),'applications'),where('opportunityID','==','published'),where('status','!=','draft'));
 const results=await ok(getDocs(applicants('ip')));
 assert.deepEqual(new Set(results.docs.map(d=>d.id)),new Set(['submitted','reviewing','accepted']));
 await no(getDocs(applicants('other')));
 await no(getDocs(applicants('blocked')));
 await no(getDocs(query(collection(db('ip'),'applications'),where('opportunityID','==','published'))));
});

const ready=(id,uid)=>({...draft(id,uid),title:'Placement',organizationName:'Organization',description:'Summary',
 location:'Location',eligibility:'Requirements',capacity:2,
 applicationDeadline:Timestamp.fromMillis(Date.now()+86400000),startDate:Timestamp.fromMillis(Date.now()+172800000),
 endDate:Timestamp.fromMillis(Date.now()+259200000)});
const change=(ref,status,patch={})=>updateDoc(ref,{status,updatedAt:serverTimestamp(),...patch});
test('Spark permits active owners to publish complete drafts and close listings',async()=>{
 for(const uid of ['ip','other']) {
  const id='lifecycle-'+uid,ref=doc(db(uid),'opportunities',id);
  await ok(setDoc(ref,ready(id,uid)));
  await ok(change(ref,'published'));
  await ok(getDoc(doc(db('s'),'opportunities',id)));
  await no(updateDoc(ref,{title:'Changed live',updatedAt:serverTimestamp()}));
  await no(change(ref,'draft'));
  await ok(change(ref,'closed'));
  await no(getDoc(doc(db('s'),'opportunities',id)));
  await no(change(ref,'published'));
  await no(change(ref,'draft'));
 }
});
test('publish rejects incomplete text, invalid dates and capacity, including direct SDK bypasses',async()=>{
 const base=ready('invalid','ip');
 const patches=[{title:''},{title:' \n\t '},{organizationName:' '},{description:' '},{location:' '},{eligibility:' '},
  {capacity:null},{capacity:0},{capacity:1.5},{capacity:9007199254740992},
  {startDate:null},{endDate:null},{applicationDeadline:null},
  {applicationDeadline:Timestamp.fromMillis(0)}, {applicationDeadline:base.startDate},
  {applicationDeadline:base.endDate},{endDate:base.startDate},
  {arrangement:'invalid'},{skillClusters:['invalid']},{cvRequired:'yes'},{type:'placement'}];
 for(let i=0;i<patches.length;i++) {
  const id='invalid-'+i;
  await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),'opportunities',id),{...base,id,...patches[i]}));
  await no(change(doc(db('ip'),'opportunities',id),'published'));
 }
});
test('lifecycle cannot change ownership, content, identity, timestamps or privileged fields',async()=>{
 const id='protected',ref=doc(db('ip'),'opportunities',id);
 await ok(setDoc(ref,ready(id,'ip')));
 for(const uid of ['other','s','blocked']) await no(change(doc(db(uid),'opportunities',id),'published'));
 for(const patch of [{publisherID:'other'},{id:'other'},{title:'Changed'}, {capacity:20},
   {supervisorID:'sup'},{coverImage:{}},{createdAt:serverTimestamp()},{updatedAt:Timestamp.fromMillis(0)}])
  await no(change(ref,'published',patch));
 await no(change(ref,'closed'));
 await ok(change(ref,'published'));
 await no(change(doc(db('other'),'opportunities',id),'closed'));
 await no(change(ref,'closed',{capacity:20}));
 await env.withSecurityRulesDisabled(ctx=>updateDoc(doc(ctx.firestore(),'users','ip'),{status:'suspended'}));
 await no(change(ref,'closed'));
 await env.withSecurityRulesDisabled(ctx=>updateDoc(doc(ctx.firestore(),'users','ip'),{status:'active'}));
 await ok(change(ref,'closed'));
});
test('existing supervisor assignments must refer to active supervisor accounts on publish',async()=>{
 for(const supervisorID of ['sup','s','blocked','missing']) {
  const id='assigned-'+supervisorID;
  await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),'opportunities',id),{...ready(id,'ip'),supervisorID}));
  const write=change(doc(db('ip'),'opportunities',id),'published');
  if(supervisorID==='sup') await ok(write); else await no(write);
 }
});

test('public cover metadata is restricted to the configured cloud and draft owner',async()=>{
 const image={publicID:'opportunity-covers/cover-1',secureURL:'https://res.cloudinary.com/hkzrvbvf/image/upload/v1/opportunity-covers/cover-1.jpg',version:1,width:1200,height:800};
 const ref=doc(db('ip'),'opportunities','image-draft');
 await ok(setDoc(ref,{...ready('image-draft','ip'),coverImage:image}));
 for(const patch of [{secureURL:'https://example.com/photo.jpg'},{secureURL:image.secureURL+'?token=secret'},
    {publicID:'cvs/private'},{width:0},{height:1601},{version:-1},{secret:'not-allowed'}])
  await no(updateDoc(ref,{coverImage:{...image,...patch},updatedAt:serverTimestamp()}));
 await no(updateDoc(doc(db('other'),'opportunities','image-draft'),{coverImage:null,updatedAt:serverTimestamp()}));
 await ok(updateDoc(ref,{coverImage:null,updatedAt:serverTimestamp()}));
 await ok(updateDoc(ref,{coverImage:image,updatedAt:serverTimestamp()}));
 await ok(change(ref,'published'));
 await no(updateDoc(ref,{coverImage:null,updatedAt:serverTimestamp()}));
 await ok(change(ref,'closed'));
 await no(updateDoc(ref,{coverImage:image,updatedAt:serverTimestamp()}));
});

test('supervisors cannot create drafts or manage even their legacy listings',async()=>{
 const ref=id=>doc(db('sup'),'opportunities',id);
 await no(setDoc(ref('new'),ready('new','sup')));
 await no(setDoc(ref('live'),{...ready('live','sup'),status:'published'}));
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const status of ['draft','published','closed']) {
   const id='legacy-'+status;
   await setDoc(doc(ctx.firestore(),'opportunities',id),{...ready(id,'sup'),status});
  }
 });
 await no(getDoc(ref('legacy-draft')));
 await no(getDoc(ref('legacy-closed')));
 await ok(getDoc(ref('legacy-published')));
 await no(updateDoc(ref('legacy-draft'),{title:'Edited',updatedAt:serverTimestamp()}));
 await no(change(ref('legacy-draft'),'published'));
 await no(deleteDoc(ref('legacy-draft')));
 await no(change(ref('legacy-published'),'closed'));
 await no(getDocs(query(collection(db('sup'),'opportunities'),where('publisherID','==','sup'))));
});

test('brief fields are optional bounded text on partner drafts', async () => {
 const ref=doc(db('ip'),'opportunities','brief');
 await ok(setDoc(ref,{...draft('brief','ip'),objectives:'Design',deliverables:'Report'}));
 await no(updateDoc(ref,{objectives:55,updatedAt:serverTimestamp()}));
 await no(updateDoc(ref,{deliverables:'x'.repeat(5001),updatedAt:serverTimestamp()}));
 await ok(updateDoc(ref,{deliverables:'Final report',updatedAt:serverTimestamp()}));
});

test('only a coordinator can request contact changes and a contact cannot extend access', async()=>{
 await env.withSecurityRulesDisabled(async ctx=>{
  const admin=ctx.firestore();
  await setDoc(doc(admin,'users/c'),{roles:['coordinator'],status:'active'});
  await setDoc(doc(admin,'opportunities/delegated'),{...draft('delegated','ip'),contactIDs:['other']});
  await setDoc(doc(admin,'applications/delegated'),{opportunityID:'delegated',studentID:'s',status:'submitted'});
 });
 const path='partnerOrganisationRequests/request';
 const request={actorID:'c',sourceID:'ip',targetID:'other',action:'add',status:'pending',createdAt:serverTimestamp()};
 await no(setDoc(doc(db('ip'),path),request));
 await ok(setDoc(doc(db('c'),path),request));
 await no(updateDoc(doc(db('c'),path),{status:'done'}));
 await no(getDoc(doc(db('other'),path)));
 const contact=db('other');
 const posting=doc(contact,'opportunities/delegated');
 await ok(getDocs(query(collection(contact,'opportunities'),where('contactIDs','array-contains','other'))));
 await ok(getDoc(doc(contact,'applications/delegated')));
 await ok(updateDoc(posting,{title:'Updated',updatedAt:serverTimestamp()}));
 await no(updateDoc(posting,{contactIDs:['s'],updatedAt:serverTimestamp()}));
 await no(updateDoc(posting,{publisherID:'other',updatedAt:serverTimestamp()}));
 await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'opportunities/delegated'),{contactIDs:[]}));
 await no(getDoc(doc(contact,'applications/delegated')));
 await no(getDoc(posting));
});

test('new postings must use the trusted organisation membership for every creator',async()=>{
 const team={ownerID:'ip',contactIDs:['other']};
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const id of ['ip','other']) await setDoc(doc(ctx.firestore(),'partnerMemberships',id),team);
 });
 for(const uid of ['ip','other']) {
  const client=db(uid), id='shared-'+uid;
  const membership=doc(client,'partnerMemberships',uid), posting=doc(client,'opportunities',id);
  await ok(getDoc(membership));
  await no(setDoc(membership,{ownerID:uid,contactIDs:[]}));
  await no(setDoc(posting,draft(id,uid)));
  await no(setDoc(posting,{...draft(id,'ip'),contactIDs:['other','outsider']}));
  await ok(setDoc(posting,{...draft(id,'ip'),contactIDs:['other']}));
  await ok(getDoc(doc(db(uid==='ip'?'other':'ip'),'opportunities',id)));
 }
});
