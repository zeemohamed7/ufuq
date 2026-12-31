import assert from 'node:assert/strict';
import {areas,people,partners,assignments,applications,listings,journeys,stageInfo} from './demo-catalogue.mjs';
import {pdf,cvFor,encryptedFile} from './demo-files.mjs';
import {collaboration} from './demo-collaboration.mjs';
import {validateDemo} from './demo-validation.mjs';
import {coverGroupFor,readOpportunityCovers} from './opportunity-covers.mjs';

export function buildDemo(suffix = '') {
  const email = id => id + '@ufuq.test';
  const covers = readOpportunityCovers();
  const now = new Date();
  const day = offset => new Date(now.getTime() + offset * 86400000);
  const names = Object.fromEntries(people.map(([id,name])=>[id,name]));
  const coordinator = 'coordinator';
  const dates = {createdAt:day(-160),updatedAt:day(-1)};
  const audit = {...dates,createdBy:coordinator,updatedBy:coordinator};
  const programmes = {ict:'BSc Information and Communication Technology',design:'Bachelor of Visual Design',
    engineering:'Bachelor of Engineering',business:'Bachelor of Business',logistics:'Bachelor of Logistics'};
  const cohorts = [['spring','ict','Semester 1'],['autumn','design','Semester 2'],
    ['eng','engineering','Engineering placement'],['biz','business','Business placement'],
    ['supply','logistics','Logistics placement'],['prior','ict','Previous semester']];
  const records = new Map();
  const create = (path,data)=>{
    assert(!records.has(path),'Duplicate '+path);
    records.set(path,data);
  };
  const profiles = {};
  // Mariam's cohort has no eligible supervisor, so automatic assignment cannot clear the demo case.
  const cohortFor = id => id==='reema'?'autumn':id==='mariam'?'biz':'spring';
  const programmeFor = scope => cohorts.find(([id])=>id===scope)[1];
  const tracks = {
    mobile:['mobile','Swift, SwiftUI, Firebase and MapKit','I built a SwiftUI route planner and tested sign-in with Firebase.','technology','problemSolving'],
    data:['data visualisation','Python, SQL, Excel and Power BI','I cleaned sensor readings in Python and built a Power BI dashboard using SQL.','problemSolving','technology'],
    design:['design','Figma, Illustrator, Photoshop and usability testing','I ran usability testing on a Figma checkout prototype and refined its contrast.','teamwork','communication'],
    research:['market research','Excel, interviews and survey analysis','I analysed retail survey responses in Excel and presented the conclusions.','communication','initiativeAndEnterprise']
  };
  function academicProfile(id,index) {
    const [interest,tools,experience,...skills] = tracks[
      ['reema','fatima','jude'].includes(id)?'design':['noor','sarah','mariam'].includes(id)?'research':
        ['zainab','maryam','yusuf','hiba'].includes(id)?'data':'mobile'];
    const programmeID = programmeFor(cohortFor(id));
    const programme = programmes[programmeID];
    const cohortID = cohortFor(id);
    const studentNumber = String(202600000+index);
    const profile = {id,studentNumber,programme,programmeID,cohortID,contactEmail:email(id),
      introduction:'I am interested in '+interest+'. '+experience,interests:[interest],skills,
      developmentGoal:skills[0],recommendationConsent:!['mariam','ahmed'].includes(id),updatedAt:day(-2)};
    if (id!=='inactive-student') Object.assign(profile,{
      cv:cvFor(id,names[id],[programme,'Focus: '+interest,'Skills: '+tools,experience,
        'Project work: documented results, presented a prototype and gathered feedback.'],day(-150),suffix),
      githubURL:'https://github.com/ufuq-demo-'+id,linkedInURL:'https://www.linkedin.com/in/ufuq-demo-'+id
    });
    return profile;
  }

  function accounts() {
    for (const [id,name] of Object.entries(programmes)) create('programmes/'+id,{id,name,isActive:true,...dates});
    const academicYear = now.getFullYear()+'-'+(now.getFullYear()+1);
    for(const [id,programmeID,name] of cohorts){
      create('cohorts/'+id,{id,programmeID,name,academicYear,isActive:id!=='prior',...audit});
      const key = [programmeID,academicYear,name.toLowerCase()].join('|');
      create('cohortNameReservations/'+key,{id:key,cohortID:id,programmeID,academicYear,normalizedName:name.toLowerCase()});
    }
    create('coordinatorAccess/coordinator',{id:coordinator,programmeID:'ict',
      cohortIDs:cohorts.filter(c=>c[1]==='ict').map(c=>c[0]),updatedAt:now});
    for(const [index,[id,displayName,role]] of people.entries()){
      const identity = {id,displayName,email:email(id)};

      const academic = ['student','supervisor'].includes(role);
      if(academic) create('universityAccounts/'+email(id),{id,normalizedEmail:email(id),displayName,permittedRole:role,isEnabled:true});
      if(id.startsWith('new-')) continue;
      if(partners[id]){
        const [organizationName,organizationDescription] = partners[id];
        const details = {id,organizationName,organizationDescription,jobTitle:id==='sara.hr'?'Recruitment Officer':'Placement lead',
          phone:'+9730000000'+index,website:'https://example.org'};
        const pending = id==='pending-partner';
        create('industryPartnerRegistrations/'+id,{...details,contactName:displayName,email:email(id),
          status:pending?'pending':'approved',emailVerifiedAt:day(-159),...dates,
          ...(pending?{}:{reviewedBy:coordinator,reviewedAt:day(-158)})});
        if(pending) continue;
        create('industryPartnerProfiles/'+id,{...details,...dates});
      }
      const student = role==='student';
      const inactive = id.startsWith('inactive-');
      const cohortID = cohortFor(id);
      const programmeID = programmeFor(cohortFor(id));
      const status = id==='inactive-partner'?'suspended':'active';
      create('users/'+id,{...identity,roles:[role],status,...dates,
        ...(role==='supervisor'?{introduction:id==='noora'?'I’m a mobile and game developer and tutor. I help students turn early ideas into playable prototypes and accessible mobile apps.':'I supervise student research and product delivery.'}:{}),
        ...(academic?{academicProvisioningOperationID:cohortID}:{})});
      create('participantNames/'+id,{displayName});
      if(!academic) continue;
      const entry = {...identity,cohortID,role,accountStatus:status,updatedAt:now};
      if(student) profiles[id]=academicProfile(id,index);
      create('academicDirectory/'+cohortID+'/accounts/'+id,{...entry,programmeID,...(student?{studentNumber:profiles[id].studentNumber}:{})});
      create('academicAccountManagement/'+cohortID+'/accounts/'+id,{...entry,isProvisioned:true});
      const scopes = id==='sami'?['spring','autumn']:[cohortID];
      create('academicDirectorySync/'+id,{id,cohortIDs:scopes,lastCohortID:cohortID});
      for(const scope of scopes){
        const key=id+'_'+scope;
        const area=programmeFor(scope);
        if(scope!==cohortID){
          create('academicDirectory/'+scope+'/accounts/'+id,{...entry,cohortID:scope,programmeID:area});
          create('academicAccountManagement/'+scope+'/accounts/'+id,{...entry,cohortID:scope,isProvisioned:true});
        }
        create('academicAccessGrantOperations/'+scope+'/accounts/'+id,{id:key,targetUID:id,normalizedEmail:email(id),
          role,cohortID:scope,programmeID:area,coordinatorID:coordinator,createdAt:day(-160)});
        const membership={id:key,cohortID:scope,status:inactive?'inactive':'active',...audit};
        if(student){
          const sid=assignments[id];
          create('studentEnrollments/'+key,{...membership,studentID:id,programmeID,
            ...(sid?{academicSupervisorID:sid,academicSupervisorName:names[sid],academicStudentName:displayName}:{})});
          create('studentProfiles/'+id,profiles[id]);
        }else create('supervisorParticipations/'+key,{...membership,supervisorID:id});
      }
    }
  }

  const palm = {ownerID:'eng-fatima',contactIDs:['sara.hr'],changeID:'seed-palm'};
  function recruitment(){
    create('partnerOrganisationChanges/'+palm.changeID,{actorID:coordinator,action:'add',
      sourceID:palm.ownerID,targetID:'sara.hr',ownerID:palm.ownerID,contactIDs:palm.contactIDs,createdAt:day(-157)});
    for(const uid of [palm.ownerID,...palm.contactIDs]) create('partnerMemberships/'+uid,palm);
    for(const [index,listing] of Object.values(listings).entries()){
      const {id,publisherID,eligibility}=listing;
      const project=journeys.some(j=>j[1]===id);
      const status=id==='draft'?'draft':project||id==='summer'?'closed':'published';
      const capacity=project?journeys.filter(j=>j[1]===id).length:id==='design'?2:id==='mobile'?1:3;
      const start=['campus','maps'].includes(id)?-9:project?-130:status==='closed'?-90:18;
      create('opportunities/'+id,{...listing,coverImage:covers[coverGroupFor[id]],...(publisherID===palm.ownerID?{contactIDs:palm.contactIDs}:{}),organizationName:partners[publisherID][0],
        location:['Manama','Muharraq','Riffa'][index%3],arrangement:['hybrid','remote','onsite'][index%3],
        cvRequired:['data','api','brand'].includes(id),skillClusters:areas[eligibility],
        objectives:listing.description,deliverables:'A working prototype, test results and a handover presentation.',
        capacity,status,applicationDeadline:day(status==='closed'?start-5:5+index%10),
        startDate:day(start),endDate:day(['summer','archive'].includes(id)?-7:100),...dates});
    }
    const access = new Set(), seats = new Map();
    for(const [studentID,opportunityID,status] of applications){
      const id=studentID+'_'+opportunityID;
      const {publisherID,title}=listings[opportunityID];
      const {programme,skills,cv,introduction}=profiles[studentID];
      const accepted=status==='accepted', reserved=accepted||status==='offered';
      const recent=['campus','maps'].includes(opportunityID);
      const submittedAt=day(accepted?(recent?-19:-145):-5);
      const updatedAt=day(accepted?(recent?-11:-133):-1);
      const snapshot={displayName:names[studentID],programme,skills,...(cv?{cv}:{})};
      const base={id,studentID,opportunityID,status,createdAt:submittedAt,updatedAt,
        motivation:'I would like to contribute to '+title+' and test the result with users.',relevantExperience:introduction};
      if(status==='draft'){create('applications/'+id,base);continue;}
      create('applications/'+id,{...base,snapshot,submittedAt,consentedAt:submittedAt,eligibilityConfirmed:true,
        ...(reserved||status==='declined'?{offer:{terms:'Weekly supervision and a final presentation.',responseDeadline:day(accepted?(recent?-10:-131):3)},offerSeatReserved:reserved}:{})});
      const path='publisherApplicantAccess/'+publisherID+'/students/'+studentID;
      if(status!=='withdrawn'&&!access.has(path)){
        access.add(path);
        create(path,{publisherID,studentID,applicationID:id,updatedAt:submittedAt});
      }
      if(reserved) seats.set(opportunityID,{applicationID:id,count:(seats.get(opportunityID)?.count??0)+1,updatedAt});
      const history=accepted||status==='declined'?['offered',status]:[status];
      for(const event of history){
        const eventID=id+'_'+event;
        create('applicationEvents/'+eventID,{id:eventID,applicationID:id,status:event,
          actorID:['accepted','declined','submitted','withdrawn'].includes(event)?studentID:publisherID,
          studentVisibleMessage:title+' - '+event,createdAt:event==='offered'&&accepted?day(recent?-13:-137):event==='submitted'?submittedAt:updatedAt});
      }
      if(status==='shortlisted'){
        const noteID=id+'_'+publisherID;
        create('applicationReviews/'+noteID,{id:noteID,applicationID:id,reviewerID:publisherID,
          internalNote:'Ask about the prototype and how the applicant tested it.',createdAt:day(-2),updatedAt});
      }
    }
    for(const [id,data] of seats) create('offerSeatCounts/'+id,data);
    for(const uid of ['ali','noor','mariam','reema']){
      for(const id of ['warehouse','cad','fleet']) create('users/'+uid+'/savedOpportunities/'+id,
        {id,studentID:uid,opportunityID:id,createdAt:day(-2)});
    }
  }

  const verified = [
    ['planningAndOrganization','communication'], ['learning'], ['technology','problemSolving'],
    ['teamwork'], ['initiativeAndEnterprise'], ['selfManagement','communication'], ['communication']
  ];
  function projects(){
    for(const [cohortID,version,start] of [['spring',1,-130],['spring',2,-5],['autumn',1,-7],['biz',1,-3]]){
      const id=cohortID+'_v'+version;
      const stages=stageInfo.map(([stage,title,instructions,file],i)=>({
        stage,title,instructions,requiredEvidence:version===2&&i===0?[file,'Include a risk register']:[file],
        daysAfterStart:14*i+7,dueDate:day(start+14*i+7),reviewerRole:'supervisor'
      }));
      create('journeyTemplates/'+id,{id,cohortID,version,stages,publishedAt:day(start-4),semesterStartDate:day(start),
        ...(version===2?{changeSummary:'Proposal risk register added for new placements.',
          studentChangeSummary:'Include a risk register in your proposal.'}:{})});
    }
    for(const [studentID,opportunityID,supervisorID,current,state,due] of journeys){
      const applicationID=studentID+'_'+opportunityID;
      const projectID='opportunity_'+opportunityID;
      const path='projects/'+projectID;
      const {title,publisherID,description}=listings[opportunityID];
      const completed=state==='completed';
      const journeyTemplateID=['dana','ahmed'].includes(studentID)?'spring_v2':'spring_v1';
      const createdAt=day(journeyTemplateID==='spring_v2'?-9:-130);
      if(!records.has(path)){
        const studentIDs=journeys.filter(j=>j[1]===opportunityID).map(j=>j[0]);
        create(path,{id:projectID,title,opportunityID,studentIDs,supervisorIDs:[supervisorID],
          supervisorNames:{[supervisorID]:names[supervisorID]},industryPartnerIDs:publisherID===palm.ownerID?[publisherID,...palm.contactIDs]:[publisherID],coordinatorIDs:[coordinator],
          cohortID:'spring',journeyTemplateID,createdAt,status:completed?'completed':'active',...(completed?{completedAt:day(-7)}:{})});
        const listing=records.get('opportunities/'+opportunityID);
        const fields=['organizationName','description','objectives','deliverables','skillClusters','startDate','endDate'];
        create(path+'/brief/original',Object.fromEntries(fields.map(field=>[field,listing[field]])));
        const id='brief-'+opportunityID+suffix;
        create(path+'/files/'+id,{fileName:'Project brief.pdf',uploadedBy:publisherID,uploaderName:names[publisherID],
          uploadedAt:createdAt,contentType:'application/pdf',...encryptedFile('project-files',id,title,[partners[publisherID][0],
            description,'Deliver a prototype and evaluation report. Review progress every two weeks.',
            'Acceptance criteria: cover the core user journey, document defects and complete a handover.'])});
      }
      create(path+'/studentDisplay/'+studentID,{displayName:names[studentID]});
      if(!completed) create('activePlacements/'+studentID,{projectID});
      create('projectMemberships/'+applicationID,{id:applicationID,applicationID,projectID,studentID,joinedAt:createdAt});
      if(studentID!=='ahmed') create('users/'+studentID+'/placementOnboarding/'+projectID,{projectID,completedAt:createdAt});
      const key=i=>applicationID+'_stage_'+i;
      const stages=records.get('journeyTemplates/'+journeyTemplateID).stages;
      for(const [i,{stage,title:label,instructions,requiredEvidence}] of stages.entries()){
        const id=key(i);
        const exempt=studentID==='omar'&&i===3;
        const status=exempt?'notApplicable':i<current?'approved':i===current?state:'upcoming';
        const milestone={id,projectID,applicationID,studentID,stage,stageIndex:i,instructions,requiredEvidence,
          dueAt:day(due+14*(i-current)),reviewerID:supervisorID,status,
          ...(exempt?{exemptionReason:'Equivalent interim review completed with the host organisation.'}:{})};
        if(['approved','pendingReview','changesRequested'].includes(status)){
          const latest=(studentID==='sarah'&&i===4)||(studentID==='jude'&&i===2)?2:1;
          const sid=v=>id+'_v'+v;
          milestone.currentVersion=latest;
          milestone.currentSubmissionID=sid(latest);
          for(let version=1;version<=latest;version++){
            const submissionID=sid(version);
            const decision=version<latest?'changesRequested':status;
            const offset=14*(i-current)-3-(latest-version)*5;
            const submittedAt=day(offset);
            const reflection=i>0&&i<5;
            const work=['Defined the target users and agreed the scope.','Interviewed three users and mapped the current workflow.',
              'Built the first working prototype and tested the main journey.','Observed five user tests and recorded two navigation issues.',
              'Reviewed the changes with the partner and prioritised the handover.','Evaluated the outcome against the original goals.',
              'Prepared the live demonstration and handover.'][i];
            const nextAction=i<6?stages[i+1].instructions:'Archive the final report.';
            const contribution='I documented the results and updated the project plan for '+title+'.';
            const data=pdf(label,[title,names[studentID]+' | Version '+version,description,work,contribution,
              version===2?'Revision: included individual test outcomes and a list of remaining risks.':'Next step: '+nextAction]);
            create('launchProposalPDFs/'+submissionID,{data});
            create('progressSubmissions/'+submissionID,{id:submissionID,projectID,milestoneID:id,studentID,version,
              ...(version>1?{previousSubmissionID:sid(version-1)}:{}),...(i>0?{launchMilestoneID:key(0)}:{}),...(i>1?{prerequisiteMilestoneID:key(i-1)}:{}),
              completedWork:reflection?work:'',nextAction:reflection?nextAction:'',individualContribution:reflection?contribution:'',
              images:[],createdAt:submittedAt,submittedAt,evidence:[{id:submissionID,storagePath:'launchProposalPDFs/'+submissionID,
                fileName:label+' v'+version+'.pdf',contentType:'application/pdf',byteCount:data.length,uploadedBy:studentID,uploadedAt:submittedAt}]});
            if(decision==='pendingReview') continue;
            const approved=decision==='approved';
            if(approved) milestone.approvedAt=day(offset+1);
            if(approved && (stage==='launch' || (stage==='landing' && completed))){
              create('partnerProjectDecisions/'+submissionID,{
                id:submissionID,submissionID,milestoneID:id,projectID,studentID,
                partnerID:publisherID,partnerName:names[publisherID],proposalMilestoneID:key(0),
                kind:stage==='launch'?'proposalApproval':'finalSignOff',feedback:'',createdAt:day(offset+2)
              });
            }
            create('submissionReviews/'+submissionID,{id:submissionID,submissionID,reviewerID:supervisorID,decision,
              feedback:approved?'Your evidence supports the agreed goals. '+nextAction:'Please separate your contribution from the team results.',
              requestedChanges:approved?[]:['Include individual test outcomes and remaining risks.'],
              verifiedSkills:approved?verified[i]:[],createdAt:day(offset+1)});
          }
        }
        create('milestones/'+id,milestone);
      }
    }
  }

  // Trusted seed awards use the same evidence as Horizon's read-only projection.
  function achievements() {
    const projects = [...records].filter(([path]) => /^projects\/[^/]+$/.test(path)).map(([,project]) => project);
    for (const project of projects) for (const studentID of project.studentIDs) {
      const approved = [...records].filter(([path,m]) => path.startsWith('milestones/') &&
        m.projectID === project.id && m.studentID === studentID && m.status === 'approved').map(([,m]) => m);
      if (!approved.length) continue;
      const reviews = approved.map(m => records.get('submissionReviews/' + m.currentSubmissionID));
      function award(kind, evidence, awardedAt) {
        const id = kind + '_' + project.id;
        create('users/' + studentID + '/achievements/' + id, {id, studentID, kind, projectID:project.id,
          supportingReviewIDs:evidence.map(review => review.id), awardedAt});
      }
      if (project.studentIDs.length > 1) {
        const first = reviews.toSorted((a,b) => a.createdAt - b.createdAt)[0];
        award('teamCollaborator', [first], first.createdAt);
      }
      const thesis = approved.find(m => m.stage === 'finalOrbit');
      if (thesis) {
        const review = records.get('submissionReviews/' + thesis.currentSubmissionID);
        award('researchContributor', [review], review.createdAt);
      }
      if (project.status === 'completed') {
        for (const kind of ['milestoneMaster','firstProjectCompleted','industryExperience']) {
          award(kind, reviews, project.completedAt);
        }
      }
    }
  }

  accounts();
  recruitment();
  projects();
  collaboration({create,names,day,coordinator,suffix});
  achievements();
  validateDemo(records);
  const users = people.map(([uid,displayName])=>({uid,email:email(uid),displayName,emailVerified:true}));
  return {users,records,names,profiles,email};
}

export async function writeDemo(auth,db,{users,records},passwordFor,{syncDisplays=false}={}){
  for(const user of users) await auth.createUser({...user,password:passwordFor(user.uid)});
  const entries=[...records];
  for(let i=0;i<entries.length;i+=350){
    const batch=db.batch();
    for(const [path,data] of entries.slice(i,i+350)) {
      // Hosted project triggers can already have written this derived display name.
      if(syncDisplays && path.includes('/studentDisplay/')) batch.set(db.doc(path),data);
      else batch.create(db.doc(path),data);
    }
    await batch.commit();
  }
}
