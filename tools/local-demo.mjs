// Fresh, disposable emulators only. No delete, import, export or hosted mode.
import assert from 'node:assert/strict';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';

import {areas,people,listings,journeys,stageInfo} from './demo-catalogue.mjs';
import {serveFiles,verifyFile} from './demo-files.mjs';
import {buildDemo,writeDemo} from './demo-data.mjs';
import {verifySeedRecords} from './demo-reset.mjs';

const projectId = 'ufuq-afa76'; // The existing Debug emulator switch keeps the plist's namespace.
const env = process.env;
// Allow a second, isolated smoke test while a developer's interactive session stays open.
const [authHost, firestoreHost, storageHost] = process.argv[2] === '--check'
  ? ['127.0.0.1:19099','127.0.0.1:18080','127.0.0.1:19199']
  : ['127.0.0.1:9099','127.0.0.1:8080','127.0.0.1:9199'];
if (env.GCLOUD_PROJECT !== projectId ||
    env.FIREBASE_AUTH_EMULATOR_HOST !== authHost ||
    env.FIRESTORE_EMULATOR_HOST !== firestoreHost ||
    env.FIREBASE_STORAGE_EMULATOR_HOST !== storageHost ||
    process.argv.length > 3 || (process.argv[2] && !['--serve','--check'].includes(process.argv[2]))) {
  throw Error('Only run via npm run demo with the three local Ufuq emulators.');
}

const app = initializeApp({projectId});
const auth = getAuth(app);
const db = getFirestore(app);
const password = '123456';
const demo = buildDemo();
const {records,names,profiles,email} = demo;

async function seed(){
  if ((await auth.listUsers(1)).users.length || (await db.listCollections()).length) {
    throw Error('Expected empty emulators. Stop the old session and restart npm run demo.');
  }
  await writeDemo(auth,db,demo,()=>password);
}

async function verify(){
  const tokens=new Map();
  for(const [id] of people){
    const response=await fetch('http://'+authHost+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo',
      {method:'POST',redirect:'error',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({email:email(id),password,returnSecureToken:true})});
    assert.equal(response.status,200,'Sign-in failed for '+id);
    const {idToken,localId}=await response.json();
    assert.equal(localId,id);
    tokens.set(id,idToken);
  }
  for(const [path,data] of records){
    if(path.includes('/messages/')) assert(data.text.trim().length>0 && data.text.length<=2000,path);
    if(path.startsWith('progressSubmissions/')){
      const [file]=data.evidence;
      const bytes=records.get(file.storagePath).data;
      assert.equal(bytes.length,file.byteCount);
      assert(bytes.toString().startsWith('%PDF-'));
      if(data.version>1) assert.equal(records.get('progressSubmissions/'+data.previousSubmissionID).version,data.version-1);
    }
  }
  assert.equal((await db.doc('studentEnrollments/mariam_biz').get()).get('academicSupervisorID'),undefined);
  assert((await db.collection('supervisorParticipations').where('cohortID','==','biz').get()).empty);
  const checks=[
    ['dana','projects/opportunity_campus/messages/welcome'],['leena','projects/opportunity_campus/blockers/access'],
    ['zainab','projects/opportunity_network/blockers/access'],['noora','projects/opportunity_network/meetingRequests/review'],
    ['noora','projects/opportunity_campus/messages/welcome',403],['leena','projects/opportunity_network/messages/welcome',403],
    ['sami','projects/opportunity_campus/messages/welcome',403],['dana','projects/opportunity_network/blockers/access',403],
    ['sara.hr','applications/ali_mobile'],['sara.hr','applications/ali_data',403],
    ['eng-fatima','applications/ali_mobile'],['hamed','applications/ali_data'],
    ['eng-fatima','applications/ali_data',403],['hamed','applications/ali_mobile',403],
    ['coordinator','universityAccounts/new-student@ufuq.test'],['coordinator','universityAccounts/new-supervisor@ufuq.test'],
    ['ahmed','activePlacements/ahmed'],['noor','applications/noor_design'],['ali','opportunities/data'],
    ['coordinator','industryPartnerRegistrations/pending-partner'],['leena','launchProposalPDFs/dana_campus_stage_0_v1'],
    ['jude','submissionReviews/jude_network_stage_3_v1'],['zainab','submissionReviews/jude_network_stage_3_v1',403],
    ['coordinator','projects/opportunity_audit/blockers/device/conversations/coordinator/messages/lab'],
    ['leena','projects/opportunity_audit/blockers/device/conversations/coordinator/messages/lab',403],
    ['noora','studentEnrollments/ali_spring/supervisorChats/noora/messages/cv'],
    ['jude','projects/opportunity_network/rooms/group_traffic/messages/samples'],
    ['hamed','projects/opportunity_network/rooms/dm_5_hamedzainab/messages/data'],
    ['hamed','projects/opportunity_network/rooms/group_traffic/messages/samples',403],
    ['coordinator','projects/opportunity_network/teamMeetings/checkin'],
    ['zainab','projects/opportunity_network/meetingRequests/past/attendance/zainab'],
    ['jude','projects/opportunity_network/meetingRequests/past/attendance/zainab',403],
    ['eng-fatima','applicationReviews/ali_mobile_eng-fatima'],['ali','applicationReviews/ali_mobile_eng-fatima',403],
    ['maryam','users/maryam/achievements/firstProjectCompleted_opportunity_archive'],
    ['yusuf','users/maryam/achievements/firstProjectCompleted_opportunity_archive',403],
    ['maryam','projects/opportunity_archive'],['eng-fatima','studentProfiles/ali'],
    ['noor','users/noor/notifications/application_noor_design'],['ali','users/ali/savedOpportunities/cad'],
    ['zainab','projects/opportunity_network/files/brief-network'],
    ['zainab','projects/opportunity_network/brief/original'],
    ['hamed','projects/opportunity_network/teamMeetings/handover'],
    ['ali','studentProfiles/ali'],['noor','applicationEvents/noor_design_offered'],
    ['leena','progressSubmissions/sarah_portal_stage_4_v2'],['sarah','submissionReviews/sarah_portal_stage_4_v1'],
    ['fatima','projects/opportunity_audit/blockers/device'],
    ['eng-fatima','projects/opportunity_audit/blockers/device',403],
    ['coordinator','studentEnrollments/mariam_biz',403],['coordinator','projects/opportunity_maps'],
    ['leena','projects/opportunity_maps'],['leena','milestones/ahmed_maps_stage_0'],['sami','projects/opportunity_maps',403],
    ['coordinator','journeyTemplates/spring_v2'],['noora','projects/opportunity_maps/messages/intro',403]
  ];
  // Home and Cohort list projects by cohort, including archived cohorts.
  // Individual document reads alone do not exercise Firestore list permissions.
  const grants = records.get('coordinatorAccess/coordinator');
  for (const cohortID of [...grants.cohortIDs, 'biz']) {
    const response = await fetch('http://'+firestoreHost+'/v1/projects/'+projectId+'/databases/(default)/documents:runQuery', {
      method: 'POST', redirect: 'error',
      headers: {Authorization: 'Bearer '+tokens.get('coordinator'), 'Content-Type': 'application/json'},
      body: JSON.stringify({structuredQuery: {
        from: [{collectionId: 'projects'}],
        where: {fieldFilter: {field: {fieldPath: 'cohortID'}, op: 'EQUAL', value: {stringValue: cohortID}}}
      }})
    });
    assert.equal(response.status, cohortID === 'biz' ? 403 : 200, 'Coordinator project list for '+cohortID);
    if (response.ok) {
      const expected = [...records].filter(([path, project]) =>
        /^projects\/[^/]+$/.test(path) && project.cohortID === cohortID).map(([path]) => path).sort();
      const actual = (await response.json()).filter(row => row.document)
        .map(row => row.document.name.split('/documents/')[1]).sort();
      assert.deepEqual(actual, expected, 'Coordinator project list for '+cohortID);
    }
  }
  const adminCases = [
    ['projects/opportunity_network/rooms/group_traffic','zainab','jude','hamed'],
    ['projects/opportunity_network/rooms/group_review','noora','zainab','hamed'],
    ['projects/opportunity_network/rooms/group_handover','hamed','noora','zainab'],
    ['projects/opportunity_campus/rooms/group_routes','coordinator','dana','eng-fatima'],
    ['academicGroups/placement_advice','ali','coordinator','jude']
  ];
  for(const [path,admin,member,outsider] of adminCases){
    const room=records.get(path);
    assert.equal(room.adminID ?? room.studentID,admin,path);
    assert(room.memberIDs.includes(admin) && room.memberIDs.includes(member),path);
    const message=[...records.keys()].find(key=>key.startsWith(path+'/messages/'));
    assert(message,path);
    checks.push([admin,message],[member,message],[outsider,message,403]);
    // Exercise the real write rules only in the isolated smoke test, never in a shared demo.
    if(process.argv[2]==='--check'){
      const url='http://'+firestoreHost+'/v1/projects/'+projectId+'/databases/(default)/documents/'+path+'?updateMask.fieldPaths=title';
      for(const [uid,title,status] of [[member,'Unauthorised rename',403],[admin,'Test rename',200],[admin,room.title,200]]){
        const response=await fetch(url,{method:'PATCH',redirect:'error',
          headers:{Authorization:'Bearer '+tokens.get(uid),'Content-Type':'application/json'},
          body:JSON.stringify({fields:{title:{stringValue:title}}})});
        assert.equal(response.status,status,uid+' renaming '+path+' returned '+response.status);
        await response.arrayBuffer();
      }
    }
  }
  for(const [student,listing,supervisor,current,state] of journeys){
    const projectID='opportunity_'+listing;
    const applicationID=student+'_'+listing;
    const [project,member,placement]=await db.getAll(db.doc('projects/'+projectID),
      db.doc('projectMemberships/'+applicationID),db.doc('activePlacements/'+student));
    assert(project.get('studentIDs').includes(student));
    assert.deepEqual(project.get('supervisorIDs'),[supervisor]);
    assert.equal(project.get('supervisorNames')[supervisor],names[supervisor]);
    assert.equal(member.get('projectID'),projectID);
    if(state!=='completed')assert.equal(placement.get('projectID'),projectID);
    const stages=await db.getAll(...stageInfo.map((_,i)=>db.doc('milestones/'+applicationID+'_stage_'+i)));
    for(const [i,doc] of stages.entries()){
      assert.equal(doc.get('studentID'),student);
      assert.equal(doc.get('reviewerID'),supervisor);
      assert.equal(doc.get('stage'),stageInfo[i][0]);
      if(i===current) assert.equal(doc.get('status'),state);
      if(i<current) assert(['approved','notApplicable'].includes(doc.get('status')));
      const sid=doc.get('currentSubmissionID');
      if(sid){
        assert.equal(records.get('progressSubmissions/'+sid).milestoneID,doc.id);
        if(i===0 || i===6){
          const receipt=records.get('partnerProjectDecisions/'+sid);
          assert.equal(receipt?.kind,doc.get('status')==='approved'?(i===0?'proposalApproval':'finalSignOff'):undefined);
          if(receipt) checks.push([student,'partnerProjectDecisions/'+sid]);
        }
        if(doc.get('status')!=='pendingReview') assert.equal(records.get('submissionReviews/'+sid).decision,doc.get('status'));
      }
    }
    checks.push([student,'milestones/'+stages[Math.min(6,current)].id]);
  }
  for(const [id,path,expected=200] of checks){
    const response=await fetch('http://'+firestoreHost+'/v1/projects/'+projectId+'/databases/(default)/documents/'+path,
      {redirect:'error',headers:{Authorization:'Bearer '+tokens.get(id)}});
    assert.equal(response.status,expected,id+' reading '+path+' returned '+response.status);
    await response.arrayBuffer();
  }
  for(const area of Object.keys(areas)){
    const open=Object.values(listings).filter(l=>l.eligibility===area&&records.get('opportunities/'+l.id).status==='published');
    assert(open.length>=2,'Missing open listings for '+area);
  }
  for(const {cv} of Object.values(profiles)) if(cv) await verifyFile(cv.downloadURL,cv.byteCount);
  for(const data of records.values()){
    if(data.encryptedURL) await verifyFile(data.encryptedURL,data.byteCount,data.key);
    for(const f of data.evidence??[]) if(f.encryptedURL) await verifyFile(f.encryptedURL,f.byteCount,f.key);
  }
  console.log(tokens.size,'sign-ins and',checks.length,'access checks passed. Verified journeys, eligibility filters and local documents.');
}
let server;
try {
  server=await serveFiles();
  await seed();
  await verify();
  console.log('Read-back seed integrity:',await verifySeedRecords(db,{records}));
  console.log('Local demo ready:',people.length,'accounts,',records.size,'documents. See docs/SEEDING.md for logins and test flows.');
  if (process.argv[2]==='--serve') {
    console.log('Keep this terminal open. Ctrl+C stops the session. Restart npm run demo to reset.');
    await new Promise(resolve => {
      const timer = setInterval(() => {}, 60000);
      function stop() {
        clearInterval(timer);
        resolve();
      }
      process.once('SIGINT', stop);
      process.once('SIGTERM', stop);
    });
  }
} finally {
  server?.close();
  await deleteApp(app);
}
