import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {Bytes,doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteField, deleteDoc,query,where,serverTimestamp,Timestamp,writeBatch,runTransaction} from 'firebase/firestore';
import {ref,uploadBytes,getBytes,deleteObject,updateMetadata} from 'firebase/storage';
let env;
const stamp=Timestamp.fromMillis(1700000000000);
const db=uid=>env.authenticatedContext(uid).firestore();
const read=(uid,path)=>getDoc(doc(db(uid),path));
const edit=(uid,path,data)=>updateDoc(doc(db(uid),path),data);
const seed=records=>env.withSecurityRulesDisabled(async ctx=>{for(const [path,data] of Object.entries(records)) await setDoc(doc(ctx.firestore(),path),data)});
before(async()=>{
 const [host,port]=(process.env.FIRESTORE_EMULATOR_HOST||'').split(':');
 assert.ok(['127.0.0.1','localhost'].includes(host));
 const [storageHost,storagePort]=(process.env.FIREBASE_STORAGE_EMULATOR_HOST || '127.0.0.1:9199').split(':');
 assert.ok(['127.0.0.1','localhost'].includes(storageHost));
 env=await initializeTestEnvironment({projectId:'demo-ufuq',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')},storage:{host:storageHost,port:Number(storagePort),rules:await readFile('../../storage.rules','utf8')}});
 await seed({
  'users/s':{status:'active',roles:['student']},'users/other':{status:'active',roles:['student']},
  'users/t':{status:'active',roles:['supervisor']},'users/ip':{status:'active',roles:['industryPartner']},
  'users/c':{status:'active',roles:['coordinator']},'users/blocked':{status:'suspended',roles:['student']},
  'studentProfiles/s':{id:'s',studentNumber:'123',programme:'Computing',cohortID:'cohort1',contactEmail:'s@example.test',introduction:'',interests:[],skills:[],recommendationConsent:false,updatedAt:stamp},
  'programmes/programme1':{id:'programme1',name:'Computing',isActive:true},
  'cohorts/cohort1':{id:'cohort1',programmeID:'programme1',isActive:true},
  'studentEnrollments/other_cohort1':{id:'other_cohort1',studentID:'other',programmeID:'programme1',cohortID:'cohort1',status:'active'},
  'studentEnrollments/s_cohort1':{studentID:'s',cohortID:'cohort1',status:'active'},
  'supervisorParticipations/t_cohort1':{supervisorID:'t',cohortID:'cohort1',status:'active'},
  'projects/p':{studentIDs:['s','other'],supervisorIDs:['t'],industryPartnerIDs:['ip'],coordinatorIDs:[],cohortID:'cohort1'},
  'projects/private':{studentIDs:['other'],supervisorIDs:[],industryPartnerIDs:[],coordinatorIDs:[],cohortID:'cohort2'},
  'milestones/m':{projectID:'p',studentID:'s',status:'inProgress'},'milestones/other':{projectID:'p',studentID:'other',status:'approved'},
  'opportunities/pub':{publisherID:'ip',status:'published'},'opportunities/draft':{publisherID:'ip',status:'draft'},
  'applications/a':{studentID:'s',opportunityID:'pub',status:'submitted'},'applications/draft':{studentID:'s',opportunityID:'pub',status:'draft'},
  'applicationReviews/r':{id:'r',applicationID:'a',reviewerID:'ip',internalNote:'Private',createdAt:stamp},'applicationEvents/e':{applicationID:'a'},
  'progressSubmissions/sub':{projectID:'p',studentID:'s',milestoneID:'m'},'submissionReviews/r':{submissionID:'sub'},
  'journeyTemplates/public':{cohortID:'cohort1',publishedAt:stamp},'journeyTemplates/draft':{publishedAt:null},
  'users/s/notifications/n':{title:'Notice',readAt:null},'users/s/recommendations/r':{dismissedAt:null},'users/s/achievements/a':{studentID:'s'}
 });
});
after(async()=>{await env?.cleanup()});
test('profile editable fields, timestamps and protected academic identity',async()=>{
 await ok(edit('s','studentProfiles/s',{introduction:'Updated',skills:['technology'],updatedAt:serverTimestamp()}));
 for(const field of ['id','studentNumber','programme','cohortID','roles']) await no(edit('s','studentProfiles/s',{[field]:'forged',updatedAt:serverTimestamp()}));
 await no(edit('s','studentProfiles/s',{skills:['invented'],updatedAt:serverTimestamp()}));
 await no(edit('s','studentProfiles/s',{updatedAt:stamp}));
 await no(read('other','studentProfiles/s'));await no(edit('other','studentProfiles/s',{introduction:'forged'}));
 await no(setDoc(doc(db('other'),'studentProfiles/other'),{id:'other'}));
 await no(deleteDoc(doc(db('s'),'studentProfiles/s')));
});
test('profile GitHub and LinkedIn links are validated',async()=>{
 await ok(edit('s','studentProfiles/s',{githubURL:'https://github.com/sara',linkedInURL:'https://www.linkedin.com/in/sara',updatedAt:serverTimestamp()}));
 for(const bad of ['http://github.com/sara','https://evil.example/sara','https://github.com.evil.com/sara','https://github.com/','https://github.com/sara?x=1','https://github.com/sara smith','https://github.com/'+'a'.repeat(200)])
  await no(edit('s','studentProfiles/s',{githubURL:bad,updatedAt:serverTimestamp()}));
 await no(edit('s','studentProfiles/s',{linkedInURL:'https://github.com/sara',updatedAt:serverTimestamp()}));
 await no(edit('other','studentProfiles/s',{githubURL:'https://github.com/forged',updatedAt:serverTimestamp()}));
 await ok(edit('s','studentProfiles/s',{githubURL:deleteField(),updatedAt:serverTimestamp()}));
});
test('students create their own profile once without staff profile provisioning',async()=>{
 const profile=uid=>({id:uid,studentNumber:'456',programme:'Computing',programmeID:'programme1',cohortID:'cohort1',contactEmail:'student@example.test',introduction:'Hello',interests:['Design'],skills:['technology'],developmentGoal:null,cv:null,recommendationConsent:false,updatedAt:serverTimestamp()});
 const create=(uid,data)=>setDoc(doc(db(uid),'studentProfiles/'+uid),data);
 await ok(read('other','studentProfiles/other'));
 for(const patch of [{id:'s'},{studentNumber:''},{programme:123},{programmeID:'bad/id'},{cohortID:''},{cohortID:'cohort2'},{programmeID:'programme2'},{roles:['coordinator']},{skills:['invented']},{updatedAt:stamp},{cv:{storagePath:'cvs/s/v1'}}])
  await no(create('other',{...profile('other'),...patch}));
 for(const field of ['programme','programmeID','cohortID','contactEmail']){
  const data=profile('other');delete data[field];await no(create('other',data));
 }
 const noStudentNumber=profile('other');delete noStudentNumber.studentNumber;
 await ok(create('other',noStudentNumber));
 for(const uid of ['t','blocked','missing']) await no(create(uid,profile(uid)));
 await no(setDoc(doc(db('s'),'studentProfiles/other'),profile('other')));
 await no(setDoc(doc(env.unauthenticatedContext().firestore(),'studentProfiles/other'),profile('other')));
 await ok(edit('other','studentProfiles/other',{introduction:'Updated',interests:[],skills:['communication'],developmentGoal:'technology',recommendationConsent:true,updatedAt:serverTimestamp()}));
 for(const field of ['id','studentNumber','programme','programmeID','cohortID','contactEmail']){
  await no(edit('other','studentProfiles/other',{[field]:'changed',updatedAt:serverTimestamp()}));
 }
 await no(create('other',{...profile('other'),studentNumber:'new'}));
 await no(deleteDoc(doc(db('other'),'studentProfiles/other')));
});
test('CV metadata validates owner path, type and size',async()=>{
 const cv={id:'v1',storagePath:'cvs/s/v1',fileName:'cv.pdf',contentType:'application/pdf',byteCount:100,uploadedBy:'s',uploadedAt:stamp};
 await ok(edit('s','studentProfiles/s',{cv,updatedAt:serverTimestamp()}));
 const downloadURL='https://res.cloudinary.com/hkzrvbvf/raw/upload/v1/cvs/s/v1.pdf';
 await ok(edit('s','studentProfiles/s',{cv:{...cv,downloadURL},updatedAt:serverTimestamp()}));
 for(const bad of ['http://res.cloudinary.com/hkzrvbvf/raw/upload/v1/cvs/s/v1.pdf',
   'https://evil.example/cv.pdf','https://res.cloudinary.com/other/raw/upload/v1/cvs/s/v1.pdf',
   'https://res.cloudinary.com/hkzrvbvf/raw/upload/v1/cvs/other/v1.pdf',
   downloadURL+'?download=1']) {
   await no(edit('s','studentProfiles/s',{cv:{...cv,downloadURL:bad},updatedAt:serverTimestamp()}));
 }

 for(const patch of [{storagePath:'cvs/other/v1'},{uploadedBy:'other'},{byteCount:20000000},{contentType:'text/html'},{downloadURL:'public'}]) await no(edit('s','studentProfiles/s',{cv:{...cv,...patch},updatedAt:serverTimestamp()}));
});
test('project participants and matching queries only',async()=>{
 for(const uid of ['s','t','ip']) await ok(read(uid,'projects/p'));
 for(const uid of ['s','t','ip','blocked']) await no(read(uid,'projects/private'));
 await no(getDocs(collection(db('s'),'projects')));
 for(const [uid,field] of [['s','studentIDs'],['t','supervisorIDs'],['ip','industryPartnerIDs']]) {
   const assigned=query(collection(db(uid),'projects'),where(field,'array-contains',uid));
   if(uid==='ip') await ok(getDocs(assigned));
   else {
     await no(getDocs(assigned));
     await ok(getDocs(query(assigned,where('cohortID','==','cohort1'))));
   }
 }
 await no(edit('s','projects/p',{studentIDs:['intruder']}));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'projects/p')));
});
test('coordinators require trusted cohort grants',async()=>{
 await no(read('c','projects/p'));
 await no(read('c','studentProfiles/s'));
 await no(setDoc(doc(db('c'),'coordinatorAccess/c'),{cohortIDs:['cohort1']}));
 await seed({'coordinatorAccess/c':{cohortIDs:['cohort1']}});
 await ok(read('c','projects/p'));await no(read('c','projects/private'));
 await ok(read('c','studentProfiles/s'));
 await ok(getDocs(query(collection(db('c'),'projects'),where('cohortID','==','cohort1'))));
});
test('programme catalogue and cohort records are readable only within the intended scope',async()=>{
 await seed({
  'programmes/demo-programme-alpha':{id:'demo-programme-alpha',name:'Development demo programme Alpha',isActive:true,isDemonstration:true},
  'cohorts/cohort1':{id:'cohort1',programmeID:'demo-programme-alpha',isActive:true},
  'cohorts/cohort2':{id:'cohort2',programmeID:'demo-programme-alpha',isActive:true},
  'coordinatorAccess/c':{cohortIDs:['cohort1']},
  'studentEnrollments/s_cohort1':{id:'s_cohort1',studentID:'s',cohortID:'cohort1',status:'active'},
  'supervisorParticipations/t_cohort1':{id:'t_cohort1',supervisorID:'t',cohortID:'cohort1',status:'active'}
 });
 await ok(read('s','programmes/demo-programme-alpha'));
 await ok(read('c','cohorts/cohort1'));
 await no(read('c','cohorts/cohort2'));
 await ok(read('s','cohorts/cohort1'));
 await no(read('s','cohorts/cohort2'));
 await ok(read('t','cohorts/cohort1'));
 await no(read('t','cohorts/cohort2'));
 await ok(read('c','studentEnrollments/s_cohort1'));
 await no(read('other','studentEnrollments/s_cohort1'));
 await ok(read('c','supervisorParticipations/t_cohort1'));
 await no(read('s','supervisorParticipations/t_cohort1'));
 await no(setDoc(doc(db('c'),'cohorts/forged'),{id:'forged',programmeID:'demo-programme-alpha'}));
 await no(setDoc(doc(db('c'),'studentEnrollments/forged'),{id:'forged',studentID:'other'}));
 await no(setDoc(doc(db('c'),'supervisorParticipations/forged'),{id:'forged',supervisorID:'other'}));
});
test('milestones private between students; staff scope enforced',async()=>{
 await ok(read('s','milestones/m'));await no(read('s','milestones/other'));
 await ok(getDocs(query(collection(db('s'),'milestones'),where('projectID','==','p'),where('studentID','==','s'))));
 await no(getDocs(query(collection(db('s'),'milestones'),where('projectID','==','p'))));
 await ok(getDocs(query(collection(db('t'),'milestones'),where('projectID','==','p'))));
 for(const uid of ['s','t']) await no(edit(uid,'milestones/m',{status:'approved'}));
});
test('opportunity drafts omit type; create and update reject the removed field',async()=>{
 const draft={id:'placement',publisherID:'ip',title:'Placement',organizationName:'Partner',description:'Placement description',location:'Bahrain',arrangement:'onsite',eligibility:'Students',cvRequired:true,skillClusters:['technology'],status:'draft',createdAt:serverTimestamp(),updatedAt:serverTimestamp()};
 const target=doc(db('ip'),'opportunities/placement');
 await no(setDoc(target,{...draft,type:'internship'}));
 await ok(setDoc(target,draft));
 await ok(updateDoc(target,{title:'Updated placement',updatedAt:serverTimestamp()}));
 await no(updateDoc(target,{type:'internship',updatedAt:serverTimestamp()}));
 await no(setDoc(target,{...draft,type:'clp'}));
});
test('discovery filters and publisher isolation',async()=>{
 await ok(getDocs(query(collection(db('s'),'opportunities'),where('status','==','published'))));
 await no(getDocs(collection(db('s'),'opportunities')));await no(read('s','opportunities/draft'));await ok(read('ip','opportunities/draft'));
 await no(edit('ip','opportunities/draft',{status:'published',updatedAt:serverTimestamp()}));
});
test('application drafts private; submission and decisions remain server-only',async()=>{
 const draft={id:'s_pub',studentID:'s',opportunityID:'pub',motivation:'Interested',relevantExperience:'',status:'draft',createdAt:serverTimestamp(),updatedAt:serverTimestamp()};
 await ok(setDoc(doc(db('s'),'applications/s_pub'),draft));
 await ok(edit('s','applications/s_pub',{motivation:'Updated',updatedAt:serverTimestamp()}));
 await no(edit('s','applications/s_pub',{status:'accepted',updatedAt:serverTimestamp()}));
 await no(read('ip','applications/draft'));await no(read('other','applications/a'));await ok(read('ip','applications/a'));
 await ok(getDocs(query(collection(db('s'),'applications'),where('studentID','==','s'))));
 await ok(getDocs(query(collection(db('ip'),'applications'),where('opportunityID','==','pub'),where('status','in',['submitted','reviewing','shortlisted','offered','accepted','rejected','declined','withdrawn']))));
 await no(read('s','applicationReviews/r'));await ok(read('ip','applicationReviews/r'));await ok(read('s','applicationEvents/e'));
});
test('project workspace separates team milestones from individual submission feedback', async()=>{
 const updates=uid=>getDocs(query(collection(db(uid),'progressSubmissions'),
  where('projectID','==','p'),where('studentID','==','s')));
 const reviews=uid=>getDocs(query(collection(db(uid),'submissionReviews'),where('submissionID','==','sub')));
 for(const uid of ['s','t']) {
  assert.equal((await ok(updates(uid))).size,1);
  assert.equal((await ok(reviews(uid))).size,1);
 }
 for(const uid of ['other','ip']) {
  await no(updates(uid));
  await no(reviews(uid));
 }
 await ok(getDocs(query(collection(db('ip'),'milestones'),where('projectID','==','p'))));
});
test('submission feedback reads and server-only review writes',async()=>{
 await ok(read('s','submissionReviews/r'));await no(read('other','submissionReviews/r'));await ok(read('t','submissionReviews/r'));
 const history=uid=>getDocs(query(collection(db(uid),'progressSubmissions'),where('projectID','==','p'),where('studentID','==','s'),where('milestoneID','==','m')));
 const reviews=uid=>getDocs(query(collection(db(uid),'submissionReviews'),where('submissionID','==','sub')));
 assert.equal((await ok(history('s'))).size,1);
 assert.equal((await ok(reviews('s'))).size,1);
 await no(history('other'));
 await no(reviews('other'));
 await no(setDoc(doc(db('t'),'submissionReviews/new'),{submissionID:'sub',decision:'approved'}));
 await no(setDoc(doc(db('s'),'progressSubmissions/new'),{projectID:'p',studentID:'s'}));
});
test('saved, notifications, recommendations, awards and templates',async()=>{
 await ok(setDoc(doc(db('s'),'users/s/savedOpportunities/pub'),{id:'pub',studentID:'s',opportunityID:'pub',createdAt:serverTimestamp()}));
 await no(setDoc(doc(db('s'),'users/other/savedOpportunities/pub'),{id:'pub'}));
 await ok(edit('s','users/s/notifications/n',{readAt:serverTimestamp()}));await no(edit('s','users/s/notifications/n',{title:'forged'}));
 await ok(edit('s','users/s/recommendations/r',{dismissedAt:serverTimestamp()}));await ok(read('s','users/s/achievements/a'));
 await no(setDoc(doc(db('s'),'users/s/achievements/forged'),{studentID:'s'}));await no(read('other','users/s/achievements/a'));
 await ok(read('s','journeyTemplates/public'));await no(read('s','journeyTemplates/draft'));
});
test('CV storage is private, PDF-only, bounded and immutable',async()=>{
 const file=new TextEncoder().encode('%PDF-1.7 test fixture');
 const own=ref(env.authenticatedContext('s').storage(),'cvs/s/v1');
 await ok(uploadBytes(own,file,{contentType:'application/pdf'}));await ok(getBytes(own));
 await no(uploadBytes(own,file,{contentType:'application/pdf'}));await no(deleteObject(own));await no(updateMetadata(own,{contentType:'text/html'}));
 await no(getBytes(ref(env.authenticatedContext('other').storage(),'cvs/s/v1')));
 await no(uploadBytes(ref(env.authenticatedContext('s').storage(),'cvs/other/v2'),file,{contentType:'application/pdf'}));
 await no(uploadBytes(ref(env.authenticatedContext('s').storage(),'cvs/s/html'),file,{contentType:'text/html'}));
 await no(uploadBytes(ref(env.authenticatedContext('s').storage(),'cvs/s/large'),new Uint8Array(10*1024*1024+1),{contentType:'application/pdf'}));
 await no(uploadBytes(ref(env.authenticatedContext('blocked').storage(),'cvs/blocked/v1'),file,{contentType:'application/pdf'}));
 await no(getBytes(ref(env.unauthenticatedContext().storage(),'cvs/s/v1')));
});

test('withdrawal requires an eligible owned application and its atomic event',async()=>{
 const withdraw=async(uid,id,patch={})=>{
  const client=db(uid);
  const batch=writeBatch(client);
  batch.update(doc(client,'applications/'+id),{status:'withdrawn',updatedAt:serverTimestamp(),...patch});
  batch.set(doc(client,'applicationEvents/'+id+'_withdrawn'),{
   id:id+'_withdrawn',applicationID:id,actorID:uid,status:'withdrawn',
   studentVisibleMessage:'You withdrew this application.',createdAt:serverTimestamp()
  });
  return batch.commit();
 };
 for(const status of ['submitted','reviewing','shortlisted','offered','accepted','rejected','declined','withdrawn','draft']){
  await seed({['applications/withdraw-'+status]:{
   id:'withdraw-'+status,studentID:'s',opportunityID:'pub',status,motivation:'Original',updatedAt:stamp
  }});
 }
 await no(edit('s','applications/withdraw-submitted',{status:'withdrawn',updatedAt:serverTimestamp()}));
 await no(setDoc(doc(db('s'),'applicationEvents/withdraw-submitted_withdrawn'),{
  id:'withdraw-submitted_withdrawn',applicationID:'withdraw-submitted',actorID:'s',status:'withdrawn',
  studentVisibleMessage:'You withdrew this application.',createdAt:serverTimestamp()
 }));
 await no(withdraw('other','withdraw-submitted'));
 await no(withdraw('blocked','withdraw-submitted'));
 await no(withdraw('ip','withdraw-submitted'));
 await no(withdraw('s','withdraw-submitted',{motivation:'Changed during withdrawal'}));
 for(const status of ['offered','accepted','rejected','declined','withdrawn','draft']) await no(withdraw('s','withdraw-'+status));
 for(const status of ['submitted','reviewing','shortlisted']) await ok(withdraw('s','withdraw-'+status));
 await no(withdraw('s','withdraw-submitted'));
 await no(edit('s','applicationEvents/withdraw-submitted_withdrawn',{studentVisibleMessage:'Changed'}));
 await no(deleteDoc(doc(db('s'),'applicationEvents/withdraw-submitted_withdrawn')));
 const saved=await ok(read('s','applications/withdraw-submitted'));
 assert.equal(saved.data().status,'withdrawn');
 assert.equal(saved.data().motivation,'Original');
});

test('first draft transaction can read absence and then save only for its owner',async()=>{
 const client=db('s');
 const reference=doc(client,'applications/s_transaction-listing');
 await seed({'opportunities/transaction-listing':{status:'published',publisherID:'ip'}});
 await ok(runTransaction(client,async transaction=>{
  const current=await transaction.get(reference);
  assert.equal(current.exists(),false);
  transaction.set(reference,{
   id:'s_transaction-listing',studentID:'s',opportunityID:'transaction-listing',
   motivation:'First draft',relevantExperience:'',status:'draft',
   createdAt:serverTimestamp(),updatedAt:serverTimestamp()
  });
 }));
 await ok(runTransaction(client,async transaction=>{
  const current=await transaction.get(reference);
  assert.equal(current.data().status,'draft');
  transaction.update(reference,{motivation:'Saved again',updatedAt:serverTimestamp()});
 }));
 await no(read('other','applications/s_transaction-listing'));
 await no(edit('other','applications/s_transaction-listing',{motivation:'Overwrite',updatedAt:serverTimestamp()}));
 await no(edit('s','applications/s_transaction-listing',{status:'submitted',updatedAt:serverTimestamp()}));
});

test('application permission deployment preserves assigned supervisor display access',async()=>{
 await seed({'projects/p/studentDisplay/s':{displayName:'Test student'}});
 await ok(read('t','projects/p/studentDisplay/s'));
 await ok(read('s','projects/p/studentDisplay/s'));
 await ok(read('other','projects/p/studentDisplay/s'));
 await ok(read('c','projects/p/studentDisplay/s'));
 await no(read('blocked','projects/p/studentDisplay/s'));
 await ok(read('ip','projects/p/studentDisplay/s'));
 await no(getDocs(collection(db('t'),'projects/p/studentDisplay')));
 await no(edit('t','projects/p/studentDisplay/s',{displayName:'Changed'}));
});

const submissionUID='submitter';
const submissionCV={id:'cv-1',storagePath:'cvs/submitter/cv-1',fileName:'cv.pdf',
 contentType:'application/pdf',byteCount:100,uploadedBy:submissionUID,uploadedAt:stamp,
 downloadURL:'https://res.cloudinary.com/hkzrvbvf/raw/upload/v1/cvs/submitter/cv-1.pdf'};
const submissionSnapshot={displayName:'Test applicant',programme:'Computing',skills:['technology'],cv:submissionCV};
async function submissionFixture(opportunity='submit-op',listing={}) {
 await seed({
  ['users/'+submissionUID]:{id:submissionUID,status:'active',roles:['student'],displayName:'Test applicant'},
  ['studentProfiles/'+submissionUID]:{id:submissionUID,programme:'Computing',skills:['technology'],cv:submissionCV},
  ['opportunities/'+opportunity]:{id:opportunity,publisherID:'ip',status:'published',cvRequired:false,...listing}
 });
}
function submissionFields(opportunity='submit-op',patch={}) {
 const id=submissionUID+'_'+opportunity;
 return {id,studentID:submissionUID,opportunityID:opportunity,snapshot:submissionSnapshot,
  motivation:'I would like to apply.',relevantExperience:'',status:'submitted',eligibilityConfirmed:true,
  consentedAt:serverTimestamp(),submittedAt:serverTimestamp(),
  createdAt:serverTimestamp(),updatedAt:serverTimestamp(),...patch};
}
async function sendApplication({opportunity='submit-op',uid=submissionUID,patch={},eventPatch={},withEvent=true,fromDraft=false}={}) {
 const client=db(uid), batch=writeBatch(client), fields=submissionFields(opportunity,patch);
 const id=submissionUID+'_'+opportunity;
 if(fromDraft) {
  for(const key of ['createdAt','id','opportunityID','studentID']) delete fields[key];
  batch.update(doc(client,'applications/'+id),fields);
 } else {
  batch.set(doc(client,'applications/'+id),fields);
 }
 if(withEvent) batch.set(doc(client,'applicationEvents/'+id+'_submitted'),{
  id:id+'_submitted',applicationID:id,actorID:uid,status:'submitted',
  studentVisibleMessage:'You submitted this application.',createdAt:serverTimestamp(),...eventPatch
 });
 return batch.commit();
}
test('submission rejects missing CV, consent, invalid content and forged profile snapshots',async()=>{
 await submissionFixture();
 for(const patch of [
  {snapshot:{...submissionSnapshot,cv:null}},
  {snapshot:{...submissionSnapshot,displayName:'Someone else'}},
  {snapshot:{...submissionSnapshot,programme:'Other'}},
  {snapshot:{...submissionSnapshot,skills:['teamwork']}},
  {snapshot:{...submissionSnapshot,cv:{...submissionCV,id:'different'}}},
  {snapshot:{...submissionSnapshot,privateField:'extra'}},
  {eligibilityConfirmed:false},{eligibilityConfirmed:null},
  {consentedAt:null},{consentedAt:stamp},{submittedAt:stamp},
  {motivation:'   '},{motivation:Array(251).fill('word').join(' ')},
  {motivation:'a'.repeat(10001)},{relevantExperience:'a'.repeat(10001)},
  {studentID:'other'},{id:'arbitrary-id'},{status:'accepted'},
  {publisherDecision:'offered'}
 ]) await no(sendApplication({patch}));
 await no(sendApplication({uid:'other'}));
 await no(sendApplication({uid:'blocked'}));
 await no(sendApplication({uid:'ip'}));
});
test('submission requires an atomic matching immutable event',async()=>{
 await submissionFixture('atomic-submit');
 await no(sendApplication({opportunity:'atomic-submit',withEvent:false}));
 for(const eventPatch of [{actorID:'other'},{status:'accepted'},{studentVisibleMessage:'Forged message'},{createdAt:stamp}]) {
  await no(sendApplication({opportunity:'atomic-submit',eventPatch}));
 }
 const id=submissionUID+'_atomic-submit';
 await no(setDoc(doc(db(submissionUID),'applicationEvents/'+id+'_submitted'),{
  id:id+'_submitted',applicationID:id,actorID:submissionUID,status:'submitted',
  studentVisibleMessage:'You submitted this application.',createdAt:serverTimestamp()
 }));
 await ok(sendApplication({opportunity:'atomic-submit'}));
 const record=await ok(read(submissionUID,'applications/'+id));
 assert.equal(record.data().status,'submitted');
 assert.deepEqual(record.data().snapshot,submissionSnapshot);
 await no(sendApplication({opportunity:'atomic-submit'}));
 await no(edit(submissionUID,'applicationEvents/'+id+'_submitted',{studentVisibleMessage:'Changed'}));
 await no(deleteDoc(doc(db(submissionUID),'applicationEvents/'+id+'_submitted')));
 await no(edit(submissionUID,'applications/'+id,{snapshot:{...submissionSnapshot,programme:'Changed'}}));
});
test('submission enforces current publication and server-side deadline',async()=>{
 for(const [id,listing] of [
  ['closed-submit',{status:'closed'}],['draft-submit',{status:'draft'}],
  ['expired-submit',{applicationDeadline:Timestamp.fromMillis(1)}]
 ]) {
  await submissionFixture(id,listing);
  await no(sendApplication({opportunity:id}));
 }
 await submissionFixture('future-submit',{applicationDeadline:Timestamp.fromMillis(Date.now()+3600000)});
 await ok(sendApplication({opportunity:'future-submit'}));
});
test('draft submission preserves identity and creation date and captures current profile CV',async()=>{
 const opportunity='draft-submit-valid',id=submissionUID+'_'+opportunity;
 await submissionFixture(opportunity);
 await seed({['applications/'+id]:{
  id,studentID:submissionUID,opportunityID:opportunity,motivation:'Draft',
  relevantExperience:'',status:'draft',createdAt:new Timestamp(1700000000,123456000),updatedAt:stamp
 }});
 const original=(await ok(read(submissionUID,'applications/'+id))).data();
 await no(sendApplication({opportunity,patch:{createdAt:Timestamp.fromDate(original.createdAt.toDate())}}));
 await ok(sendApplication({opportunity,fromDraft:true}));
 const submitted=(await ok(read(submissionUID,'applications/'+id))).data();
 assert.ok(submitted.createdAt.isEqual(original.createdAt));
 await ok(read('ip','applications/'+id));
 await no(read('t','applications/'+id));
 await no(read('other','applications/'+id));
 await no(read('ip','studentProfiles/'+submissionUID));
 const oldSnapshot=(await read(submissionUID,'applications/'+id)).data().snapshot;
 await seed({['studentProfiles/'+submissionUID]:{
  id:submissionUID,programme:'New programme',skills:[],cv:null
 }});
 assert.deepEqual((await read('ip','applications/'+id)).data().snapshot,oldSnapshot);
});
test('submission preserves saved CV timestamp precision instead of a Date round trip',async()=>{
 const opportunity='precise-cv-submit';
 await submissionFixture(opportunity);
 const preciseCV={...submissionCV,uploadedAt:new Timestamp(1700000000,123456789)};
 await seed({['studentProfiles/'+submissionUID]:{
  id:submissionUID,programme:'Computing',skills:['technology'],cv:preciseCV
 }});
 const roundedCV={...preciseCV,uploadedAt:Timestamp.fromDate(preciseCV.uploadedAt.toDate())};
 await no(sendApplication({opportunity,patch:{snapshot:{...submissionSnapshot,cv:roundedCV}}}));
 const saved=(await read(submissionUID,'studentProfiles/'+submissionUID)).data().cv;
 await ok(sendApplication({opportunity,patch:{snapshot:{...submissionSnapshot,cv:saved}}}));
 const submitted=(await read(submissionUID,'applications/'+submissionUID+'_'+opportunity)).data();
 assert.ok(submitted.snapshot.cv.uploadedAt.isEqual(saved.uploadedAt));
});
test('submission accepts exactly 250 words and rejects a stale profile snapshot',async()=>{
 await submissionFixture('word-limit-submit');
 await ok(sendApplication({opportunity:'word-limit-submit',
  patch:{motivation:Array(250).fill('word').join('\n')}}));
 await submissionFixture('stale-submit');
 await seed({['studentProfiles/'+submissionUID]:{id:submissionUID,programme:'Changed',skills:[],cv:null}});
 await no(sendApplication({opportunity:'stale-submit'}));
});

test('an active project blocks new and resumed applications until it ends',async()=>{
 const client=db(submissionUID), opportunity='paused', id=submissionUID+'_'+opportunity;
 await submissionFixture(opportunity);
 await submissionFixture('fresh');
 const target=doc(client,'applications/'+id);
 const draft={id,studentID:submissionUID,opportunityID:opportunity,motivation:'Draft',relevantExperience:'',
  status:'draft',createdAt:serverTimestamp(),updatedAt:serverTimestamp()};
 await ok(setDoc(target,draft));
 await seed({'activePlacements/submitter':{projectID:'existing'},
  'projects/existing':{studentIDs:[submissionUID],status:'active'}});
 await no(setDoc(doc(client,'applications/submitter_fresh'),{...draft,id:'submitter_fresh',opportunityID:'fresh'}));
 await no(updateDoc(target,{motivation:'Edit',updatedAt:serverTimestamp()}));
 await no(sendApplication({opportunity:'fresh'}));
 await no(sendApplication({opportunity,patch:{createdAt:(await getDoc(target)).data().createdAt}}));
 await ok(getDoc(target));
 await seed({'projects/existing':{studentIDs:[submissionUID],status:'cancelled'}});
 await ok(updateDoc(target,{motivation:'Edit',updatedAt:serverTimestamp()}));
 await ok(sendApplication({opportunity:'fresh'}));
});

test('legacy supervisor opportunities cannot receive new applications or drafts',async()=>{
 const opportunity='legacy-supervisor';
 await submissionFixture(opportunity,{publisherID:'t'});
 await no(sendApplication({opportunity}));
 const id=submissionUID+'_'+opportunity;
 await no(setDoc(doc(db(submissionUID),'applications',id),{id,opportunityID:opportunity,studentID:submissionUID,
  motivation:'Draft',relevantExperience:'',status:'draft',createdAt:serverTimestamp(),updatedAt:serverTimestamp()}));
});

test('Launch proposals submit atomically and only the assigned supervisor can decide on the current revision', async()=>{
 await seed({
  'projects/launch-project':{studentIDs:['s','other'],supervisorIDs:['t'],industryPartnerIDs:['ip'],cohortID:'cohort1',status:'active'},
  'milestones/launch-test':{projectID:'launch-project',studentID:'s',stage:'launch',status:'inProgress',reviewerID:''},
  'milestones/other-orbit':{projectID:'launch-project',studentID:'other',stage:'orbit',status:'approved'},
  'milestones/different-project':{projectID:'different',studentID:'s',stage:'orbit',status:'approved'},
  'milestones/other-launch':{projectID:'launch-project',studentID:'other',stage:'launch',status:'approved',reviewerID:''},
  ...Object.fromEntries(['orbit','firstContact','checkpoint','alignment','finalOrbit','landing'].map(stage=>['milestones/'+stage,
   {projectID:'launch-project',studentID:'s',stage,status:'upcoming',reviewerID:''}]))
 });
 const milestone='milestones/launch-test';
 const submit=(uid,id,version,previous,includePDF=true,assetPatch={})=>{
  const client=db(uid), batch=writeBatch(client);
  batch.update(doc(client,milestone),{status:'pendingReview',currentSubmissionID:id,currentVersion:version});
  batch.set(doc(client,'progressSubmissions/'+id),{id,projectID:'launch-project',milestoneID:'launch-test',
   studentID:'s',version,...(previous?{previousSubmissionID:previous}:{}),
   completedWork:'',nextAction:'',individualContribution:'',images:[],createdAt:serverTimestamp(),submittedAt:serverTimestamp(),
   evidence:[{id,storagePath:'launchProposalPDFs/'+id,fileName:'Proposal.pdf',contentType:'application/pdf',byteCount:4,uploadedBy:'s',uploadedAt:stamp}]});
  if(includePDF) batch.set(doc(client,'launchProposalPDFs/'+id),{encryptedURL:"https://res.cloudinary.com/test/raw/upload/v123/launch-proposals/"+id+".json",key:Bytes.fromUint8Array(new Uint8Array(32)),...assetPatch});
  return batch.commit();
 };
 const reflect=(stage,id,prior={firstContact:'orbit',checkpoint:'firstContact',alignment:'checkpoint'}[stage],evidence=false)=>{
  const client=db('s'), batch=writeBatch(client);
  batch.update(doc(client,'milestones/'+stage),{status:'pendingReview',currentSubmissionID:id,currentVersion:1});
  batch.set(doc(client,'progressSubmissions/'+id),{id,projectID:'launch-project',milestoneID:stage,
   studentID:'s',version:1,launchMilestoneID:'launch-test',...(prior?{prerequisiteMilestoneID:prior}:{}),
   completedWork:'Built the first screen.',nextAction:'Test the screen.',individualContribution:'Designed the UI.',
   images:[],createdAt:serverTimestamp(),submittedAt:serverTimestamp(),
   evidence:evidence?[{id,storagePath:'launchProposalPDFs/'+id,fileName:'Evidence.pdf',contentType:'application/pdf',
    byteCount:4,uploadedBy:'s',uploadedAt:stamp}]:[]});
  if(evidence) batch.set(doc(client,'launchProposalPDFs/'+id),{encryptedURL:'https://res.cloudinary.com/test/raw/upload/v123/launch-proposals/'+id+'.json',
   key:Bytes.fromUint8Array(new Uint8Array(32))});
  return batch.commit();
 };
 const deliver=(stage,id,prerequisite,includePDF=true)=>{
  const client=db('s'), batch=writeBatch(client);
  batch.update(doc(client,'milestones/'+stage),{status:'pendingReview',currentSubmissionID:id,currentVersion:1});
  batch.set(doc(client,'progressSubmissions/'+id),{id,projectID:'launch-project',milestoneID:stage,
   studentID:'s',version:1,launchMilestoneID:'launch-test',prerequisiteMilestoneID:prerequisite,completedWork:'',nextAction:'',individualContribution:'',
   images:[],createdAt:serverTimestamp(),submittedAt:serverTimestamp(),
   evidence:[{id,storagePath:'launchProposalPDFs/'+id,fileName:'Deliverable.pdf',contentType:'application/pdf',
    byteCount:4,uploadedBy:'s',uploadedAt:stamp}]});
  if(includePDF) batch.set(doc(client,'launchProposalPDFs/'+id),{
   encryptedURL:'https://res.cloudinary.com/test/raw/upload/v123/launch-proposals/'+id+'.json',
   key:Bytes.fromUint8Array(new Uint8Array(32))});
  return batch.commit();
 };
 const decide=(uid,id,decision,feedback='',target=milestone,verifiedSkills=[])=>{
  const client=db(uid), batch=writeBatch(client);
  batch.update(doc(client,target),{status:decision,...(decision==='approved'?{approvedAt:serverTimestamp()}: {})});
  batch.set(doc(client,'submissionReviews/'+id),{id,submissionID:id,reviewerID:uid,decision,feedback,requestedChanges:[],verifiedSkills,createdAt:serverTimestamp()});
  return batch.commit();
 };
 await no(submit('other','launch-r1',1));
 await no(submit('s','launch-r1',1,null,false));
 await no(submit('s','launch-r1',1,null,true,{encryptedURL:'https://example.test/proposal.pdf'}));
 await no(submit('s','launch-r1',1,null,true,{key:Bytes.fromUint8Array(new Uint8Array(16))}));
 await no(reflect('orbit','reflection-r1','other-launch'));
 await no(reflect('firstContact','reflection-r2','orbit',true));
 await no(reflect('firstContact','reflection-r2','other-orbit',true));
 await no(reflect('firstContact','reflection-r2','different-project',true));
 await no(reflect('checkpoint','reflection-r3','firstContact',true));
 await no(reflect('orbit','reflection-r1'));
 await ok(submit('s','launch-r1',1));
 await no(submit('s','launch-r2',2,null));
 await ok(read('s','launchProposalPDFs/launch-r1'));
 await ok(read('t','launchProposalPDFs/launch-r1'));
 await no(read('other','launchProposalPDFs/launch-r1'));
 await ok(read('ip','launchProposalPDFs/launch-r1'));
 await no(decide('s','launch-r1','approved'));
 await no(decide('ip','launch-r1','approved'));
 await no(decide('t','launch-r1','changesRequested'));
 await ok(decide('t','launch-r1','changesRequested','Clarify the project scope.'));
 await no(submit('s','launch-r2',3,'launch-r1'));
 await ok(submit('s','launch-r2',2,'launch-r1'));
 await no(decide('t','launch-r1','approved'));
 await no(decide('t','launch-r2','approved','',milestone,['unknown']));
 await no(decide('t','launch-r2','approved','',milestone,['teamwork','teamwork']));
 await no(decide('t','launch-r2','changesRequested','Add evidence',milestone,['technology']));
 const selectedSkills = ['teamwork','technology'];
 await ok(decide('t','launch-r2','approved','',milestone,selectedSkills));
 assert.deepEqual((await ok(read('s','submissionReviews/launch-r2'))).data().verifiedSkills,selectedSkills);
 assert.equal((await ok(read('s',milestone))).data().status,'approved');
 await no(reflect('orbit','reflection-r1'));
 await seed({'partnerProjectDecisions/launch-r2':{kind:'proposalApproval',submissionID:'launch-r2',milestoneID:'launch-test',projectID:'launch-project',studentID:'s'}});
 await ok(reflect('orbit','reflection-r1'));
 await no(read('ip','progressSubmissions/reflection-r1'));
 await no(decide('ip','reflection-r1','approved','','milestones/orbit'));
 await no(reflect('firstContact','reflection-r2'));
 await ok(reflect('firstContact','reflection-r2','orbit',true));
 await ok(decide('t','reflection-r1','approved','','milestones/orbit'));
 await no(reflect('checkpoint','reflection-r3'));
 await ok(reflect('checkpoint','reflection-r3','firstContact',true));
 await no(deliver('finalOrbit','thesis-r1','alignment'));
 await ok(reflect('alignment','reflection-r4'));
 await no(deliver('finalOrbit','thesis-r1','orbit'));
 await no(deliver('landing','demo-r1','finalOrbit'));
 await no(deliver('finalOrbit','thesis-r1','alignment',false));
 await ok(deliver('finalOrbit','thesis-r1','alignment'));
 await ok(decide('t','reflection-r4','approved','','milestones/alignment'));
 await no(decide('s','thesis-r1','approved','','milestones/finalOrbit'));
 await ok(deliver('landing','demo-r1','finalOrbit'));
 await ok(decide('t','thesis-r1','changesRequested','Add a conclusion.','milestones/finalOrbit'));
 await ok(read('t','launchProposalPDFs/demo-r1'));
 await ok(read('ip','launchProposalPDFs/demo-r1'));
 await no(read('ip','launchProposalPDFs/thesis-r1'));
 await ok(decide('t','demo-r1','approved','','milestones/landing'));

 await no(submit('s','launch-r3',3,'launch-r2'));
});

test('milestone submissions and reviews create atomic notifications only for valid project participants',async()=>{
 await seed({
  'users/t2':{id:'t2',status:'active',roles:['supervisor']},
  'supervisorParticipations/t2_cohort1':{id:'t2_cohort1',supervisorID:'t2',cohortID:'cohort1',status:'active'},
  'projects/notif-proj':{id:'notif-proj',title:'Smart Campus',studentIDs:['s'],supervisorIDs:['t','t2'],industryPartnerIDs:['ip'],cohortID:'cohort1',status:'active'},
  'milestones/notif-launch':{id:'notif-launch',projectID:'notif-proj',studentID:'s',stage:'launch',status:'inProgress',reviewerID:''}
 });
 const submitWithNotif=async(uid,sid,version,recipient='t',notePatch={})=>{
  const client=db(uid), batch=writeBatch(client);
  batch.update(doc(client,'milestones/notif-launch'),{status:'pendingReview',currentSubmissionID:sid,currentVersion:version});
  batch.set(doc(client,'progressSubmissions/'+sid),{id:sid,projectID:'notif-proj',milestoneID:'notif-launch',
   studentID:'s',version,...(version > 1 ? {previousSubmissionID:'n-sub-1'} : {}),
   completedWork:'',nextAction:'',individualContribution:'',images:[],createdAt:serverTimestamp(),submittedAt:serverTimestamp(),
   evidence:[{id:sid,storagePath:'launchProposalPDFs/'+sid,fileName:'Proposal.pdf',contentType:'application/pdf',byteCount:4,uploadedBy:'s',uploadedAt:stamp}]});
  batch.set(doc(client,'launchProposalPDFs/'+sid),{encryptedURL:'https://res.cloudinary.com/test/raw/upload/v123/launch-proposals/'+sid+'.json',key:Bytes.fromUint8Array(new Uint8Array(32))});
  batch.set(doc(client,'users/'+recipient+'/notifications/'+sid+'_submitted'),{
   id:sid+'_submitted',recipientID:recipient,title:'New submission to review',
   message:'A student submitted Project Proposal for Smart Campus.',destination:'submission',
   recordID:'notif-launch',createdAt:serverTimestamp(),readAt:null,...notePatch
  });
  batch.set(doc(client,'users/t2/notifications/'+sid+'_submitted'),{
   id:sid+'_submitted',recipientID:'t2',title:'New submission to review',
   message:'A student submitted Project Proposal for Smart Campus.',destination:'submission',
   recordID:'notif-launch',createdAt:serverTimestamp(),readAt:null
  });
  return batch.commit();
 };
 const reviewWithNotif=async(uid,sid,decision,feedback,recipient='s',notePatch={})=>{
  const client=db(uid), batch=writeBatch(client);
  batch.update(doc(client,'milestones/notif-launch'),{status:decision,...(decision==='approved'?{approvedAt:serverTimestamp()}:{})});
  batch.set(doc(client,'submissionReviews/'+sid),{id:sid,submissionID:sid,reviewerID:uid,decision,feedback,requestedChanges:[],verifiedSkills:[],createdAt:serverTimestamp()});
  batch.set(doc(client,'users/'+recipient+'/notifications/'+sid+'_reviewed'),{
   id:sid+'_reviewed',recipientID:recipient,
   title:decision==='approved'?'Milestone approved':'Revision requested',
   message:decision==='approved'
    ?'Your Project Proposal submission for Smart Campus was approved.'
    :'Your supervisor requested changes on Project Proposal for Smart Campus.',
   destination:'submission',recordID:'notif-launch',createdAt:serverTimestamp(),readAt:null,...notePatch
  });
  return batch.commit();
 };
 await no(submitWithNotif('s','n-sub-bad-recip',1,'other'));
 await no(submitWithNotif('s','n-sub-bad-msg',1,'t',{message:'Forged text'}));
 await no(setDoc(doc(db('s'),'users/t/notifications/standalone_submitted'),{
  id:'standalone_submitted',recipientID:'t',title:'New submission to review',
  message:'A student submitted Project Proposal for Smart Campus.',destination:'submission',
  recordID:'notif-launch',createdAt:serverTimestamp(),readAt:null
 }));
 await ok(submitWithNotif('s','n-sub-1',1));
 const supNote=(await ok(read('t','users/t/notifications/n-sub-1_submitted'))).data();
 const secondSupNote=(await ok(read('t2','users/t2/notifications/n-sub-1_submitted'))).data();
 assert.equal(supNote.destination,'submission');
 assert.equal(supNote.recordID,'notif-launch');
 assert.equal(secondSupNote.recordID,'notif-launch');
 await no(reviewWithNotif('t','n-sub-1','changesRequested','Add timeline.','other'));
 await no(reviewWithNotif('t','n-sub-1','changesRequested','Add timeline.','s',{title:'Forged'}));
 await ok(reviewWithNotif('t','n-sub-1','changesRequested','Add timeline.'));
 const revNote=(await ok(read('s','users/s/notifications/n-sub-1_reviewed'))).data();
 assert.equal(revNote.title,'Revision requested');
 await ok(submitWithNotif('s','n-sub-2',2));
 await ok(reviewWithNotif('t','n-sub-2','approved','Great work.'));
 const okNote=(await ok(read('s','users/s/notifications/n-sub-2_reviewed'))).data();
 assert.equal(okNote.title,'Milestone approved');
});

test('coordinator supervisor assignment creates atomic supervisor and student notifications',async()=>{
 await seed({
  'users/t':{id:'t',status:'active',roles:['supervisor']},
  'supervisorParticipations/t_cohort1':{id:'t_cohort1',supervisorID:'t',cohortID:'cohort1',status:'active'},
  'coordinatorAccess/c':{id:'c',cohortIDs:['cohort1']},
  'projects/assign-proj':{id:'assign-proj',title:'Transit App',studentIDs:['s','other'],supervisorIDs:[],industryPartnerIDs:['ip'],coordinatorIDs:[],cohortID:'cohort1',status:'active',createdAt:stamp}
 });
 const assign=async(actor,opID,recipientTargets=true,notePatch={})=>{
  const client=db(actor), batch=writeBatch(client);
  batch.update(doc(client,'projects/assign-proj'),{supervisorIDs:['t'],supervisorAssignmentOperationID:opID,updatedAt:serverTimestamp()});
  batch.set(doc(client,'projectSupervisorAssignmentOperations/assign-proj/actions/'+opID),{
   id:opID,projectID:'assign-proj',supervisorID:'t',action:'add',actorID:actor,cohortID:'cohort1',createdAt:serverTimestamp()
  });
  if(recipientTargets) {
   batch.set(doc(client,'users/t/notifications/'+opID+'_supervisor'),{
    id:opID+'_supervisor',recipientID:'t',title:'Assigned to project',
    message:'You were assigned to supervise Transit App.',destination:'project',
    recordID:'assign-proj',createdAt:serverTimestamp(),readAt:null,...notePatch
   });
   batch.set(doc(client,'users/s/notifications/'+opID+'_student'),{
    id:opID+'_student',recipientID:'s',title:'Supervisor assigned',
    message:'An academic supervisor was assigned to Transit App.',destination:'project',
    recordID:'assign-proj',createdAt:serverTimestamp(),readAt:null
   });
   batch.set(doc(client,'users/other/notifications/'+opID+'_student'),{
    id:opID+'_student',recipientID:'other',title:'Supervisor assigned',
    message:'An academic supervisor was assigned to Transit App.',destination:'project',
    recordID:'assign-proj',createdAt:serverTimestamp(),readAt:null
   });
  }
  return batch.commit();
 };
 await no(assign('s','op-unauth'));
 await no(assign('c','op-forged',true,{recipientID:'other'}));
 await no(assign('c','op-badmsg',true,{message:'Forged supervisor text'}));
 await ok(assign('c','op-valid'));
 const supAssign=(await ok(read('t','users/t/notifications/op-valid_supervisor'))).data();
 const stuAssign=(await ok(read('s','users/s/notifications/op-valid_student'))).data();
 const otherAssign=(await ok(read('other','users/other/notifications/op-valid_student'))).data();
 assert.equal(supAssign.destination,'project');
 assert.equal(stuAssign.destination,'project');
 assert.equal(otherAssign.destination,'project');
});

test('closing a published opportunity creates atomic notifications only for active applicants',async()=>{
 await seed({
  'users/ip2':{id:'ip2',status:'active',roles:['industryPartner']},
  'users/sDraft':{id:'sDraft',status:'active',roles:['student']},
  'users/sWithdrawn':{id:'sWithdrawn',status:'active',roles:['student']},
  'users/sRejected':{id:'sRejected',status:'active',roles:['student']},
  'users/sAccepted':{id:'sAccepted',status:'active',roles:['student']},
  'users/sDeclined':{id:'sDeclined',status:'active',roles:['student']},
  'users/sReviewing':{id:'sReviewing',status:'active',roles:['student']},
  'users/sShortlisted':{id:'sShortlisted',status:'active',roles:['student']},
  'users/sOffered':{id:'sOffered',status:'active',roles:['student']},
  'opportunities/close-opp':{id:'close-opp',publisherID:'ip',title:'AI Placement',status:'published',createdAt:stamp,updatedAt:stamp},
  'opportunities/already-closed-opp':{id:'already-closed-opp',publisherID:'ip',title:'Old Placement',status:'closed',createdAt:stamp,updatedAt:stamp},
  'applications/s_close-opp':{id:'s_close-opp',studentID:'s',opportunityID:'close-opp',status:'submitted'},
  'applications/sReviewing_close-opp':{id:'sReviewing_close-opp',studentID:'sReviewing',opportunityID:'close-opp',status:'reviewing'},
  'applications/sShortlisted_close-opp':{id:'sShortlisted_close-opp',studentID:'sShortlisted',opportunityID:'close-opp',status:'shortlisted'},
  'applications/sOffered_close-opp':{id:'sOffered_close-opp',studentID:'sOffered',opportunityID:'close-opp',status:'offered'},
  'applications/sDraft_close-opp':{id:'sDraft_close-opp',studentID:'sDraft',opportunityID:'close-opp',status:'draft'},
  'applications/sWithdrawn_close-opp':{id:'sWithdrawn_close-opp',studentID:'sWithdrawn',opportunityID:'close-opp',status:'withdrawn'},
  'applications/sRejected_close-opp':{id:'sRejected_close-opp',studentID:'sRejected',opportunityID:'close-opp',status:'rejected'},
  'applications/sAccepted_close-opp':{id:'sAccepted_close-opp',studentID:'sAccepted',opportunityID:'close-opp',status:'accepted'},
  'applications/sDeclined_close-opp':{id:'sDeclined_close-opp',studentID:'sDeclined',opportunityID:'close-opp',status:'declined'},
  'applications/s_already-closed-opp':{id:'s_already-closed-opp',studentID:'s',opportunityID:'already-closed-opp',status:'submitted'}
 });
 const closedNote=(appID,recipient,oppTitle='AI Placement',patch={})=>({
  id:appID+'_closed',recipientID:recipient,title:'Opportunity closed',
  message:'Applications for '+oppTitle+' have closed. Your existing application remains under consideration.',
  destination:'application',recordID:appID,createdAt:serverTimestamp(),readAt:null,...patch
 });
 const closeWithNotifs=async(actor,oppID,targets,oppTitle='AI Placement',patch={})=>{
  const client=db(actor), batch=writeBatch(client);
  batch.update(doc(client,'opportunities/'+oppID),{status:'closed',updatedAt:serverTimestamp()});
  for(const [appID,recipient] of targets) {
   batch.set(doc(client,'users/'+recipient+'/notifications/'+appID+'_closed'),closedNote(appID,recipient,oppTitle,patch));
  }
  return batch.commit();
 };
 // Standalone notification without closing must fail.
 await no(setDoc(doc(db('ip'),'users/s/notifications/s_close-opp_closed'),closedNote('s_close-opp','s')));
 await no(setDoc(doc(db('s'),'users/s/notifications/s_close-opp_closed'),closedNote('s_close-opp','s')));
 // Already-closed listing cannot emit standalone or replay notifications.
 await no(setDoc(doc(db('ip'),'users/s/notifications/s_already-closed-opp_closed'),
  closedNote('s_already-closed-opp','s','Old Placement')));
 // Wrong publisher, forged content, wrong recipient or wrong destination must fail.
 await no(closeWithNotifs('ip2','close-opp',[['s_close-opp','s']]));
 await no(closeWithNotifs('s','close-opp',[['s_close-opp','s']]));
 await no(closeWithNotifs('ip','close-opp',[['s_close-opp','other']]));
 await no(closeWithNotifs('ip','close-opp',[['s_close-opp','s']],'AI Placement',{title:'Forged'}));
 await no(closeWithNotifs('ip','close-opp',[['s_close-opp','s']],'AI Placement',{message:'Forged message'}));
 await no(closeWithNotifs('ip','close-opp',[['s_close-opp','s']],'AI Placement',{destination:'opportunity',recordID:'close-opp'}));
 await no(closeWithNotifs('ip','close-opp',[['s_close-opp','s']],'AI Placement',{readAt:stamp}));
 // Ineligible application statuses (draft, withdrawn, rejected, accepted, declined) and cross-listing apps must fail.
 for(const [appID,recipient] of [
  ['sDraft_close-opp','sDraft'],['sWithdrawn_close-opp','sWithdrawn'],['sRejected_close-opp','sRejected'],
  ['sAccepted_close-opp','sAccepted'],['sDeclined_close-opp','sDeclined'],['s_already-closed-opp','s']
 ]) {
  await no(closeWithNotifs('ip','close-opp',[['s_close-opp','s'],[appID,recipient]]));
 }
 // Valid atomic close notifies all active applicant statuses.
 const activeTargets=[
  ['s_close-opp','s'],['sReviewing_close-opp','sReviewing'],
  ['sShortlisted_close-opp','sShortlisted'],['sOffered_close-opp','sOffered']
 ];
 await ok(closeWithNotifs('ip','close-opp',activeTargets));
 for(const [appID,recipient] of activeTargets) {
  const note=(await ok(read(recipient,'users/'+recipient+'/notifications/'+appID+'_closed'))).data();
  assert.equal(note.destination,'application');
  assert.equal(note.recordID,appID);
  assert.equal(note.title,'Opportunity closed');
  await no(read('ip','users/'+recipient+'/notifications/'+appID+'_closed'));
 }
 // Replaying notification creation after close fails.
 await no(setDoc(doc(db('ip'),'users/s/notifications/s_close-opp_closed'),closedNote('s_close-opp','s')));
});

test('CLP structure publish notifies coordinator, active supervisors and unplaced cohort students only',async()=>{
 await seed({
  'users/cOther':{id:'cOther',status:'active',roles:['coordinator']},
  'users/sOutside':{id:'sOutside',status:'active',roles:['student']},
  'studentEnrollments/sOutside_cohort2':{id:'sOutside_cohort2',studentID:'sOutside',cohortID:'cohort2',status:'active'},
  'users/sUnplaced':{id:'sUnplaced',status:'active',roles:['student']},
  'users/sExisting':{id:'sExisting',status:'active',roles:['student']},
  'users/sInactive':{id:'sInactive',status:'active',roles:['student']},
  'users/tInactive':{id:'tInactive',status:'active',roles:['supervisor']},
  'coordinatorAccess/c':{id:'c',cohortIDs:['cohort1']},
  'coordinatorAccess/cOther':{id:'cOther',cohortIDs:['cohort2']},
  'cohorts/cohort1':{id:'cohort1',programmeID:'programme1',name:'Cohort 2023',isActive:true},
  'studentEnrollments/sUnplaced_cohort1':{id:'sUnplaced_cohort1',studentID:'sUnplaced',cohortID:'cohort1',status:'active'},
  'studentEnrollments/sExisting_cohort1':{id:'sExisting_cohort1',studentID:'sExisting',cohortID:'cohort1',status:'active'},
  'studentEnrollments/sInactive_cohort1':{id:'sInactive_cohort1',studentID:'sInactive',cohortID:'cohort1',status:'inactive'},
  'supervisorParticipations/tInactive_cohort1':{id:'tInactive_cohort1',supervisorID:'tInactive',cohortID:'cohort1',status:'inactive'},
  'activePlacements/sExisting':{projectID:'existing-clp-proj'},
  'journeyTemplates/cohort1_v1':{id:'cohort1_v1',cohortID:'cohort1',version:1,stages:[{stage:'launch'}],publishedAt:stamp}
 });
 const supSummary='A new reflection stage has been added to Cohort 2023 (v2).';
 const stuSummary='A new stage (Biweekly reflection 3) was added to your upcoming CLP structure (v2).';
 const templateData=(id='cohort1_v2',version=2,patch={})=>({
  id,cohortID:'cohort1',version,stages:[{stage:'launch'}],publishedAt:serverTimestamp(),
  changeSummary:supSummary,studentChangeSummary:stuSummary,...patch
 });
 const clpNote=(id,recipient,title,message,templateID='cohort1_v2',patch={})=>({
  id,recipientID:recipient,title,message,destination:'clpStructure',recordID:templateID,
  createdAt:serverTimestamp(),readAt:null,...patch
 });
 const publishWithNotifs=async(actor,targets,templateID='cohort1_v2',version=2,tPatch={})=>{
  const client=db(actor), batch=writeBatch(client);
  batch.set(doc(client,'journeyTemplates/'+templateID),templateData(templateID,version,tPatch));
  for(const [recipient,suffix,title,message,notePatch] of targets) {
   batch.set(doc(client,'users/'+recipient+'/notifications/'+templateID+'_'+suffix),
    clpNote(templateID+'_'+suffix,recipient,title,message,templateID,notePatch));
  }
  return batch.commit();
 };

 // Standalone or replay notification against old template v1 must fail.
 await no(setDoc(doc(db('c'),'users/t/notifications/cohort1_v1_supervisor'),
  clpNote('cohort1_v1_supervisor','t','CLP structure updated','CLP Structure Version 1 was published for Cohort 2023.','cohort1_v1')));
 await no(setDoc(doc(db('c'),'users/sUnplaced/notifications/cohort1_v1_student'),
  clpNote('cohort1_v1_student','sUnplaced','CLP structure updated','CLP Structure Version 1 is ready for upcoming journeys in Cohort 2023.','cohort1_v1')));

 // Existing-journey students (with activePlacements), inactive/unrelated users, outside coordinator and forged messages fail.
 await no(publishWithNotifs('cOther',[['cOther','coordinator','CLP structure published','CLP Structure Version 2 published successfully.']]));
 await no(publishWithNotifs('sUnplaced',[['sUnplaced','student','CLP structure updated',stuSummary]]));
 await no(publishWithNotifs('c',[['sExisting','student','CLP structure updated',stuSummary]]));
 await no(publishWithNotifs('c',[['sInactive','student','CLP structure updated',stuSummary]]));
 await no(publishWithNotifs('c',[['sOutside','student','CLP structure updated',stuSummary]]));
 await no(publishWithNotifs('c',[['tInactive','supervisor','CLP structure updated',supSummary]]));
 await no(publishWithNotifs('c',[['t','supervisor','CLP structure updated','Forged summary']]));
 await no(publishWithNotifs('c',[['sUnplaced','student','CLP structure updated',stuSummary,{readAt:stamp}]]));
 await no(publishWithNotifs('c',[['t','coordinator','CLP structure published','CLP Structure Version 2 published successfully.']]));

 // Valid atomic publish + coordinator, active supervisor, and unplaced student notifications succeed.
 await ok(publishWithNotifs('c',[
  ['c','coordinator','CLP structure published','CLP Structure Version 2 published successfully.'],
  ['t','supervisor','CLP structure updated',supSummary],
  ['sUnplaced','student','CLP structure updated',stuSummary]
 ]));

 const coordNote=(await ok(read('c','users/c/notifications/cohort1_v2_coordinator'))).data();
 const supNote=(await ok(read('t','users/t/notifications/cohort1_v2_supervisor'))).data();
 const stuNote=(await ok(read('sUnplaced','users/sUnplaced/notifications/cohort1_v2_student'))).data();
 assert.equal(coordNote.destination,'clpStructure');
 assert.equal(supNote.recordID,'cohort1_v2');
 assert.equal(stuNote.message,stuSummary);
 assert.equal((await ok(read('sExisting','users/sExisting/notifications/cohort1_v2_student'))).exists(),false);
 // Existing-journey student still cannot receive v2 follow-up even within 60s.
 await no(setDoc(doc(db('c'),'users/sExisting/notifications/cohort1_v2_student'),
  clpNote('cohort1_v2_student','sExisting','CLP structure updated',stuSummary)));
 // Unplaced student can read v2 published template directly.
 await ok(read('sUnplaced','journeyTemplates/cohort1_v2'));
});

test('proposal PDF reads allow only coordinators scoped to the project cohort', async()=>{
 await seed({
  'users/pdf-coordinator':{status:'active',roles:['coordinator']},
  'users/pdf-outsider':{status:'active',roles:['coordinator']},
  'users/pdf-suspended':{status:'suspended',roles:['coordinator']},
  'coordinatorAccess/pdf-coordinator':{cohortIDs:['cohort1']},
  'coordinatorAccess/pdf-outsider':{cohortIDs:['cohort2']},
  'coordinatorAccess/pdf-suspended':{cohortIDs:['cohort1']},
  'milestones/pdf-scope':{projectID:'p',studentID:'s',stage:'launch',reviewerID:'t',status:'pendingReview'},
  'progressSubmissions/pdf-scope':{id:'pdf-scope',projectID:'p',studentID:'s',milestoneID:'pdf-scope'},
  'launchProposalPDFs/pdf-scope':{data:Bytes.fromUint8Array(new Uint8Array([1,2,3]))}
 });
 await ok(read('pdf-coordinator','progressSubmissions/pdf-scope'));
 await ok(read('pdf-coordinator','launchProposalPDFs/pdf-scope'));
 await no(read('pdf-outsider','launchProposalPDFs/pdf-scope'));
 await no(read('pdf-suspended','launchProposalPDFs/pdf-scope'));
 await no(read('ip','launchProposalPDFs/pdf-scope'));
 await no(read('other','launchProposalPDFs/pdf-scope'));
 await ok(read('s','launchProposalPDFs/pdf-scope'));
 await ok(read('t','launchProposalPDFs/pdf-scope'));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'launchProposalPDFs/pdf-scope')));
 await seed({'coordinatorAccess/pdf-coordinator':{cohortIDs:[]}});
 await no(read('pdf-coordinator','launchProposalPDFs/pdf-scope'));
});

test('assigned student contact requires current supervision and never grants directory listing', async()=>{
  const path = 'academicDirectory/contact/accounts/s';
  const membership = 'supervisorParticipations/t_contact';
  const enrollment = 'studentEnrollments/s_contact';
  const assignment = {studentID:'s',cohortID:'contact',status:'active',academicSupervisorID:'t'};
  const participation = {supervisorID:'t',cohortID:'contact',status:'active'};
  await seed({
    [path]:{id:'s',role:'student',cohortID:'contact',accountStatus:'active',email:'s@example.test'},
    [membership]:participation, [enrollment]:assignment
  });
  await ok(read('t',path));
  await no(getDocs(collection(db('t'),'academicDirectory/contact/accounts')));
  await no(edit('t',path,{email:'changed@example.test'}));
  await no(read('t','studentProfiles/s'));
  await seed({[enrollment]:{...assignment,academicSupervisorID:'other'}});
  await no(read('t',path));
  await seed({[enrollment]:{...assignment,status:'revoked'}});
  await no(read('t',path));
  await seed({[enrollment]:assignment,[membership]:{...participation,status:'revoked'}});
  await no(read('t',path));
});

test('academic chat works before placement and separates assignment histories', async()=>{
  const path = 'studentEnrollments/s_pre';
  const thread = path+'/supervisorChats/t';
  const msg = thread+'/messages/m';
  const assignment = {studentID:'s',cohortID:'pre',status:'active',academicSupervisorID:'t'};
  const member = {supervisorID:'t',cohortID:'pre',status:'active'};
  await seed({[path]:assignment, 'supervisorParticipations/t_pre':member,
    'users/second':{roles:['supervisor'],status:'active'},
    'supervisorParticipations/second_pre':{...member,supervisorID:'second'}});
  const send = (uid,id,extra={})=>setDoc(doc(db(uid),thread+'/messages/'+id),
    {id,senderID:uid,text:'Hello',createdAt:serverTimestamp(),...extra});
  await ok(send('t','m'));
  await ok(send('s','reply'));
  await ok(getDocs(collection(db('s'),thread+'/messages')));
  const data = (await ok(read('t',msg))).data();
  const marker = {createdAt:data.createdAt,messageID:'m'};
  await ok(setDoc(doc(db('s'),thread+'/readStates/s'),marker));
  await no(setDoc(doc(db('s'),thread+'/readStates/t'),marker));
  await no(send('s','fake',{senderID:'t'}));
  await no(send('t','empty',{text:'  '}));
  await no(send('s','long',{text:'a'.repeat(2001)}));
  for(const uid of ['other','second','c','ip']) {
    await no(read(uid,msg));
    await no(send(uid,'outsider'));
  }
  await seed({[path]:{...assignment,academicSupervisorID:'second'}});
  await no(read('second',msg));
  await no(read('t',msg));
  await no(send('s','stale'));
  await seed({[path]:{...assignment,status:'revoked'}});
  await no(read('t',msg));
  await seed({[path]:assignment,'supervisorParticipations/t_pre':{...member,status:'revoked'}});
  await no(read('s',msg));
  await no(send('t','revoked'));
});

test('attendance is per confirmed student and only participating supervisors verify skills', async()=>{
 const root='projects/attendance';
 const group={organizerID:'s',participantIDs:['s','other','t','ip'],responses:{other:'declined',t:'accepted',ip:'accepted'},startsAt:stamp,cancelled:false};
 const single={studentID:'s',supervisorID:'t',status:'accepted',startsAt:stamp};
 await seed({
  [root]:{status:'active',cohortID:'cohort1',studentIDs:['s','other'],supervisorIDs:['t'],industryPartnerIDs:['ip']},
  [root+'/meetingRequests/one']:single,
  [root+'/meetingRequests/pending']:{...single,status:'pending'},
  [root+'/teamMeetings/group']:group,
  [root+'/teamMeetings/future']:{...group,startsAt:Timestamp.fromMillis(Date.now()+3600000)},
  [root+'/teamMeetings/cancelled']:{...group,cancelled:true},
  [root+'/teamMeetings/partner']:{...group,participantIDs:['ip','s'],responses:{ip:'accepted'}},
  [root+'/teamMeetings/coord']:{organizerID:'c',coordinatorOrganized:true,participantIDs:['s','c'],responses:{s:'accepted'},startsAt:stamp,cancelled:false},
  'coordinatorAccess/c':{cohortIDs:['cohort1']}
 });
 const path=(meeting,student='s')=>root+'/'+meeting+'/attendance/'+student;
 const save=(uid,meeting,verifiedSkills=[],status='attended',student='s')=>setDoc(doc(db(uid),path(meeting,student)),
  {recordedBy:uid,recordedAt:serverTimestamp(),status,verifiedSkills});
 for(const meeting of ['meetingRequests/pending','teamMeetings/future','teamMeetings/cancelled','teamMeetings/partner'])
  await no(save('t',meeting));
 const g='teamMeetings/group';
 await no(save('s',g,['communication']));
 await no(save('t',g,[],'attended','other'));
 await no(save('t',g,['teamwork'],'absent'));
 await no(save('t',g,['invented']));
 await no(save('t',g,['technology','technology']));
 await ok(save('t',g,['communication','technology']));
 await ok(read('s',path(g)));
 await no(read('other',path(g)));
 await no(read('ip',path(g)));
 await ok(save('t','meetingRequests/one',[],'absent'));
 await ok(save('t','meetingRequests/one',['learning']));
 await no(save('ip','teamMeetings/partner',['technology']));
 await ok(save('ip','teamMeetings/partner'));
 await no(save('c','teamMeetings/coord',['technology']));
 await ok(save('c','teamMeetings/coord'));
 await seed({[root]:{status:'active',cohortID:'cohort1',studentIDs:['s'],supervisorIDs:[],industryPartnerIDs:[]}});
 await no(read('t',path(g)));
 await no(save('t',g,['communication']));
});
