import {readFile} from 'node:fs/promises';
import {before, beforeEach, after, test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment, assertSucceeds as ok, assertFails as no} from '@firebase/rules-unit-testing';
import {doc, setDoc, getDoc, writeBatch, serverTimestamp, Timestamp, Bytes} from 'firebase/firestore';
let env;
const db = uid => env.authenticatedContext(uid).firestore();
const fields = [{title:'Scope',type:'text',isRequired:true},{title:'Notes',type:'text',isRequired:false},{title:'Evidence',type:'pdf',isRequired:false}];
const responses = [{title:'Scope',type:'text',text:'Build a prototype'},{title:'Notes',type:'text',text:''},{title:'Evidence',type:'pdf',text:''}];
async function seed(records) {
 await env.withSecurityRulesDisabled(async c => {
  for (const [path,data] of Object.entries(records)) await setDoc(doc(c.firestore(),path),data);
 });
}
before(async()=>{
 const [host,port] = process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env = await initializeTestEnvironment({projectId:'demo-ufuq-stage-fields',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules', 'utf8')}});
});
after(async()=>{await env?.cleanup();});
beforeEach(async()=>{
 await env.clearFirestore();
 await seed({
  'users/s':{status:'active',roles:['student']},
  'users/ip':{status:'active',roles:['industryPartner'],displayName:'Partner'},
  'users/t':{status:'active',roles:['supervisor']},
  'studentEnrollments/s_c':{studentID:'s',cohortID:'c',status:'active'},
  'supervisorParticipations/t_c':{supervisorID:'t',cohortID:'c',status:'active'},
  'projects/p':{cohortID:'c',journeyTemplateID:'template',status:'active',studentIDs:['s'],supervisorIDs:['t'],industryPartnerIDs:['ip']},
  'journeyTemplates/template':{stages:[{stage:'launch',submissionRequirements:fields}]},
  'milestones/m':{id:'m',projectID:'p',studentID:'s',stage:'launch',stageIndex:0,status:'inProgress',reviewerID:'t'}
 });
});
function submit(id='r1',version=1,previous=null,answers=responses,hasPDF=false,feedbackRecorded=false,prerequisiteMilestoneID=null) {
 const client=db('s'), batch=writeBatch(client);
 batch.update(doc(client,'milestones/m'),{status:'pendingReview',currentSubmissionID:id,currentVersion:version,feedbackRecorded});
 const sub={id,projectID:'p',milestoneID:'m',studentID:'s',version,
  ...(previous?{previousSubmissionID:previous}:{}),...(prerequisiteMilestoneID?{prerequisiteMilestoneID,launchMilestoneID:'launch'}:{}),completedWork:'',individualContribution:'',nextAction:'',
  images:[],createdAt:serverTimestamp(),submittedAt:serverTimestamp(),evidence:[],
  ...(answers===null?{}:{fieldResponses:answers})};
 if(hasPDF) {
  sub.evidence=[{id,storagePath:'launchProposalPDFs/'+id,fileName:'Evidence.pdf',contentType:'application/pdf',byteCount:4,uploadedBy:'s',uploadedAt:Timestamp.fromMillis(1000)}];
  batch.set(doc(client,'launchProposalPDFs/'+id),{encryptedURL:'https://res.cloudinary.com/test/raw/upload/v123/launch-proposals/'+id+'.json',key:Bytes.fromUint8Array(new Uint8Array(32))});
 }
 batch.set(doc(client,'progressSubmissions/'+id),sub);
 return batch.commit();
}
function approvePartner(sid='r1') {
 return setDoc(doc(db('ip'),'partnerProjectDecisions/'+sid),{
  id:sid,submissionID:sid,milestoneID:'m',projectID:'p',studentID:'s',partnerID:'ip',partnerName:'Partner',
  kind:'proposalApproval',feedback:'',proposalMilestoneID:'m',createdAt:serverTimestamp()
 });
}
function approveSupervisor(sid='r1',reviewPatch={}) {
 const client=db('t'),batch=writeBatch(client);
 batch.update(doc(client,'milestones/m'),{status:'approved',approvedAt:serverTimestamp()});
 batch.set(doc(client,'submissionReviews/'+sid),{id:sid,submissionID:sid,reviewerID:'t',decision:'approved',feedback:'',requestedChanges:[],verifiedSkills:[],createdAt:serverTimestamp(),...reviewPatch});
 return batch.commit();
}
test('optional text and PDF can be omitted; required text cannot be blank or forged',async()=>{
 await no(submit('bad',1,null,[{...responses[0],text:' \n '},...responses.slice(1)]));
 await no(submit('bad',1,null,[{...responses[0],title:'Optional now'},...responses.slice(1)]));
 await no(submit('bad',1,null,responses.slice(1)));
 await no(submit('missing-fields',1,null,null));
 await no(submit('bad',1,null,[...responses.slice(0,1),{...responses[1],text:'a'.repeat(5001)},responses[2]]));
 await ok(submit());
});
test('required PDF is enforced from the pinned template',async()=>{
 await seed({'journeyTemplates/template':{stages:[{stage:'launch',submissionRequirements:fields.map(f=>({...f,isRequired:true}))}]}});
 const answers=responses.map(f=>f.type==='text'?{...f,text:'Required answer'}:f);
 await no(submit('missing',1,null,answers));
 await ok(submit('with-pdf',1,null,answers,true));
});
test('pending submission edits create immutable linked revisions; stale approvals fail',async()=>{
 await ok(submit());
 await no(submit('r2',2,'wrong'));
 await ok(submit('r2',2,'r1'));
 assert.equal((await getDoc(doc(db('s'),'progressSubmissions/r1'))).data().version,1);
 await no(setDoc(doc(db('s'),'progressSubmissions/r1'),{fieldResponses:responses},{merge:true}));
 await no(approvePartner('r1'));
 await no(approveSupervisor('r1'));
 await ok(approvePartner('r2'));
 await no(submit('r3',3,'r2'));
});
test('supervisor approval locks student editing',async()=>{
 await ok(submit());await ok(approveSupervisor());await no(submit('r2',2,'r1'));
});
test('partner approval locks student editing before academic review',async()=>{
 await ok(submit());await ok(approvePartner());await no(submit('r2',2,'r1'));
});

test('eight configured fields with a PDF remain within rule limits',async()=>{
 const many=Array.from({length:7},(_,i)=>({title:'Question '+i,type:'text',isRequired:i===0}));
 many.push({title:'PDF',type:'pdf',isRequired:true});
 await seed({'journeyTemplates/template':{stages:[{stage:'launch',submissionRequirements:many}]}});
 await ok(submit('eight',1,null,many.map(f=>({title:f.title,type:f.type,text:f.type==='text'?'Answer':''})),true));
});

test('editing cannot forge feedback or submit a reflection with legacy proposal linkage',async()=>{
 await ok(submit());
 await no(submit('forged',2,'r1',responses,false,true));
 await ok(submit('r2',2,'r1'));
 await seed({'milestones/reflection':{projectID:'p',studentID:'s',stage:'orbit',status:'upcoming',reviewerID:'t'}});
 const client=db('s'),batch=writeBatch(client);
 batch.update(doc(client,'milestones/reflection'),{status:'pendingReview',currentSubmissionID:'reflection-sub',currentVersion:1});
 batch.set(doc(client,'progressSubmissions/reflection-sub'),{id:'reflection-sub',projectID:'p',studentID:'s',milestoneID:'reflection',version:1,
  launchMilestoneID:'m',completedWork:'Done',nextAction:'Next',individualContribution:'Me',images:[],evidence:[],createdAt:serverTimestamp(),submittedAt:serverTimestamp()});
 await no(batch.commit());
});

test('student and assigned supervisor can check an absent review for an owned submission',async()=>{
 await ok(submit());
 for(const uid of ['s','t']) {
  const missing=await ok(getDoc(doc(db(uid),'submissionReviews/r1')));
  assert.equal(missing.exists(),false);
 }
});
test('missing review checks do not reveal another student or partner academic data',async()=>{
 await ok(submit());
 await seed({'users/other':{status:'active',roles:['student']},
  'studentEnrollments/other_c':{studentID:'other',cohortID:'c',status:'active'}});
 await no(getDoc(doc(db('other'),'submissionReviews/r1')));
 await no(getDoc(doc(db('ip'),'submissionReviews/r1')));
 await no(getDoc(doc(db('s'),'submissionReviews/no-submission')));
});
test('reflection PDF can be saved repeatedly before review, with absent historical reviews',async()=>{
 await seed({'journeyTemplates/template':{stages:[{stage:'checkpoint',submissionRequirements:fields}]},
  'milestones/m':{id:'m',projectID:'p',studentID:'s',stage:'checkpoint',stageIndex:0,status:'inProgress',reviewerID:'t'},
  'milestones/prior':{projectID:'p',studentID:'s',stage:'firstContact',status:'pendingReview',reviewerID:'t'}});
 const launch={projectID:'p',studentID:'s',stage:'launch',status:'approved',currentSubmissionID:'proposal'};
 const receipt={projectID:'p',studentID:'s',kind:'proposalApproval',milestoneID:'launch',submissionID:'proposal'};
 await seed({'milestones/launch':launch});
 await no(submit('r1',1,null,responses,true,false,'prior'));
 await seed({'partnerProjectDecisions/proposal':receipt,'milestones/launch':{...launch,status:'pendingReview'}});
 await no(submit('r1',1,null,responses,true,false,'prior'));
 await seed({'milestones/launch':launch});
 await ok(submit('r1',1,null,responses,true,false,'prior'));
 await ok(submit('r2',2,'r1',responses,true,false,'prior'));
 // The save transaction checks the first revision for legacy feedback proof.
 const missing=await ok(getDoc(doc(db('s'),'submissionReviews/r1')));
 assert.equal(missing.exists(),false);
 await ok(submit('r3',3,'r2',responses,true,false,'prior'));
 assert.equal((await getDoc(doc(db('s'),'milestones/m'))).data().currentVersion,3);
 await ok(getDoc(doc(db('s'),'launchProposalPDFs/r3')));
});

test('live verified-skill approval support remains available and validated',async()=>{
 await ok(submit());
 await no(approveSupervisor('r1',{verifiedSkills:['madeUpSkill']}));
 await ok(approveSupervisor('r1',{verifiedSkills:['communication','technology']}));
 await no(submit('r2',2,'r1'));
});
test('live requested-change feedback remains available with revision editing',async()=>{
 await ok(submit());
 const client=db('t'),batch=writeBatch(client);
 batch.update(doc(client,'milestones/m'),{status:'changesRequested',feedbackRecorded:true});
 batch.set(doc(client,'submissionReviews/r1'),{id:'r1',submissionID:'r1',reviewerID:'t',decision:'changesRequested',
  feedback:'Please clarify the scope.',requestedChanges:['Add the project objectives.'],verifiedSkills:[],createdAt:serverTimestamp()});
 await ok(batch.commit());
 await ok(submit('r2',2,'r1',responses,false,true));
});
