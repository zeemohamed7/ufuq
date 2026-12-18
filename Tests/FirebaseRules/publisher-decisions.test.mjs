import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,writeBatch,query,where,serverTimestamp,Timestamp,increment} from 'firebase/firestore';

let env;
const stamp=Timestamp.fromMillis(1700000000000);
const offer={terms:'Onsite placement, Monday to Thursday',responseDeadline:Timestamp.fromMillis(Date.now()+86400000)};
const db=uid=>env.authenticatedContext(uid).firestore();
const read=(uid,path)=>getDoc(doc(db(uid),path));
const seed=records=>env.withSecurityRulesDisabled(async ctx=>{
 for(const [path,data] of Object.entries(records)) await setDoc(doc(ctx.firestore(),path),data);
});
const title='Product placement';
const eventMessage=status=>({
 reviewing:'The opportunity team is reviewing your application.',
 shortlisted:'Your application has been shortlisted.',
 offered:'You received an offer for this opportunity.',
 rejected:'Your application was not selected.'
}[status] || 'Invalid transition');
const noteTitle=status=>status==='shortlisted'?'Application shortlisted':status==='reviewing'?'Application under review':status==='offered'?'You received an offer':'Application update';
const noteMessage=status=>status==='shortlisted'?'Your application for '+title+' has been shortlisted.':status==='reviewing'?'Your application for '+title+' is under review.':
 status==='offered'?title+': you have received an offer.':title+': your application was not selected.';
function cv(uid) {return {
 id:'cv',storagePath:'cvs/'+uid+'/cv',fileName:'CV.pdf',contentType:'application/pdf',byteCount:100,
 uploadedBy:uid,uploadedAt:stamp,
 downloadURL:'https://res.cloudinary.com/hkzrvbvf/raw/upload/v1/cvs/'+uid+'/cv.pdf'
};}
async function application(id,status='submitted',patch={}) {
 await seed({['applications/'+id]:{
  id,studentID:'student',opportunityID:'listing',status,
  snapshot:{displayName:'Test applicant',programme:'Computing',skills:['technology'],cv:cv('student')},
  motivation:'Application statement',relevantExperience:'Project experience',
  submittedAt:stamp,consentedAt:stamp,eligibilityConfirmed:true,createdAt:stamp,updatedAt:stamp,...patch
 }});
}
function decisionPayload(id,status,uid='publisher',recipient='student') {
 const eventID=id+'_'+status;
 return {
  eventID,
  event:{id:eventID,applicationID:id,actorID:uid,status,studentVisibleMessage:eventMessage(status),createdAt:serverTimestamp()},
  note:{id:eventID,recipientID:recipient,title:noteTitle(status),message:noteMessage(status),
   destination:'application',recordID:id,createdAt:serverTimestamp(),readAt:null}
 };
}
async function decide(id,status,{uid='publisher',recipient='student',patch={},eventPatch={},notePatch={},event=true,note=true}={}) {
 const client=db(uid),batch=writeBatch(client);
 const fields=decisionPayload(id,status,uid,recipient);
 batch.update(doc(client,'applications/'+id),{status,updatedAt:serverTimestamp(),...(status==='offered'?{offer}:{}),...patch});
 if(event) batch.set(doc(client,'applicationEvents/'+fields.eventID),{...fields.event,...eventPatch});
 if(note) batch.set(doc(client,'users/'+recipient+'/notifications/'+fields.eventID),{...fields.note,...notePatch});
 return batch.commit();
}
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 assert.ok(['127.0.0.1','localhost'].includes(host));
 env=await initializeTestEnvironment({projectId:'demo-ufuq-publisher',firestore:{host,port:Number(port),
  rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await seed({
  'users/publisher':{id:'publisher',status:'active',roles:['industryPartner']},
  'users/otherPublisher':{id:'otherPublisher',status:'active',roles:['industryPartner']},
  'users/student':{id:'student',status:'active',roles:['student']},
  'users/otherStudent':{id:'otherStudent',status:'active',roles:['student']},
  'users/supervisor':{id:'supervisor',status:'active',roles:['supervisor']},
  'users/coordinator':{id:'coordinator',status:'active',roles:['coordinator']},
  'users/suspended':{id:'suspended',status:'suspended',roles:['industryPartner']},
  'users/self':{id:'self',status:'active',roles:['student','industryPartner']},
  'opportunities/listing':{id:'listing',publisherID:'publisher',title,status:'published',capacity:1},
  'opportunities/closed':{id:'closed',publisherID:'publisher',title,status:'closed'},
  'opportunities/draft':{id:'draft',publisherID:'publisher',title,status:'draft'},
  'opportunities/self':{id:'self',publisherID:'self',title,status:'published'},
  'opportunities/other':{id:'other',publisherID:'otherPublisher',title,status:'published'}
 });
});
after(async()=>{await env?.cleanup()});

test('owner publisher reviews, offers or rejects with atomic event and unread student notification',async()=>{
 for(const [from,to] of [['submitted','reviewing'],['submitted','offered'],['submitted','rejected'],['reviewing','offered'],['reviewing','rejected'],['submitted','shortlisted'],['reviewing','shortlisted'],['shortlisted','offered'],['shortlisted','rejected']]) {
  const id='valid-'+from+'-'+to;
  await application(id,from);
  await ok(decide(id,to));
  const record=(await ok(read('student','applications/'+id))).data();
  assert.equal(record.status,to);
  assert.equal(record.motivation,'Application statement');
  const event=(await ok(read('student','applicationEvents/'+id+'_'+to))).data();
  assert.equal(event.actorID,'publisher');
  const note=(await ok(read('student','users/student/notifications/'+id+'_'+to))).data();
  assert.equal(note.destination,'application');assert.equal(note.recordID,id);assert.equal(note.readAt,null);
  assert.equal(note.message,noteMessage(to));
  await no(read('publisher','users/student/notifications/'+id+'_'+to));
  await no(read('otherStudent','users/student/notifications/'+id+'_'+to));
  await no(decide(id,to));
 }
});
test('drafts and final states cannot receive publisher decisions or student acceptance',async()=>{
 for(const status of ['draft','offered','accepted','rejected','declined','withdrawn']) {
  for(const next of ['reviewing','shortlisted','offered','rejected']) {
   const id='blocked-'+status+'-'+next;
   await application(id,status);
   await no(decide(id,next));
  }
 }
 for(const status of ['accepted','declined','withdrawn','draft','submitted']) {
  const id='not-a-publisher-transition-'+status;
  await application(id);
  await no(decide(id,status));
 }
});
test('other publishers, students, unassigned staff, suspended and anonymous users cannot decide',async()=>{
 await application('wrong-actor');
 for(const uid of ['otherPublisher','student','otherStudent','supervisor','coordinator','suspended']) {
  await no(decide('wrong-actor','offered',{uid}));
 }
 await no(updateDoc(doc(env.unauthenticatedContext().firestore(),'applications/wrong-actor'),
  {status:'offered',updatedAt:serverTimestamp()}));
 await application('self-review','submitted',{studentID:'self',opportunityID:'self',
  snapshot:{displayName:'Self',programme:'Computing',skills:[],cv:cv('self')}});
 await no(decide('self-review','offered',{uid:'self',recipient:'self'}));
});
test('status, event and notification must be written together with matching fixed fields',async()=>{
 await application('atomic');
 await no(decide('atomic','offered',{event:false}));
 await no(decide('atomic','offered',{note:false}));
 await no(decide('atomic','offered',{event:false,note:false}));
 for(const eventPatch of [{actorID:'otherPublisher'},{applicationID:'other'},{status:'accepted'},
  {studentVisibleMessage:'Private review note'},{createdAt:stamp}]) {
  await no(decide('atomic','offered',{eventPatch}));
 }
 for(const notePatch of [{recipientID:'otherStudent'},{recordID:'other'},{destination:'project'},
  {message:'Forged notification'},{title:'Forged title'},{readAt:stamp},{createdAt:stamp},{extra:'value'}]) {
  await no(decide('atomic','offered',{notePatch}));
 }
 await no(decide('atomic','offered',{recipient:'otherStudent'}));
 const payload=decisionPayload('atomic','offered');
 await no(setDoc(doc(db('publisher'),'applicationEvents/'+payload.eventID),payload.event));
 await no(setDoc(doc(db('publisher'),'users/student/notifications/'+payload.eventID),payload.note));
 await no(setDoc(doc(db('student'),'users/student/notifications/'+payload.eventID),payload.note));
 await ok(decide('atomic','offered'));
});
test('publisher cannot mutate applicant snapshots, identity, CV, statement or submission dates',async()=>{
 await application('immutable-fields');
 for(const patch of [{studentID:'otherStudent'},{opportunityID:'other'},{id:'other'},
  {motivation:'Changed'},{snapshot:{displayName:'Forged'}},{submittedAt:serverTimestamp()},
  {createdAt:serverTimestamp()},{consentedAt:serverTimestamp()},{updatedAt:stamp}]) {
  await no(decide('immutable-fields','rejected',{patch}));
 }
});
test('withdrawal races and changed listing ownership prevent stale decisions',async()=>{
 await application('withdrawn-on-another-device');
 await seed({'applications/withdrawn-on-another-device':{
  id:'withdrawn-on-another-device',studentID:'student',opportunityID:'listing',status:'withdrawn',updatedAt:stamp
 }});
 await no(decide('withdrawn-on-another-device','offered'));
 await application('transferred','submitted',{opportunityID:'other'});
 await no(decide('transferred','offered'));
 await application('closed-listing','submitted',{opportunityID:'closed'});
 await ok(decide('closed-listing','rejected'));
 await application('draft-listing','submitted',{opportunityID:'draft'});
 await no(decide('draft-listing','offered'));
});
test('an offer needs a valid submitted CV; incomplete snapshots can still be rejected',async()=>{
 await application('no-cv','submitted',{snapshot:{displayName:'Applicant',programme:'Computing',skills:[],cv:null}});
 await no(decide('no-cv','offered'));
 await ok(decide('no-cv','rejected'));
 await application('wrong-cv','submitted',{snapshot:{displayName:'Applicant',programme:'Computing',skills:[],cv:cv('otherStudent')}});
 await no(decide('wrong-cv','offered'));
});
test('students can read their own notification and mark it read, but cannot forge message contents',async()=>{
 await application('read-notification');
 await ok(decide('read-notification','reviewing'));
 const path='users/student/notifications/read-notification_reviewing';
 await ok(updateDoc(doc(db('student'),path),{readAt:serverTimestamp()}));
 assert.ok((await read('student',path)).data().readAt);
 await no(updateDoc(doc(db('student'),path),{message:'Changed',readAt:serverTimestamp()}));
 await no(updateDoc(doc(db('publisher'),path),{readAt:serverTimestamp()}));
 await no(deleteDoc(doc(db('publisher'),path)));
 await no(updateDoc(doc(db('publisher'),'applicationEvents/read-notification_reviewing'),{actorID:'otherPublisher'}));
 await no(deleteDoc(doc(db('publisher'),'applicationEvents/read-notification_reviewing')));
});
test('publisher lists submitted applications for its own listing but never drafts or another listing',async()=>{
 await application('visible');
 await application('private-draft','draft');
 await application('other-listing','submitted',{opportunityID:'other'});
 const own=query(collection(db('publisher'),'applications'),where('opportunityID','==','listing'),
  where('status','in',['submitted','reviewing','shortlisted','offered','accepted','rejected','declined','withdrawn']));
 await ok(getDocs(own));
 await no(read('publisher','applications/private-draft'));
 await no(read('publisher','applications/other-listing'));
 await no(getDocs(collection(db('publisher'),'applications')));
});

test('shortlisting requires the atomic audit and notification and cannot move backward',async()=>{
 const id='shortlist-atomic';
 await application(id,'reviewing');
 await no(decide(id,'shortlisted',{event:false}));
 await no(decide(id,'shortlisted',{note:false}));
 await no(decide(id,'shortlisted',{notePatch:{message:'Forged shortlist'}}));
 await ok(decide(id,'shortlisted'));
 await no(decide(id,'reviewing'));
 await no(decide(id,'shortlisted'));
 await no(decide(id,'accepted'));
});

function respond(id,status,{uid='student',seat=status==='accepted',event=true,count=1}={}) {
 const client=db(uid),batch=writeBatch(client),eventID=id+'_'+status;
 batch.update(doc(client,'applications/'+id),{status,updatedAt:serverTimestamp()});
 if(event) batch.set(doc(client,'applicationEvents/'+eventID),{
  id:eventID,applicationID:id,actorID:uid,status,createdAt:serverTimestamp(),
  studentVisibleMessage:status==='accepted'?'You accepted the placement offer.':'You declined the placement offer.'
 });
 if(seat) batch.set(doc(client,'offerSeatCounts/listing'),{applicationID:id,count:increment(count),updatedAt:serverTimestamp()});
 return batch.commit();
}

test('offers require terms and a future deadline; only the student can respond to an open offer',async()=>{
 await application('terms-required');
 await no(decide('terms-required','offered',{patch:{offer:{terms:'  ',responseDeadline:offer.responseDeadline}}}));
 await no(decide('terms-required','offered',{patch:{offer:{...offer,responseDeadline:stamp}}}));
 await ok(decide('terms-required','offered'));
 await application('capacity-required','submitted',{opportunityID:'closed'});
 await no(decide('capacity-required','offered'));
 await no(respond('terms-required','declined',{uid:'otherStudent'}));
 await no(respond('terms-required','declined',{event:false}));
 await no(respond('terms-required','declined',{seat:true}));
 await ok(respond('terms-required','declined'));
 await no(respond('terms-required','accepted'));
 await application('expired-offer','offered',{offer:{...offer,responseDeadline:stamp}});
 await no(respond('expired-offer','accepted'));
 await no(respond('expired-offer','declined'));
});

test('acceptance requires exactly one atomic reservation and enforces capacity',async()=>{
 await application('first-seat','offered',{offer});
 await application('second-seat','offered',{offer});
 await no(respond('first-seat','accepted',{seat:false}));
 await no(respond('first-seat','accepted',{event:false}));
 await no(respond('first-seat','accepted',{count:2}));
 await ok(respond('first-seat','accepted'));
 await no(respond('first-seat','accepted'));
 await no(respond('second-seat','accepted'));
 await ok(respond('second-seat','declined'));
 assert.equal((await ok(read('student','applications/first-seat'))).data().status,'accepted');
 assert.equal((await ok(read('student','projectMemberships/first-seat'))).exists(),false);
 await no(read('otherStudent','projectMemberships/first-seat'));
});
