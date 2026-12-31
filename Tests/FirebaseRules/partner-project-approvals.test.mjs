import {readFile} from 'node:fs/promises';
import {before, beforeEach, after, test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment, assertSucceeds as ok, assertFails as no} from '@firebase/rules-unit-testing';
import {doc, getDoc, getDocs, collection, setDoc, updateDoc, deleteDoc, Timestamp, serverTimestamp, writeBatch} from 'firebase/firestore';
let env;
const db = uid => env.authenticatedContext(uid).firestore();
const read = (uid, path) => getDoc(doc(db(uid), path));
const stamp = Timestamp.fromMillis(1000);
const receipt = (kind = 'proposalApproval', patch = {}) => ({
 id: kind === 'proposalApproval' ? 'launch-sub' : 'demo-sub',
 submissionID: kind === 'proposalApproval' ? 'launch-sub' : 'demo-sub',
 milestoneID: kind === 'proposalApproval' ? 'launch' : 'demo',
 projectID:'p',studentID:'s',partnerID:'ip',partnerName:'Partner Reviewer',kind,
 feedback:'Reviewed delivery',proposalMilestoneID:'launch',createdAt:serverTimestamp(),...patch
});
async function seed(records) {
 await env.withSecurityRulesDisabled(async c => {
  for (const [path, data] of Object.entries(records)) await setDoc(doc(c.firestore(),path),data);
 });
}
before(async()=>{
 const [host,port] = process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env = await initializeTestEnvironment({projectId:'demo-ufuq-partner-approvals',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules', 'utf8')}});
});
after(async()=>{await env?.cleanup();});
beforeEach(async()=>{
 await env.clearFirestore();
 await seed({
  'users/s':{status:'active',roles:['student'],displayName:'Student'},
  'users/peer':{status:'active',roles:['student'],displayName:'Peer'},
  'users/ip':{status:'active',roles:['industryPartner'],displayName:'Partner Reviewer'},
  'users/other':{status:'active',roles:['industryPartner'],displayName:'Other'},
  'users/t':{status:'active',roles:['supervisor'],displayName:'Supervisor'},
  'users/c':{status:'active',roles:['coordinator'],displayName:'Coordinator'},
  'coordinatorAccess/c':{cohortIDs:['cohort']},
  'supervisorParticipations/t_cohort':{supervisorID:'t',cohortID:'cohort',status:'active'},
  'studentEnrollments/s_cohort':{studentID:'s',cohortID:'cohort',status:'active'},
  'studentEnrollments/peer_cohort':{studentID:'peer',cohortID:'cohort',status:'active'},
  'projects/p':{cohortID:'cohort',status:'active',studentIDs:['s','peer'],supervisorIDs:['t'],industryPartnerIDs:['ip']},
  'milestones/launch':{projectID:'p',studentID:'s',stage:'launch',status:'pendingReview',currentSubmissionID:'launch-sub',reviewerID:'t'},
  'milestones/demo':{projectID:'p',studentID:'s',stage:'landing',status:'approved',currentSubmissionID:'demo-sub',reviewerID:'t'},
  'milestones/reflection':{projectID:'p',studentID:'s',stage:'orbit',status:'pendingReview',currentSubmissionID:'reflection-sub',reviewerID:'t'},
  'progressSubmissions/launch-sub':{id:'launch-sub',projectID:'p',studentID:'s',milestoneID:'launch',submittedAt:stamp},
  'progressSubmissions/demo-sub':{id:'demo-sub',projectID:'p',studentID:'s',milestoneID:'demo',submittedAt:stamp},
  'progressSubmissions/reflection-sub':{id:'reflection-sub',projectID:'p',studentID:'s',milestoneID:'reflection',submittedAt:stamp},
  'launchProposalPDFs/launch-sub':{data:'encrypted'},'launchProposalPDFs/demo-sub':{data:'encrypted'},
  'launchProposalPDFs/reflection-sub':{data:'private'},
  'submissionReviews/launch-sub':{submissionID:'launch-sub',feedback:'Private academic feedback'}
 });
});
test('assigned partner reads current proposal and demo, but not reflection or academic feedback',async()=>{
 for(const id of ['launch-sub','demo-sub']) {
  await ok(read('ip','progressSubmissions/'+id));await ok(read('ip','launchProposalPDFs/'+id));
 }
 await no(read('ip','progressSubmissions/reflection-sub'));
 await no(read('ip','launchProposalPDFs/reflection-sub'));
 await no(read('ip','submissionReviews/launch-sub'));
 await no(getDocs(collection(db('ip'),'progressSubmissions')));
 await no(read('other','launchProposalPDFs/launch-sub'));
});
test('partner approval is immutable, attributed and separate from academic status',async()=>{
 await ok(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
 await no(updateDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),{feedback:'changed'}));
 await no(deleteDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub')));
 for(const uid of ['s','ip','t','c']) await ok(read(uid,'partnerProjectDecisions/launch-sub'));
 await no(read('peer','partnerProjectDecisions/launch-sub'));
 await no(read('other','partnerProjectDecisions/launch-sub'));
 assert.equal((await ok(read('t','milestones/launch'))).data().status,'pendingReview');
 await no(updateDoc(doc(db('ip'),'milestones/launch'),{status:'approved',approvedAt:serverTimestamp()}));
 await no(setDoc(doc(db('ip'),'submissionReviews/demo-sub'),{decision:'approved'}));
});
test('students, supervisors, coordinators and unassigned partners cannot make partner decisions',async()=>{
 for(const uid of ['s','peer','t','c','other']) await no(setDoc(doc(db(uid),'partnerProjectDecisions/launch-sub'),receipt('proposalApproval',{partnerID:uid,partnerName:{s:'Student',peer:'Peer',t:'Supervisor',c:'Coordinator',other:'Other'}[uid]})));
 // An account with both roles still cannot approve its own work.
 await seed({'users/s':{status:'active',roles:['student','industryPartner'],displayName:'Student'},
             'projects/p':{cohortID:'cohort',status:'active',studentIDs:['s'],supervisorIDs:[],industryPartnerIDs:['s']}});
 await no(setDoc(doc(db('s'),'partnerProjectDecisions/launch-sub'),receipt('proposalApproval',{partnerID:'s',partnerName:'Student'})));
});
test('partner cannot forge identity, revision links, feedback size, timestamp or extra fields',async()=>{
 for(const patch of [{partnerID:'other'},{partnerName:'Forged'},{studentID:'peer'},{projectID:'other'},
  {milestoneID:'demo'},{submissionID:'demo-sub'},{id:'wrong'},{proposalMilestoneID:'reflection'},
  {feedback:'x'.repeat(2001)},{createdAt:stamp},{status:'approved'}]) {
  await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt('proposalApproval',patch)));
 }
});
test('final sign-off requires current proposal approval and academic demo approval',async()=>{
 const ref=doc(db('ip'),'partnerProjectDecisions/demo-sub');
 await no(setDoc(ref,receipt('finalSignOff')));
 await ok(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
 await no(setDoc(ref,receipt('finalSignOff')));
 await seed({'milestones/demo':{projectID:'p',studentID:'s',stage:'landing',status:'pendingReview',currentSubmissionID:'demo-sub'}});
 await no(setDoc(ref,receipt('finalSignOff')));
 await seed({'milestones/demo':{projectID:'p',studentID:'s',stage:'landing',status:'approved',currentSubmissionID:'demo-sub'}});
 await no(setDoc(ref,receipt('finalSignOff')));
 await seed({'milestones/launch':{projectID:'p',studentID:'s',stage:'launch',status:'approved',currentSubmissionID:'launch-sub',reviewerID:'t'}});
 await ok(setDoc(ref,receipt('finalSignOff')));
 await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt('finalSignOff',{id:'launch-sub',submissionID:'launch-sub',milestoneID:'launch'})));
});
test('old revision approval cannot authorize final sign-off or expose superseded PDFs',async()=>{
 await ok(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
 await seed({'milestones/launch':{projectID:'p',studentID:'s',stage:'launch',status:'pendingReview',currentSubmissionID:'new-launch'},
  'progressSubmissions/new-launch':{id:'new-launch',projectID:'p',studentID:'s',milestoneID:'launch',submittedAt:stamp}});
 await no(read('ip','launchProposalPDFs/launch-sub'));
 await no(read('ip','progressSubmissions/launch-sub'));
 await no(setDoc(doc(db('ip'),'partnerProjectDecisions/demo-sub'),receipt('finalSignOff')));
 await ok(read('s','partnerProjectDecisions/launch-sub'));
});
test('revoking partner membership or suspending partner immediately blocks reads and decisions',async()=>{
 await seed({'users/ip':{status:'suspended',roles:['industryPartner'],displayName:'Partner Reviewer'}});
 await no(read('ip','launchProposalPDFs/launch-sub'));
 await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
 await seed({'users/ip':{status:'active',roles:['industryPartner'],displayName:'Partner Reviewer'},
  'projects/p':{cohortID:'cohort',status:'active',studentIDs:['s'],supervisorIDs:['t'],industryPartnerIDs:[]}});
 await no(read('ip','partnerProjectDecisions/launch-sub'));
 await no(read('ip','launchProposalPDFs/launch-sub'));
 await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
});
test('removing the student or revoking enrollment blocks partner evidence and approval',async()=>{
 await seed({'studentEnrollments/s_cohort':{studentID:'s',cohortID:'cohort',status:'inactive'}});
 await no(read('ip','launchProposalPDFs/launch-sub'));
 await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
 await seed({'studentEnrollments/s_cohort':{studentID:'s',cohortID:'cohort',status:'active'},
  'projects/p':{cohortID:'cohort',status:'active',studentIDs:['peer'],supervisorIDs:['t'],industryPartnerIDs:['ip']}});
 await no(read('ip','launchProposalPDFs/launch-sub'));
 await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
});

test('supervisor can distinguish pending partner approval and loses receipt access after assignment revocation',async()=>{
 await ok(read('t','partnerProjectDecisions/launch-sub'));
 await ok(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
 const result=await ok(read('t','partnerProjectDecisions/launch-sub'));
 assert.equal(result.data().partnerID,'ip');
 assert.equal(result.data().kind,'proposalApproval');
 await seed({'supervisorParticipations/t_cohort':{supervisorID:'t',cohortID:'cohort',status:'inactive'}});
 await no(read('t','partnerProjectDecisions/launch-sub'));
 await seed({'supervisorParticipations/t_cohort':{supervisorID:'t',cohortID:'cohort',status:'active'},
  'projects/p':{cohortID:'cohort',status:'active',studentIDs:['s'],supervisorIDs:[],industryPartnerIDs:['ip']}});
 await no(read('t','partnerProjectDecisions/launch-sub'));
});

async function notify(actor, path, data, recipientID, id, title, message, recordID = 'p', update = false) {
  const client = db(actor);
  const batch = writeBatch(client);
  const target = doc(client, path);
  if (update) batch.update(target, data);
  else batch.set(target, data);
  batch.set(doc(client, 'users/' + recipientID + '/notifications/' + id), {
    id, recipientID, title, message, recordID, createdAt: serverTimestamp(), readAt: null,
    ...(recordID === 'p' ? {blockerID: 'b', destination: 'blockerMessage'} : {destination: 'submission'})
  });
  return batch.commit();
}

test('partner decisions notify the student or supervisor and exclude teammates', async () => {
  const approve = recipient => notify('ip', 'partnerProjectDecisions/launch-sub', receipt(),
    recipient, 'launch-sub_partnerApproved', 'Partner approved proposal',
    'Partner Reviewer approved your project proposal.', 'launch');
  await no(approve('peer'));
  await ok(approve('s'));
  await no(notify('ip', 'partnerProjectDecisions/demo-sub', receipt('finalSignOff'),
    't', 'demo-sub_partnerSignedOff', 'Partner final sign-off',
    'Partner Reviewer signed off on the final delivery.', 'demo'));
  await seed({'milestones/launch':{projectID:'p',studentID:'s',stage:'launch',status:'approved',currentSubmissionID:'launch-sub',reviewerID:'t'}});
  await ok(notify('ip', 'partnerProjectDecisions/demo-sub', receipt('finalSignOff'),
    't', 'demo-sub_partnerSignedOff', 'Partner final sign-off',
    'Partner Reviewer signed off on the final delivery.', 'demo'));
});

test('blocker alerts follow report, escalation and resolution and exclude teammates', async () => {
  await seed({'cohorts/cohort': {createdBy: 'c'}});
  const path = 'projects/p/blockers/b';
  const report = recipient => notify('s', path,
    {studentID: 's', id: 'b', text: 'Issue', createdAt: serverTimestamp(), status: 'open'},
    recipient, 'p_b_reported', 'Blocker reported', 'A student reported a blocker.');
  await no(report('peer'));
  await ok(report('t'));
  await ok(notify('t', path, {escalated: true, escalatedBy: 't', escalatedAt: serverTimestamp()},
    'c', 'p_b_escalated', 'Blocker escalated', 'A blocker was escalated for review.', 'p', true));
  await ok(notify('c', path, {status: 'resolved', resolvedBy: 'c', resolvedAt: serverTimestamp()},
    's', 'p_b_resolved', 'Blocker resolved', 'A reported blocker was marked as resolved.', 'p', true));
});

test('completed project accepts a late proposal receipt before final sign-off without reopening academic work', async () => {
  const project = {cohortID:'cohort',status:'completed',studentIDs:['s','peer'],supervisorIDs:['t'],industryPartnerIDs:['ip']};
  const launch = {projectID:'p',studentID:'s',stage:'launch',status:'approved',currentSubmissionID:'launch-sub',reviewerID:'t'};
  await seed({'projects/p':project, 'milestones/launch':launch});
  const partner = db('ip');
  const proposal = doc(partner, 'partnerProjectDecisions/launch-sub');
  const final = doc(partner, 'partnerProjectDecisions/demo-sub');
  await no(setDoc(final, receipt('finalSignOff')));
  await no(setDoc(doc(db('other'), proposal.path), receipt('proposalApproval', {partnerID:'other', partnerName:'Other'})));
  const batch = writeBatch(partner);
  batch.set(proposal, receipt());
  const id = 'launch-sub_partnerApproved';
  for (const recipientID of ['s','t']) {
    batch.set(doc(partner, 'users/'+recipientID+'/notifications/'+id), {
      id, recipientID, title:'Partner approved proposal', destination:'submission', recordID:'launch',
      message:'Partner Reviewer approved '+(recipientID === 's' ? 'your' : 'the')+' project proposal.',
      createdAt:serverTimestamp(), readAt:null
    });
  }
  await ok(batch.commit());
  await no(setDoc(proposal, receipt()));
  await ok(setDoc(final, receipt('finalSignOff')));
  await env.withSecurityRulesDisabled(async context => {
    const store = context.firestore();
    assert.deepEqual((await getDoc(doc(store,'projects/p'))).data(), project);
    assert.deepEqual((await getDoc(doc(store,'milestones/launch'))).data(), launch);
  });
});

test('cancelled projects cannot receive outstanding partner approvals', async () => {
  await seed({'projects/p':{cohortID:'cohort',status:'cancelled',studentIDs:['s'],supervisorIDs:['t'],industryPartnerIDs:['ip']}});
  await no(setDoc(doc(db('ip'),'partnerProjectDecisions/launch-sub'),receipt()));
});

test('direct client project closure is denied for all roles and completed projects preserve historical read access', async () => {
  await ok(setDoc(doc(db('ip'), 'partnerProjectDecisions/launch-sub'), receipt()));
  await seed({'milestones/launch':{projectID:'p',studentID:'s',stage:'launch',status:'approved',currentSubmissionID:'launch-sub',reviewerID:'t'}});
  await ok(setDoc(doc(db('ip'), 'partnerProjectDecisions/demo-sub'), receipt('finalSignOff')));

  // No client role may directly update projects/{id}.status to completed (server-authoritative only).
  for (const uid of ['s', 'peer', 't', 'ip', 'c', 'other']) {
    await no(updateDoc(doc(db(uid), 'projects/p'), {status: 'completed'}));
  }

  // Simulate server-authoritative closure to status: 'completed'.
  await seed({
    'projects/p': {cohortID: 'cohort', status: 'completed', studentIDs: ['s', 'peer'], supervisorIDs: ['t'], industryPartnerIDs: ['ip']}
  });

  // Historical records remain readable by authorized participants after closure.
  for (const uid of ['s', 'ip', 't', 'c']) {
    await ok(read(uid, 'projects/p'));
    await ok(read(uid, 'partnerProjectDecisions/launch-sub'));
    await ok(read(uid, 'partnerProjectDecisions/demo-sub'));
  }
  await ok(read('s', 'milestones/demo'));
  await ok(read('s', 'progressSubmissions/demo-sub'));
  await ok(read('t', 'submissionReviews/launch-sub'));

  // Closed project prevents new partner proposal approvals or new student blockers.
  await no(setDoc(doc(db('s'), 'projects/p/blockers/b_after_close'), {
    studentID: 's', id: 'b_after_close', text: 'Late blocker', createdAt: serverTimestamp(), status: 'open'
  }));
});
