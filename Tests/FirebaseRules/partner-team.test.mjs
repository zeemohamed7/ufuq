import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,query,where,writeBatch,setDoc,updateDoc,serverTimestamp} from 'firebase/firestore';
let env;
const db=uid=>env.authenticatedContext(uid).firestore();
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 assert.equal(host,'127.0.0.1');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-team',firestore:{host,port:Number(port),rules:await readFile('../../firestore.rules','utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  const admin=ctx.firestore(), batch=writeBatch(admin);
  for(const id of ['old','next','other','third','c']){
   batch.set(doc(admin,'users',id),{id,roles:[id==='c'?'coordinator':'industryPartner'],status:'active'});
   if(id!=='c') batch.set(doc(admin,'industryPartnerRegistrations',id),{id,status:'approved',organizationName:id==='other'?'Other':'Palm'});
  }
  batch.set(doc(admin,'coordinatorAccess/c'),{cohortIDs:['spring']});
  for(let i=0;i<15;i++)batch.set(doc(admin,'opportunities','l'+i),{id:'l'+i,publisherID:'old',status:'draft'});
  batch.set(doc(admin,'projects/p'),{id:'p',studentIDs:['student'],supervisorIDs:[],cohortID:'spring',industryPartnerIDs:['old'],status:'active'});
  batch.set(doc(admin,'applications/a'),{opportunityID:'l0',studentID:'student',status:'submitted'});
  await batch.commit();
 });
});
after(async()=>env?.cleanup());
function change(action,targetID,contactIDs,{actorID='c',extra={}}={}){
 const client=db(actorID),batch=writeBatch(client), op=doc(collection(client,'partnerOrganisationChanges'));
 const ownerID=action==='transfer'?targetID:'old',team=[ownerID,...contactIDs];
 batch.set(op,{action,actorID,targetID,ownerID,contactIDs,sourceID:'old',createdAt:serverTimestamp()});
 for(const uid of new Set(['old',targetID,...contactIDs])){
  batch.set(doc(client,'partnerMemberships',uid),{ownerID:team.includes(uid)?ownerID:uid,contactIDs:team.includes(uid)?contactIDs:[],changeID:op.id});
 }
 for(let i=0;i<15;i++)batch.update(doc(client,'opportunities','l'+i),{publisherID:ownerID,contactIDs,partnerChangeID:op.id,...extra});
 batch.update(doc(client,'projects/p'),{industryPartnerIDs:team,partnerChangeID:op.id});
 if(action==='transfer'){
  batch.update(doc(client,'users/old'),{status:'suspended',updatedAt:serverTimestamp(),partnerAccessOperationID:op.id});
  batch.set(doc(client,'partnerAccountAccessOperations',op.id),{id:op.id,actorID,targetUID:'old',fromStatus:'active',toStatus:'suspended',createdAt:serverTimestamp()});
 }
 return batch.commit();
}
test('coordinator links approved peers with a single Firestore batch',async()=>{
 const c=db('c');
 await ok(getDoc(doc(c,'partnerMemberships/old')));
 await ok(getDocs(query(collection(c,'opportunities'),where('publisherID','in',['old','next']))));
 await no(change('add','next',['next'],{actorID:'old'}));
 await no(change('add','other',['other']));
 await no(change('add','next',['next','other']));
 await no(change('add','next',['next'],{extra:{title:'forged'}}));
 await ok(change('add','next',['next']));
 await ok(getDoc(doc(db('next'),'applications/a')));
 await ok(getDoc(doc(db('next'),'projects/p')));
 await no(getDoc(doc(db('other'),'projects/p')));
 await ok(change('add','third',['next','third']));
 await ok(change('remove','next',['third']));
 await no(getDoc(doc(db('next'),'applications/a')));
 await no(getDoc(doc(db('next'),'projects/p')));
 await ok(change('transfer','third',[]));
 await no(getDoc(doc(db('old'),'projects/p')));
 await ok(getDoc(doc(db('third'),'projects/p')));
 await no(updateDoc(doc(c,'projects/p'),{industryPartnerIDs:['other']}));
});

test('completion requires every approved academic stage and individual final receipt',async()=>{
 const stages=['launch','orbit','firstContact','checkpoint','alignment','finalOrbit','landing'];
 await env.withSecurityRulesDisabled(async ctx=>{
  const admin=ctx.firestore(), batch=writeBatch(admin);
  batch.set(doc(admin,'users/mentor'),{roles:['industryPartner'],status:'active'});
  batch.set(doc(admin,'projects/team'),{id:'team',opportunityID:'offer',status:'active',studentIDs:['a','b'],supervisorIDs:[],industryPartnerIDs:['mentor'],cohortID:'spring',journeyTemplateID:'t'});
  batch.set(doc(admin,'journeyTemplates/t'),{id:'t',cohortID:'spring',publishedAt:new Date(),stages:stages.map(stage=>({stage}))});
  for(const studentID of ['a','b']){
   const key=i=>studentID+'_offer_stage_'+i;
   stages.forEach((stage,i)=>batch.set(doc(admin,'milestones',key(i)),{
    id:key(i),studentID,stage,stageIndex:i,projectID:'team',currentSubmissionID:key(i)+'v1',
    status:i===3?'notApplicable':i===5&&studentID==='b'?'pendingReview':'approved'
   }));
   for(const i of [0,6])batch.set(doc(admin,'partnerProjectDecisions',key(i)+'v1'),{
    submissionID:key(i)+'v1',projectID:'team',studentID,milestoneID:key(i),proposalMilestoneID:key(0),kind:i===0?'proposalApproval':'finalSignOff'
   });
  }
  await batch.commit();
 });
 const client=db('mentor'), project=doc(client,'projects/team');
 const proof=uid=>doc(client,'projects/team/completionProofs/'+uid);
 const signed=(uid,ids,complete)=>updateDoc(project,{lastSignOffID:uid+'_offer_stage_6v1',signedStudentIDs:ids,...(complete?{status:'completed',completedAt:serverTimestamp()}:{})});
 await no(updateDoc(project,{status:'completed',completedAt:serverTimestamp()}));
 await no(setDoc(proof('a'),{count:7}));
 await no(setDoc(doc(db('other'),'projects/team/completionProofs/a'),{count:4}));
 await ok(getDoc(proof('a')));
 await ok(setDoc(proof('a'),{count:4}));
 await ok(setDoc(proof('a'),{count:7}));
 await no(signed('a',['a','b'],true));
 await no(signed('a',['a'],true));
 await ok(signed('a',['a'],false));
 await ok(setDoc(proof('b'),{count:4}));
 await no(setDoc(proof('b'),{count:7}));
 await no(signed('b',['a','b'],true));
 await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'milestones/b_offer_stage_5'),{status:'approved'}));
 await ok(setDoc(proof('b'),{count:7}));
 await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'milestones/b_offer_stage_6'),{currentSubmissionID:'changed'}));
 await no(signed('b',['a','b'],true));
 await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'milestones/b_offer_stage_6'),{currentSubmissionID:'b_offer_stage_6v1'}));
 await ok(signed('b',['a','b'],true));
 assert.equal((await getDoc(project)).get('status'),'completed');
});
