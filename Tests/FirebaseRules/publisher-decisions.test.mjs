import {readFile} from 'node:fs/promises';
import {before,beforeEach,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,writeBatch,query,where,orderBy,limit,serverTimestamp,Timestamp,increment,arrayUnion} from 'firebase/firestore';

let env;
const responseNotifications = process.env.UFUQ_TEST_RESPONSE_NOTIFICATIONS !== "0";
const stamp=Timestamp.fromMillis(1700000000000);
const offer={terms:'Onsite placement, Monday to Thursday',responseDeadline:Timestamp.fromMillis(Date.now()+86400000)};
const db=uid=>env.authenticatedContext(uid).firestore();
const read=(uid,path)=>getDoc(doc(db(uid),path));
const seed=records=>env.withSecurityRulesDisabled(async ctx=>{
 for(const [path,data] of Object.entries(records)) await setDoc(doc(ctx.firestore(),path),data);
});
const title='Product placement';
const stages=Array.from({length:9},(_,i)=>({
 stage:'step'+i,instructions:'Stage '+i,requiredEvidence:['Evidence'],dueDate:stamp,
 daysAfterStart:i,reviewerRole:'supervisor'
}));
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
 const records={['applications/'+id]:{
  id,studentID:'student',opportunityID:'listing',status,
  snapshot:{displayName:'Test applicant',programme:'Computing',skills:['technology'],cv:cv(patch.studentID ?? 'student')},
  motivation:'Application statement',relevantExperience:'Project experience',
  submittedAt:stamp,consentedAt:stamp,eligibilityConfirmed:true,createdAt:stamp,updatedAt:stamp,...patch
 }};
 if(status==='offered' && patch.offer) {
  records['applicationEvents/'+id+'_offered']={
   id:id+'_offered',applicationID:id,actorID:'publisher',status:'offered',
   studentVisibleMessage:eventMessage('offered'),createdAt:stamp
  };
 }
 await seed(records);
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
async function decide(id,status,{uid='publisher',recipient='student',patch={},eventPatch={},notePatch={},event=true,note=true,seat=status==='offered',opportunityID='listing'}={}) {
 const client=db(uid),batch=writeBatch(client);
 const fields=decisionPayload(id,status,uid,recipient);
 batch.update(doc(client,'applications/'+id),{status,updatedAt:serverTimestamp(),...(status==='offered'?{offer,offerSeatReserved:true}:{}),...patch});
 if(event) batch.set(doc(client,'applicationEvents/'+fields.eventID),{...fields.event,...eventPatch});
 if(note) batch.set(doc(client,'users/'+recipient+'/notifications/'+fields.eventID),{...fields.note,...notePatch});
 if(seat) batch.set(doc(client,'offerSeatCounts/'+opportunityID),{applicationID:id,count:increment(1),updatedAt:serverTimestamp()},{merge:true});
 return batch.commit();
}
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 assert.ok(['127.0.0.1','localhost'].includes(host));
 env=await initializeTestEnvironment({projectId:responseNotifications?'demo-ufuq-publisher':'demo-ufuq-live-publisher',firestore:{host,port:Number(port),
  rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await seed({
  'studentProfiles/student':{cohortID:'A'},
  'studentEnrollments/student_A':{cohortID:'A',studentID:'student',status:'active'},
  'journeyTemplates/A_v1':{id:'A_v1',version:1,publishedAt:stamp,cohortID:'A',stages},
  'users/publisher':{id:'publisher',status:'active',roles:['industryPartner']},
  'users/otherPublisher':{id:'otherPublisher',status:'active',roles:['industryPartner']},
  'users/student':{id:'student',status:'active',roles:['student'],displayName:'Test applicant'},
  'users/otherStudent':{id:'otherStudent',status:'active',roles:['student']},
  'users/supervisor':{id:'supervisor',status:'active',roles:['supervisor']},
  'users/coordinator':{id:'coordinator',status:'active',roles:['coordinator']},
  'users/suspended':{id:'suspended',status:'suspended',roles:['industryPartner']},
  'users/self':{id:'self',status:'active',roles:['student','industryPartner']},
  'opportunities/listing':{id:'listing',publisherID:'publisher',title,status:'published',capacity:100},
  'opportunities/single-seat':{id:'single-seat',publisherID:'publisher',title,description:'Develop a prototype',organizationName:'ACME',status:'published',capacity:1},
  'opportunities/expiring-seat':{id:'expiring-seat',publisherID:'publisher',title,status:'published',capacity:1},
  'opportunities/legacy-seat':{id:'legacy-seat',publisherID:'publisher',title,status:'published',capacity:1},
  'opportunities/closed':{id:'closed',publisherID:'publisher',title,status:'closed'},
  'opportunities/draft':{id:'draft',publisherID:'publisher',title,status:'draft'},
  'opportunities/self':{id:'self',publisherID:'self',title,status:'published'},
  'opportunities/other':{id:'other',publisherID:'otherPublisher',title,status:'published'}
 });
});
beforeEach(async()=>{
 await env.withSecurityRulesDisabled(async ctx=>{
  await deleteDoc(doc(ctx.firestore(),'activePlacements/student'));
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

function respond(id,status,{uid='student',seat=false,event=true,count=1,opportunityID='listing',
 display={displayName:'Test applicant'},slot=true,skip=-1,setup=true,projectPatch={},stagePatch={},note=responseNotifications,recipient='publisher',notePatch={},join=false}={}) {
 const client=db(uid),batch=writeBatch(client),eventID=id+'_'+status;
 batch.update(doc(client,'applications/'+id),{status,updatedAt:serverTimestamp()});
 if(event) batch.set(doc(client,'applicationEvents/'+eventID),{
  id:eventID,applicationID:id,actorID:uid,status,createdAt:serverTimestamp(),
  studentVisibleMessage:status==='accepted'?'You accepted the placement offer.':'You declined the placement offer.'
 });
 if(note) batch.set(doc(client,'users/'+recipient+'/notifications/'+eventID),{
  id:eventID,recipientID:recipient,recordID:id,destination:'application',readAt:null,createdAt:serverTimestamp(),
  title:status==='accepted'?'Offer accepted':'Offer declined',
  message:status==='accepted'?'A student accepted your placement offer.':'A student declined your placement offer.',
  ...notePatch
 });
 if(seat) batch.set(doc(client,'offerSeatCounts/'+opportunityID),{applicationID:id,count:increment(count),updatedAt:serverTimestamp()},{merge:true});
 if(status==='accepted' && setup) {
  const projectID='opportunity_'+opportunityID;
  if(display) batch.set(doc(client,'projects/'+projectID+'/studentDisplay/'+uid),display);
  if(slot) batch.set(doc(client,'activePlacements/'+uid),{projectID});
  if(join) batch.update(doc(client,'projects/'+projectID),{studentIDs:arrayUnion(uid)});
  else batch.set(doc(client,'projects/'+projectID),{id:projectID,opportunityID,title,studentIDs:[uid],supervisorIDs:[],
   industryPartnerIDs:['publisher'],coordinatorIDs:[],cohortID:'A',journeyTemplateID:'A_v1',
   status:'active',createdAt:serverTimestamp(),...projectPatch});
  batch.set(doc(client,'projectMemberships/'+id),{id,applicationID:id,projectID,studentID:uid,joinedAt:serverTimestamp()});
  stages.forEach(({stage,instructions,requiredEvidence,dueDate},stageIndex)=>{
   if(stageIndex===skip) return;
   const key=id+'_stage_'+stageIndex;
   batch.set(doc(client,'milestones/'+key),{id:key,applicationID:id,projectID,studentID:uid,stage,stageIndex,
    instructions,requiredEvidence,dueAt:dueDate,reviewerID:'',status:stageIndex?'upcoming':'inProgress',...stagePatch});
  });
 }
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
 await no(respond('terms-required','declined'));
 await no(respond('terms-required','declined',{seat:true}));
 await ok(respond('terms-required','declined',{seat:true,count:-1}));
 await no(respond('terms-required','accepted'));
 await application('expired-offer','offered',{offer:{...offer,responseDeadline:stamp}});
 await no(respond('expired-offer','accepted'));
 await no(respond('expired-offer','declined'));
});

test('concurrent sends reserve the final seat only once; decline frees it and acceptance keeps it',async()=>{
 const opportunityID='single-seat';
 for(const id of ['first-seat','second-seat','student_single-seat']) await application(id,'submitted',{opportunityID});
 await no(decide('first-seat','offered',{opportunityID,seat:false}));
 const ids=['first-seat','second-seat'];
 const results=await Promise.allSettled(ids.map(id=>decide(id,'offered',{opportunityID})));
 assert.equal(results.filter(result=>result.status==='fulfilled').length,1);
 const winner=ids[results.findIndex(result=>result.status==='fulfilled')];
 const waiting='student_single-seat';
 await no(respond(winner,'declined',{opportunityID}));
 await ok(respond(winner,'declined',{opportunityID,seat:true,count:-1}));
 await no(respond(winner,'declined',{opportunityID,seat:true,count:-1}));
 await ok(decide(waiting,'offered',{opportunityID}));
 await no(respond(waiting,'accepted',{opportunityID,event:false}));
 await no(respond(waiting,'accepted',{opportunityID,seat:true}));
 await ok(respond(waiting,'accepted',{opportunityID}));
 await no(decide(ids.find(id=>id!==winner),'offered',{opportunityID}));
 assert.equal((await ok(read('publisher','offerSeatCounts/'+opportunityID))).data().count,1);
 assert.equal((await ok(read('student','projectMemberships/'+waiting))).data().projectID,'opportunity_'+opportunityID);
 await no(read('otherStudent','projectMemberships/'+waiting));
 await seed({['projects/opportunity_'+opportunityID]:{studentIDs:['student'],status:'completed'}});
});

function releaseExpired(id,opportunityID,{uid='publisher',seat=true,count=-1}={}) {
 const client=db(uid),batch=writeBatch(client);
 batch.update(doc(client,'applications/'+id),{offerSeatReserved:false,updatedAt:serverTimestamp()});
 if(seat) batch.set(doc(client,'offerSeatCounts/'+opportunityID),{applicationID:id,count:increment(count),updatedAt:serverTimestamp()},{merge:true});
 return batch.commit();
}

test('only the owning publisher can release an expired reservation, exactly once',async()=>{
 const opportunityID='expiring-seat';
 await application('expired-reservation','submitted',{opportunityID});
 await application('waiting-for-expiry','submitted',{opportunityID});
 await ok(decide('expired-reservation','offered',{opportunityID}));
 await no(releaseExpired('expired-reservation',opportunityID));
 await no(decide('waiting-for-expiry','offered',{opportunityID}));
 await env.withSecurityRulesDisabled(async ctx=>{
  await updateDoc(doc(ctx.firestore(),'applications/expired-reservation'),{'offer.responseDeadline':stamp});
 });
 await no(releaseExpired('expired-reservation',opportunityID,{uid:'otherPublisher'}));
 await no(releaseExpired('expired-reservation',opportunityID,{seat:false}));
 await no(releaseExpired('expired-reservation',opportunityID,{count:1}));
 await ok(releaseExpired('expired-reservation',opportunityID));
 await no(releaseExpired('expired-reservation',opportunityID));
 await no(respond('expired-reservation','accepted',{opportunityID}));
 await ok(decide('waiting-for-expiry','offered',{opportunityID}));
});

test('an offer sent before reservation support still claims a seat on acceptance',async()=>{
 const opportunityID='legacy-seat';
 await application('student_legacy-seat','offered',{offer,opportunityID});
 await no(respond('student_legacy-seat','accepted',{opportunityID}));
 await ok(respond('student_legacy-seat','accepted',{opportunityID,seat:true}));
 await seed({'projects/opportunity_legacy-seat':{studentIDs:['student'],status:'cancelled'}});
 assert.equal((await ok(read('publisher','offerSeatCounts/'+opportunityID))).data().count,1);
});

test('offer holders can get their closed posting without opening it to other students',async()=>{
 const id='student_closed';
 await application(id,'offered',{opportunityID:'closed',offer});
 await ok(read('student','opportunities/closed'));
 await application(id,'accepted',{opportunityID:'closed',offer});
 assert.equal((await ok(read('student','opportunities/closed'))).data().title,title);
 await no(read('otherStudent','opportunities/closed'));
 await no(getDocs(query(collection(db('student'),'opportunities'),where('status','==','closed'))));
});

test('acceptance binds the placement to the enrolled student and starts the published journey',async()=>{
 const id='student_placement', opportunityID='placement';
 await seed({'opportunities/placement':{id:opportunityID,publisherID:'publisher',title,status:'published',capacity:1}});
 await application(id,'submitted',{opportunityID});
 await ok(decide(id,'offered',{opportunityID}));
 const versions=uid=>getDocs(query(collection(db(uid),'journeyTemplates'),where('cohortID','==','A'),
   where('publishedAt','>',Timestamp.fromMillis(0)),orderBy('publishedAt','desc'),limit(1)));
 assert.equal((await ok(versions('student'))).docs[0].id,'A_v1');
 await no(versions('otherStudent'));
 for(const patch of [{display:{displayName:'Forged'}},{display:{displayName:'Test applicant',email:'private'}},
     {setup:false},{slot:false},{skip:4},{projectPatch:{supervisorIDs:['student']}},{projectPatch:{cohortID:'B'}},
     {stagePatch:{status:'approved'}},{stagePatch:{instructions:'Changed'}}]) {
  await no(respond(id,'accepted',{opportunityID,...patch}));
 }
 assert.equal((await ok(read('student','applications/'+id))).data().status,'offered');
 await ok(respond(id,'accepted',{opportunityID}));
 await no(respond(id,'accepted',{opportunityID}));
 assert.equal((await ok(read('student','projects/opportunity_'+opportunityID))).data().journeyTemplateID,'A_v1');
 const records=await ok(getDocs(query(collection(db('student'),'milestones'),
  where('projectID','==','opportunity_'+opportunityID),where('studentID','==','student'))));
 assert.equal(records.size,9);
 assert.equal(records.docs[0].data().status,'inProgress');
 assert.equal(records.docs[8].data().status,'upcoming');
 await ok(setDoc(doc(db('student'),'users/student/placementOnboarding/opportunity_'+opportunityID),{projectID:'opportunity_'+opportunityID,completedAt:serverTimestamp()}));
});

test('one active placement blocks other acceptances but permits declines and later placements',async()=>{
 const opportunityID='next';
 await seed({'opportunities/next':{id:opportunityID,publisherID:'publisher',title,status:'published',capacity:3},
  'activePlacements/student':{projectID:'current'},'projects/current':{studentIDs:['student'],status:'active'}});
 for(const id of ['student_next','next-b','next-c']){
  await application(id,'submitted',{opportunityID});
  await ok(decide(id,'offered',{opportunityID}));
 }
 await no(respond('student_next','accepted',{opportunityID}));
 await no(deleteDoc(doc(db('student'),'activePlacements/student')));
 await no(setDoc(doc(db('student'),'activePlacements/student'),{projectID:'other'}));
 await ok(respond('next-b','declined',{opportunityID,seat:true,count:-1}));
 await seed({'projects/current':{studentIDs:['student'],status:'completed'}});
 const results=await Promise.allSettled(['student_next','next-c'].map(id=>respond(id,'accepted',{opportunityID})));
 assert.equal(results.filter(result=>result.status==='fulfilled').length,1);
});

test('responses notify only the original sender with the correct unread notification',{skip:!responseNotifications},async()=>{
 for(const status of ['accepted','declined']) {
  const id=status==='accepted'?'student_listing':'partner-notification-'+status;
  await application(id);
  await ok(decide(id,'offered'));
  const responseOptions={seat:status==='declined',count:-1};
  await no(respond(id,status,{...responseOptions,note:false}));
  await no(respond(id,status,{...responseOptions,recipient:'otherPublisher'}));
  await no(respond(id,status,{...responseOptions,notePatch:{message:'Forged response'}}));
  await ok(respond(id,status,responseOptions));
  const path='users/publisher/notifications/'+id+'_'+status;
  const note=(await ok(read('publisher',path))).data();
  assert.equal(note.title,'Offer '+status);
  assert.equal(note.recordID,id);
  assert.equal(note.readAt,null);
  await no(read('student',path));
  await no(read('otherPublisher',path));
  await no(respond(id,status,responseOptions));
  await ok(updateDoc(doc(db('publisher'),path),{readAt:serverTimestamp()}));
 }
});

test('two students join one placement with separate milestone access', async()=>{
 const opportunityID='shared-placement', projectID='opportunity_'+opportunityID;
 await seed({
  ['opportunities/'+opportunityID]:{id:opportunityID,publisherID:'publisher',title,status:'published',capacity:2},
  'studentProfiles/otherStudent':{id:'otherStudent',cohortID:'A'},
  'studentEnrollments/otherStudent_A':{studentID:'otherStudent',cohortID:'A',status:'active'}
 });
 const first='student_'+opportunityID, second='otherStudent_'+opportunityID;
 await application(first,'submitted',{opportunityID});
 await application(second,'submitted',{opportunityID,studentID:'otherStudent'});
 await ok(decide(first,'offered',{opportunityID}));
 await ok(decide(second,'offered',{opportunityID,recipient:'otherStudent'}));
 await ok(read('student','projects/'+projectID));
 await ok(respond(first,'accepted',{opportunityID}));
 await ok(respond(second,'accepted',{uid:'otherStudent',opportunityID,join:true,display:null}));
 assert.deepEqual((await ok(read('student','projects/'+projectID))).data().studentIDs,['student','otherStudent']);
 await ok(read('otherStudent','milestones/'+second+'_stage_0'));
 await no(read('otherStudent','milestones/'+first+'_stage_0'));
 await no(read('student','milestones/'+second+'_stage_0'));
});

test('legacy supervisor publishers cannot read applicants or make decisions',async()=>{
 const opportunityID='tutor-assistant';
 await seed({['opportunities/'+opportunityID]:{id:opportunityID,publisherID:'supervisor',title,status:'published',capacity:2}});
 for(const status of ['reviewing','shortlisted','offered','rejected']) {
  const id='supervisor-'+status;
  await application(id,'submitted',{opportunityID});
  await no(read('supervisor','applications/'+id));
  await no(read('publisher','applications/'+id));
  await no(decide(id,status,{uid:'publisher',opportunityID}));
  await no(decide(id,status,{uid:'supervisor',opportunityID}));
  assert.equal((await ok(read('student','applications/'+id))).data().status,'submitted');
 }
 await no(read('supervisor','studentProfiles/student'));
});

test('a student can withdraw a competing reserved offer only after their own acceptance', async()=>{
 const competing='automatic-withdrawal', accepted='another-accepted-offer';
 await application(competing,'offered',{offer,offerSeatReserved:true});
 await seed({'offerSeatCounts/listing':{count:1}});
 const withdraw=()=>{
  const client=db('student'), batch=writeBatch(client);
  batch.update(doc(client,'applications/'+competing),{status:'withdrawn',offerSeatReserved:false,updatedAt:serverTimestamp()});
  batch.set(doc(client,'offerSeatCounts/listing'),{count:increment(-1),applicationID:competing,updatedAt:serverTimestamp()},{merge:true});
  batch.set(doc(client,'applicationEvents/'+competing+'_withdrawn'),{
   id:competing+'_withdrawn',applicationID:competing,acceptedApplicationID:accepted,
   actorID:'student',status:'withdrawn',createdAt:serverTimestamp(),
   studentVisibleMessage:'This application was withdrawn because you accepted another placement offer.'
  });
  return batch.commit();
 };
 await no(withdraw());
 await application(accepted,'accepted',{studentID:'otherStudent'});
 await no(withdraw());
 await application(accepted,'accepted');
 await ok(withdraw());
 assert.equal((await ok(read('student','applications/'+competing))).get('status'),'withdrawn');
 assert.equal((await ok(read('publisher','offerSeatCounts/listing'))).get('count'),0);
});

function rejectExpired(id,{uid='publisher',event=true,note=true,seat=true,count=-1,patch={}}={}) {
 const client=db(uid),batch=writeBatch(client),fields=decisionPayload(id,'rejected',uid);
 batch.update(doc(client,'applications/'+id),{status:'rejected',offerSeatReserved:false,updatedAt:serverTimestamp(),...patch});
 if(event) batch.set(doc(client,'applicationEvents/'+fields.eventID),fields.event);
 if(note) batch.set(doc(client,'users/student/notifications/'+fields.eventID),fields.note);
 if(seat) batch.set(doc(client,'offerSeatCounts/cleanup-expiry'),{applicationID:id,count:increment(count),updatedAt:serverTimestamp()},{merge:true});
 return batch.commit();
}

test('owner rejects an expired unanswered offer atomically and releases its reserved seat exactly once',async()=>{
 await seed({
  'opportunities/cleanup-expiry':{id:'cleanup-expiry',publisherID:'publisher',title,status:'published',capacity:1},
  'offerSeatCounts/cleanup-expiry':{applicationID:'cleanup-expired',count:1,updatedAt:stamp}
 });
 await application('cleanup-expired','offered',{opportunityID:'cleanup-expiry',offer:{...offer,responseDeadline:stamp},offerSeatReserved:true});
 for(const uid of ['student','otherPublisher','coordinator','supervisor','suspended']) {
  await no(rejectExpired('cleanup-expired',{uid}));
 }
 await no(rejectExpired('cleanup-expired',{event:false}));
 await no(rejectExpired('cleanup-expired',{note:false}));
 await no(rejectExpired('cleanup-expired',{seat:false}));
 await no(rejectExpired('cleanup-expired',{count:0}));
 await no(rejectExpired('cleanup-expired',{count:-2}));
 await no(rejectExpired('cleanup-expired',{patch:{studentID:'otherStudent'}}));
 await ok(rejectExpired('cleanup-expired'));
 assert.equal((await ok(read('student','applications/cleanup-expired'))).data().status,'rejected');
 assert.equal((await ok(read('publisher','offerSeatCounts/cleanup-expiry'))).data().count,0);
 await ok(read('student','users/student/notifications/cleanup-expired_rejected'));
 await no(rejectExpired('cleanup-expired'));
});

test('cleanup cannot reject unexpired or accepted offers; legacy expiry does not need another seat release',async()=>{
 for(const [id,status,deadline] of [
  ['cleanup-future','offered',offer.responseDeadline],['cleanup-accepted','accepted',stamp]
 ]) {
  await application(id,status,{offer:{...offer,responseDeadline:deadline},offerSeatReserved:true});
  await no(rejectExpired(id,{seat:false}));
 }
 await application('cleanup-legacy','offered',{offer:{...offer,responseDeadline:stamp},offerSeatReserved:false});
 await ok(rejectExpired('cleanup-legacy',{seat:false}));
});


test('acceptance preserves fractional published timestamps exactly', async()=>{
 const opportunityID='fractional-placement', id='student_'+opportunityID;
 const fractional=Timestamp.fromMillis(1800000000988);
 const preciseStages=stages.map(s=>({...s,dueDate:fractional}));
 await seed({
  ['opportunities/'+opportunityID]:{id:opportunityID,publisherID:'publisher',title,status:'published',capacity:1},
  'journeyTemplates/A_v1':{id:'A_v1',version:1,publishedAt:stamp,cohortID:'A',stages:preciseStages}
 });
 await application(id,'offered',{opportunityID,offer,offerSeatReserved:true});
 const original=stages.map(s=>s.dueDate);
 try {
  // A Date round-trip can move a timestamp by a fraction of a microsecond.
  stages.forEach(s=>{s.dueDate=new Timestamp(fractional.seconds,fractional.nanoseconds-84)});
  await no(respond(id,'accepted',{opportunityID}));
  stages.forEach(s=>{s.dueDate=fractional});
  await ok(respond(id,'accepted',{opportunityID}));
  const milestone=(await read('student','milestones/'+id+'_stage_0')).data();
  assert.ok(milestone.dueAt.isEqual(fractional));
 } finally {
  stages.forEach((s,i)=>{s.dueDate=original[i]});
  await seed({'journeyTemplates/A_v1':{id:'A_v1',version:1,publishedAt:stamp,cohortID:'A',stages}});
 }
});

test('Home reads only the signed-in student’s offered applications', async () => {
  await application('home-offer', 'offered', {offer});
  await application('home-pending', 'submitted');
  await application('home-other', 'offered', {studentID: 'another-student', offer});
  const applications = collection(db('student'), 'applications');
  const offers = uid => query(applications, where('studentID', '==', uid), where('status', '==', 'offered'));
  const result = await ok(getDocs(offers('student')));
  assert.ok(result.docs.some(d => d.id === 'home-offer'));
  assert.ok(result.docs.every(d => d.data().status === 'offered' && d.data().studentID === 'student'));
  await no(getDocs(offers('another-student')));

});

test('a delegated contact can offer on a selected posting with their own audit identity',async()=>{
 await seed({'opportunities/listing':{id:'listing',publisherID:'publisher',title,status:'published',capacity:100,contactIDs:['otherPublisher']}});
 await application('backup','shortlisted');
 await ok(decide('backup','offered',{uid:'otherPublisher'}));
 const event=await ok(read('student','applicationEvents/backup_offered'));
 assert.equal(event.get('actorID'),'otherPublisher');
});

test('new projects inherit exactly the organisation contacts on the accepted posting',async()=>{
 const opportunityID='team',id='student_team';
 await seed({'opportunities/team':{id:opportunityID,publisherID:'publisher',contactIDs:['otherPublisher'],title,status:'published',capacity:1}});
 await application(id,'submitted',{opportunityID});
 await ok(decide(id,'offered',{opportunityID}));
 await no(respond(id,'accepted',{opportunityID}));
 await no(respond(id,'accepted',{opportunityID,projectPatch:{industryPartnerIDs:['publisher','otherPublisher','outsider']}}));
 await ok(respond(id,'accepted',{opportunityID,projectPatch:{industryPartnerIDs:['publisher','otherPublisher']}}));
 await ok(read('otherPublisher','projects/opportunity_team'));
});
