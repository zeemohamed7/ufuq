import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,serverTimestamp,Timestamp} from 'firebase/firestore';
let env;
const stamp=Timestamp.fromMillis(1700000000000);
const db=uid=>env.authenticatedContext(uid).firestore();
const read=(uid,path)=>getDoc(doc(db(uid),path));
const seed=records=>env.withSecurityRulesDisabled(async ctx=>{
 for(const [path,value] of Object.entries(records)) await setDoc(doc(ctx.firestore(),path),value);
});
const linkPath=(partner='partner',student='student')=>'publisherApplicantAccess/'+partner+'/students/'+student;
const link=(applicationID='application',partner='partner',student='student',patch={})=>
 setDoc(doc(db(partner),linkPath(partner,student)),{publisherID:partner,studentID:student,applicationID,updatedAt:serverTimestamp(),...patch});
async function fixture(patch={}) {
 await seed({
  'users/partner':{id:'partner',status:'active',roles:['industryPartner']},
  'users/otherPartner':{id:'otherPartner',status:'active',roles:['industryPartner']},
  'users/supervisor':{id:'supervisor',status:'active',roles:['supervisor']},
  'users/student':{id:'student',status:'active',roles:['student'],displayName:'Current name'},
  'users/otherStudent':{id:'otherStudent',status:'active',roles:['student']},
  'studentProfiles/student':{id:'student',programme:'Current programme',introduction:'Current bio',skills:['technology'],cv:null},
  'studentProfiles/otherStudent':{id:'otherStudent',programme:'Other programme'},
  'opportunities/listing':{id:'listing',publisherID:'partner',status:'published'},
  'applications/application':{id:'application',studentID:'student',opportunityID:'listing',status:'submitted',consentedAt:stamp,...patch}
 });
}
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 assert.ok(['127.0.0.1','localhost'].includes(host));
 env=await initializeTestEnvironment({projectId:'demo-ufuq-applicant-profile',firestore:{host,port:Number(port),
  rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
});
after(async()=>env?.cleanup());
test('partner profile access uses a verified application and reads current data',async()=>{
 await fixture();
 await no(read('partner','studentProfiles/student'));
 await no(read('partner','users/student'));
 await ok(link());
 assert.equal((await ok(read('partner','studentProfiles/student'))).data().introduction,'Current bio');
 assert.equal((await ok(read('partner','users/student'))).data().displayName,'Current name');
 await seed({'studentProfiles/student':{id:'student',introduction:'Updated bio',skills:['teamwork'],cv:null}});
 assert.equal((await ok(read('partner','studentProfiles/student'))).data().introduction,'Updated bio');
 await no(read('otherPartner','studentProfiles/student'));
 await no(read('partner','studentProfiles/otherStudent'));
 await no(read('otherPartner',linkPath()));
});
test('cannot forge a relationship, another publisher link, or extra access fields',async()=>{
 await fixture();
 await no(link('missing'));
 await no(link('application','otherPartner'));
 await no(link('application','partner','otherStudent'));
 await no(link('application','supervisor'));
 await no(link('application','student','student'));
 await no(link('application','partner','student',{publisherID:'otherPartner'}));
 await no(link('application','partner','student',{admin:true}));
 await no(link('application','partner','student',{updatedAt:stamp}));
 await no(setDoc(doc(db('otherPartner'),linkPath()),{publisherID:'partner',studentID:'student',applicationID:'application',updatedAt:serverTimestamp()}));
});
test('drafts, withdrawn applications, missing consent and draft listings cannot grant access',async()=>{
 for(const patch of [{status:'draft'},{status:'withdrawn'},{consentedAt:null},{studentID:'otherStudent'},{id:'wrong'}]) {
  await fixture(patch);await no(link());
 }
 await fixture();
 await seed({'opportunities/listing':{id:'listing',publisherID:'partner',status:'draft'}});
 await no(link());
});
test('ownership, consent, status and active role are rechecked after access is linked',async()=>{
 await fixture();await ok(link());
 for(const patch of [{status:'withdrawn'},{status:'draft'},{consentedAt:null}]) {
  await fixture(patch);await no(read('partner','studentProfiles/student'));await no(read('partner','users/student'));
 }
 await fixture();
 await seed({'opportunities/listing':{id:'listing',publisherID:'otherPartner',status:'published'}});
 await no(read('partner','studentProfiles/student'));
 await fixture();
 await seed({'users/partner':{id:'partner',status:'suspended',roles:['industryPartner']}});
 await no(read('partner','studentProfiles/student'));
 await fixture();
 await seed({'users/partner':{id:'partner',status:'active',roles:['student']}});
 await no(read('partner','users/student'));
});
test('review history and closed listings retain access while profile lists and mutations stay denied',async()=>{
 for(const status of ['submitted','reviewing','shortlisted','offered','accepted','rejected','declined']) {
  await fixture({status});await ok(link());await ok(read('partner','studentProfiles/student'));
 }
 await seed({'opportunities/listing':{id:'listing',publisherID:'partner',status:'closed'}});
 await ok(read('partner','studentProfiles/student'));
 await no(getDocs(collection(db('partner'),'studentProfiles')));
 await no(getDocs(collection(db('partner'),'users')));
 await no(updateDoc(doc(db('partner'),'studentProfiles/student'),{introduction:'Edited by partner',updatedAt:serverTimestamp()}));
 await no(updateDoc(doc(db('partner'),'users/student'),{displayName:'Forged',updatedAt:serverTimestamp()}));
 await no(deleteDoc(doc(db('partner'),'studentProfiles/student')));
 await no(read('partner','users/student/notifications/private'));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'studentProfiles/student')));
});
