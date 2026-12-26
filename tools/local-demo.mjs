// Fresh, disposable emulators only. No delete, import, export or hosted mode.
import assert from 'node:assert/strict';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';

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
const email = id => id + '@ufuq.test';
const now = new Date();
const day = offset => new Date(now.getTime() + offset * 86400000);
const dates = {createdAt: day(-21), updatedAt: now};
const programmeID = 'ict';
const programme = 'BSc Information and Communication Technology';
const cohortID = 'spring';
const templateID = cohortID + '_v1';
const coordinator = 'coordinator';
const partners = {
  'eng-fatima': ['Palm Digital Studio', 'Mobile products and accessibility research.'],
  hamed: ['Pearl Systems', 'Network monitoring and data analytics.']
};
const people = [
  [coordinator, 'Maha Nasser', 'coordinator'],
  ['eng-fatima', 'Eng. Fatima', 'industryPartner'],
  ['hamed', 'Hamed Sayed', 'industryPartner'],
  ['leena', 'Dr. Leena Abbas', 'supervisor'],
  ['noora', 'Noora Qassim', 'supervisor'],
  ['sami', 'Dr. Sami Khalid', 'supervisor'],
  ['dana', 'Dana Redha', 'student'],
  ['zainab', 'Zainab Mohamed', 'student'],
  ['fatima', 'Fatima Parker', 'student'],
  ['jude', 'Jude Ali', 'student'],
  ['sarah', 'Sarah Ahmed', 'student'],
  ['hiba', 'Hiba Hassan', 'student'],
  ['omar', 'Omar Salem', 'student'],
  ['new-student', 'Laila Kareem', 'student'],
  ['new-supervisor', 'Dr. Ahmed Anwar', 'supervisor']
];
const names = Object.fromEntries(people.map(([id,name]) => [id,name]));
const batch = db.batch();
let count = 0;
function create(path, data) {
  batch.create(db.doc(path), data);
  count++;
}
const skills = ['technology','teamwork'];
async function seed() {
  if ((await auth.listUsers(1)).users.length || (await db.listCollections()).length) {
    throw Error('Expected empty emulators. Stop the old session and restart npm run demo.');
  }
  create('programmes/ict', {id: programmeID, name: programme, isActive:true, ...dates});
  create('programmes/design', {id:'design', name:'Bachelor of Visual Design', isActive:true, ...dates});
  const audit = {createdBy:coordinator, updatedBy:coordinator, ...dates};
  for (const [id, programmeID, name] of [['spring','ict','Semester 1'], ['autumn','design','Semester 2']]) {
    const academicYear = now.getFullYear() + '-' + (now.getFullYear()+1);
    create('cohorts/'+id, {id, programmeID, name, academicYear, isActive:true, ...audit});
    const key = [programmeID, academicYear, name.toLowerCase()].join('|');
    create('cohortNameReservations/'+key, {id:key, cohortID:id, programmeID, academicYear, normalizedName:name.toLowerCase()});
  }
  create('coordinatorAccess/coordinator', {id:coordinator, cohortIDs:['spring','autumn'], programmeIDs:['ict','design'], updatedAt:now});
  for (const [id,[organizationName,organizationDescription]] of Object.entries(partners)) {
    create('industryPartnerProfiles/'+id, {id, organizationName, jobTitle:'Placement lead',
      phone:'+97300000000', website:'https://example.org', organizationDescription, ...dates});
  }
  for (const [index,[id,displayName,role]] of people.entries()) {
    const identity = {id, email:email(id), displayName};
    await auth.createUser({uid:id, email:identity.email, displayName, password, emailVerified:true});
    const academic = ['student','supervisor'].includes(role);
    if (academic) create('universityAccounts/'+identity.email, {id, normalizedEmail:identity.email, displayName, permittedRole:role, isEnabled:true});
    if (id.startsWith('new-')) continue;
    create('users/'+id, {...identity, roles:[role], status:'active', ...dates,
      ...(academic ? {academicProvisioningOperationID:cohortID} : {})});
    if (!academic) continue;
    const entry = {...identity, cohortID, role, accountStatus:'active', updatedAt:now};
    const student = role === 'student';
    const number = student ? {studentNumber:String(202600000 + index)} : {};
    create('academicDirectory/spring/accounts/'+id, {...entry, programmeID, ...number});
    create('academicAccountManagement/spring/accounts/'+id, {...entry, isProvisioned:true});
    create('academicDirectorySync/'+id, {id, cohortIDs:[cohortID], lastCohortID:cohortID});
    const key = id+'_'+cohortID;
    create('academicAccessGrantOperations/spring/accounts/'+id, {id:key, targetUID:id, normalizedEmail:identity.email,
      role, cohortID, programmeID, coordinatorID:coordinator, createdAt:day(-21)});
    const membership = {id:key, cohortID, status:'active', ...audit};
    if (student) {
      const supervisor = {dana:'leena', zainab:'noora', jude:'noora'}[id];
      create('studentEnrollments/'+key, {...membership, studentID:id, programmeID,
        ...(supervisor ? {academicSupervisorID:supervisor, academicSupervisorName:names[supervisor], academicStudentName:names[id]} : {})});
      create('studentProfiles/'+id, {id, ...number, programme, programmeID, cohortID, contactEmail:identity.email,
        introduction:'Computing student interested in accessible mobile experiences.', interests:['Mobile design'],
        skills, recommendationConsent:false, updatedAt:now});
    } else create('supervisorParticipations/'+key, {...membership, supervisorID:id});
  }

  const stages = ['launch','orbit','firstContact','checkpoint','alignment','finalOrbit','landing'].map((stage,i) => {
    const title = ['Project proposal','Biweekly reflection 1','Biweekly reflection 2','Biweekly reflection 3',
      'Biweekly reflection 4','Thesis and ES reflection','Demo and Viva Voce'][i];
    return {stage,title, instructions:i===0 ? 'Describe the problem, scope and learning goals.' : 'Prepare your '+title.toLowerCase()+' for review.',
      requiredEvidence:[title], daysAfterStart:14*i+7, dueDate:day(14*i-2), reviewerRole:'supervisor'};
  });
  create('journeyTemplates/'+templateID, {id:templateID, cohortID, version:1, stages, publishedAt:day(-16), semesterStartDate:day(-9)});
  const listings = {
    campus: {title:'Campus wayfinding app', publisherID:'eng-fatima', started:true},
    network: {title:'Network monitoring dashboard', publisherID:'hamed', started:true},
    audit: {title:'Accessibility audit', publisherID:'eng-fatima', started:true},
    design: {title:'Accessible checkout redesign', publisherID:'eng-fatima', capacity:1},
    data: {title:'Data visualisation internship', publisherID:'hamed'},
    mobile: {title:'Mobile usability research', publisherID:'eng-fatima'},
    draft: {title:'Traffic analysis toolkit', publisherID:'hamed', status:'draft'},
    archive: {title:'Past summer internship', publisherID:'eng-fatima', status:'closed'}
  };
  for (const [id,{title,publisherID,started,capacity=3,status='published'}] of Object.entries(listings)) {
    const [organizationName,description] = partners[publisherID];
    create('opportunities/'+id, {id,title,publisherID,organizationName,description,
      location:'Manama', arrangement:'hybrid', eligibility:'Computing students', cvRequired:false, skillClusters:skills,
      capacity,status,applicationDeadline:day(started || status==='closed' ? -12 : 10),
      startDate:day(started?-9:14), endDate:day(100), ...dates});
  }
  for (const [studentID, opportunityID, status, supervisorID] of [
    ['dana','campus','accepted','leena'], ['zainab','network','accepted','noora'],
    ['fatima','audit','accepted'], ['sarah','data','submitted'],
    ['omar','mobile','submitted'], ['hiba','design','offered']
  ]) {
    const {publisherID,title} = listings[opportunityID];
    const id = studentID+'_'+opportunityID;
    const accepted = status==='accepted';
    const submittedAt = day(accepted?-18:-2);
    const reserved = status!=='submitted';
    create('applications/'+id, {id,studentID,opportunityID,status, createdAt:submittedAt, submittedAt, consentedAt:submittedAt,
      updatedAt:day(accepted?-10:-1), eligibilityConfirmed:true, motivation:'I want to design accessible tools for students.',
      relevantExperience:'Built a campus directory in SwiftUI.', snapshot:{displayName:names[studentID],programme,skills},
      ...(reserved ? {offer:{terms:'Hybrid placement in Manama with weekly supervision.',responseDeadline:day(accepted?-8:3)}, offerSeatReserved:true} : {})});
    create('publisherApplicantAccess/'+publisherID+'/students/'+studentID,{publisherID,studentID,applicationID:id,updatedAt:submittedAt});
    if (!reserved) continue;
    create('applicationEvents/'+id+'_offered', {id:id+'_offered',applicationID:id,actorID:publisherID,status:'offered',
      studentVisibleMessage:'You received an offer for this opportunity.',createdAt:day(accepted?-14:-1)});
    create('offerSeatCounts/'+opportunityID,{applicationID:id,count:1,updatedAt:now});
    if (!accepted) continue;
    // Shared projects use the opportunity key. Each student's milestones keep their application key.
    const projectID = 'opportunity_' + opportunityID;
    const supervisorIDs = supervisorID ? [supervisorID] : [];
    create('projects/'+projectID,{id:projectID,opportunityID,title, studentIDs:[studentID], supervisorIDs,
      supervisorNames:supervisorID ? {[supervisorID]:names[supervisorID]} : {}, industryPartnerIDs:[publisherID], coordinatorIDs:[],cohortID,
      journeyTemplateID:templateID,status:'active',createdAt:day(-10)});
    create('projects/'+projectID+'/studentDisplay/'+studentID,{displayName:names[studentID]});
    create('activePlacements/'+studentID,{projectID});
    create('projectMemberships/'+id,{id,applicationID:id,projectID,studentID,joinedAt:day(-10)});
    stages.forEach(({stage,instructions,requiredEvidence,dueDate},stageIndex)=>{
      const key = id+'_stage_'+stageIndex;
      const current = studentID === 'zainab' ? 1 : 0;
      create('milestones/'+key,{id:key,projectID,applicationID:id,studentID,stage,stageIndex,instructions,requiredEvidence,dueAt:dueDate,
        reviewerID:'',status:stageIndex < current ? 'approved' : stageIndex===current ? 'inProgress':'upcoming',
        ...(stageIndex < current ? {approvedAt:day(-1)} : {})});
    });
    if (!supervisorID) continue; // Fatima still needs placement onboarding and assignment.
    const base = 'projects/'+projectID+'/';
    const resolved = studentID === 'zainab';
    create('users/'+studentID+'/placementOnboarding/'+projectID,{projectID,completedAt:day(-9)});
    create(base+'messages/welcome',{id:'welcome',senderID:supervisorID,createdAt:day(-1),
      text:resolved ? 'Please bring the network graphs to our meeting.' : 'Can we review the first map prototype this week?'});
    create(base+'blockers/access',{id:'access',studentID,createdAt:day(-2),
      ...(resolved ? {status:'resolved',text:'I need the sample traffic dataset.',resolvedAt:day(-1),
        resolvedBy:supervisorID,resolutionNote:'The sample logs are now available in the lab.'}
        : {status:'open',text:'I need access to the building floor plans.'})});
    create(base+'meetingRequests/review',{id:'review',studentID,supervisorID,projectID,startsAt:day(2),
      mode:'campus',createdAt:day(-1),...(resolved
        ? {agenda:'Review the first network graphs.',status:'accepted',scheduledBySupervisor:true}
        : {agenda:'Review the map prototype and accessibility routes.',status:'pending'})});
  }
  await batch.commit();
}

async function verify() {
  const academicYear = now.getFullYear() + '-' + (now.getFullYear()+1);
  for (const [id, programmeID, name] of [['spring','ict','Semester 1'], ['autumn','design','Semester 2']]) {
    const key = [programmeID, academicYear, name.toLowerCase()].join('|');
    const [cohort, reservation] = await db.getAll(
      db.doc('cohorts/'+id), db.doc('cohortNameReservations/'+key));
    assert.equal(cohort.get('name'), name);
    assert.equal(reservation.get('cohortID'), id);
    assert.equal(reservation.get('normalizedName'), name.toLowerCase());
  }
  const tokens = new Map();
  for (const [id] of people) {
    const response = await fetch('http://'+authHost+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo',
      {method:'POST',redirect:'error',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:email(id),password,returnSecureToken:true})});
    assert.equal(response.status,200,'Sign-in failed for '+id);
    const {idToken,localId} = await response.json();
    assert.equal(localId,id);
    tokens.set(id,idToken);
  }
  for (const [student,listing] of [['dana','campus'],['zainab','network'],['fatima','audit']]) {
    const applicationID = student+'_'+listing;
    const projectID = 'opportunity_'+listing;
    const [project,slot,membership,first] = await db.getAll(
      db.doc('projects/'+projectID), db.doc('activePlacements/'+student),
      db.doc('projectMemberships/'+applicationID), db.doc('milestones/'+applicationID+'_stage_0'));
    assert.ok(project.get('studentIDs').includes(student));
    for (const record of [slot,membership,first]) assert.equal(record.get('projectID'),projectID);
    assert.equal(first.get('applicationID'),applicationID);
  }
  const checks = [
    ['dana','projects/opportunity_campus/messages/welcome'],['leena','projects/opportunity_campus/blockers/access'],
    ['zainab','projects/opportunity_network/blockers/access'],['noora','projects/opportunity_network/meetingRequests/review'],
    ['noora','projects/opportunity_campus/messages/welcome',403],['leena','projects/opportunity_network/messages/welcome',403],
    ['sami','projects/opportunity_campus/messages/welcome',403],['dana','projects/opportunity_network/blockers/access',403],
    ['eng-fatima','applications/omar_mobile'],['hamed','applications/sarah_data'],
    ['eng-fatima','applications/sarah_data',403],['hamed','applications/omar_mobile',403],
    ['coordinator','universityAccounts/new-student@ufuq.test'],['coordinator','universityAccounts/new-supervisor@ufuq.test'],
    ['fatima','activePlacements/fatima'],['hiba','applications/hiba_design'],['jude','opportunities/data']
  ];
  for (const [id,path,expected=200] of checks) {
    const result = await fetch('http://'+firestoreHost+'/v1/projects/'+projectId+'/databases/(default)/documents/'+path,
      {redirect:'error',headers:{Authorization:'Bearer '+tokens.get(id)}});
    assert.equal(result.status,expected,id+' reading '+path+' returned '+result.status);
  }
  console.log(tokens.size,'sign-ins and',checks.length,'access checks passed.');
}
try {
  await seed();
  await verify();
  console.log('Local demo ready:',people.length,'accounts,',count,'documents. See docs/SEEDING.md for logins and test flows.');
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
  await deleteApp(app);
}
