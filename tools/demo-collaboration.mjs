import {encryptedFile} from './demo-files.mjs';

export function collaboration({create,names,day,coordinator,suffix = ''}){
  const root = id=>'projects/opportunity_'+id;
  const campus=root('campus'), network=root('network'), audit=root('audit');
  function message(path,id,senderID,text,offset,extra={}){
    create(path+'/messages/'+id,{id,senderID,text,createdAt:day(offset),...extra});
  }
  message(campus,'welcome','leena','Can we review the campus route this week?',-3);
  message(campus,'map','dana','I submitted the proposal. I still need the floor plans.',-1);
  message(network,'welcome','noora','Please bring the network graphs to our meeting.',-5);
  message(network,'chart','zainab','I plotted the peak load by hour.',-4,{editedAt:day(-3.9)});
  message(network,'removed','zainab','Message deleted',-3,{editedAt:day(-2.9),deletedAt:day(-2.9),mentionIDs:[]});
  message(network,'review','hamed','@Zainab Mohamed can you add the weekend traffic?',-0.3,{mentionIDs:['zainab']});
  create(network+'/messageReadStates/zainab',{messageID:'chart',createdAt:day(-4)});
  create(network+'/messageReadStates/noora',{messageID:'review',createdAt:day(-0.3)});
  const group=network+'/rooms/group_traffic';
  create(group,{adminID:'zainab',memberIDs:['jude','noora','zainab'],title:'Traffic analysis',createdAt:day(-6)});
  message(group,'scope','noora','Which samples should we compare?',-4);
  message(group,'samples','jude','I have two weeks of anonymised data.',-2);
  message(group,'reply','zainab','Let us compare weekday peaks with the weekend.',-1);
  // Independent rooms let each role demonstrate admin controls without a prior transfer.
  const review=network+'/rooms/group_review';
  create(review,{adminID:'noora',memberIDs:['jude','noora','zainab'],title:'Reflection clinic',createdAt:day(-5)});
  message(review,'invite','noora','Bring one example of a decision you made during testing.',-2);
  const handover=network+'/rooms/group_handover';
  create(handover,{adminID:'hamed',memberIDs:['hamed','jude','noora'],title:'Partner handover',createdAt:day(-4)});
  message(handover,'checklist','hamed','Can we agree which charts to include in the handover?',-1);
  const support=campus+'/rooms/group_routes';
  create(support,{adminID:coordinator,coordinatorID:coordinator,coordinatorName:names[coordinator],
    memberIDs:[coordinator,'dana','leena'],title:'Campus route planning',createdAt:day(-3)});
  message(support,'meeting',coordinator,'Please confirm which campus routes we should review together.',-1);
  // Academic support uses the student as admin and a fixed roster, separate from Ali's DM.
  const academic='academicGroups/placement_advice';
  create(academic,{studentID:'ali',supervisorID:'noora',coordinatorID:coordinator,cohortID:'spring',
    memberIDs:['ali','noora',coordinator],title:'Placement advice',createdAt:day(-4)});
  message(academic,'question','ali','What should I prepare before accepting a placement?',-2);
  message(academic,'reply','noora','Bring your CV and a list of the skills you want to develop.',-1);
  const direct=network+'/rooms/dm_5_hamedzainab';
  create(direct,{memberIDs:['hamed','zainab'],title:'',createdAt:day(-3)});
  message(direct,'data','hamed','The sample logs are ready in the lab.',-2);
  message('studentEnrollments/ali_spring/supervisorChats/noora','cv','noora',
    'Happy to review your CV before the next round of applications.',-1);

  create(campus+'/blockers/access',{id:'access',studentID:'dana',createdAt:day(-2),status:'open',
    category:'workplaceIssue',urgency:'medium',text:'I need permission to access the building floor plans.'});
  create(network+'/blockers/access',{id:'access',studentID:'zainab',createdAt:day(-4),status:'resolved',
    category:'technicalIssue',urgency:'low',text:'The sample traffic dataset is missing.',resolvedAt:day(-2),
    resolvedBy:'noora',resolutionNote:'Anonymised sample logs are now available in the lab.'});
  create(network+'/blockers/scope',{id:'scope',studentID:'jude',createdAt:day(-1),status:'open',
    category:'teamConflict',urgency:'medium',text:'We need to divide the testing tasks before our next review.'});
  create(audit+'/blockers/device',{id:'device',studentID:'fatima',createdAt:day(-5),status:'open',
    category:'technicalIssue',urgency:'high',text:'The accessibility lab device is still locked. Testing is blocked.',
    escalated:true,escalatedAt:day(-3),escalatedBy:'fatima',evidence:[{id:'ticket'+suffix,name:'Lab ticket.pdf',
      ...encryptedFile('blocker-evidence','ticket'+suffix,'Lab support ticket 1042',
        ['Device: test iPhone 04','Issue: device locked during screen reader testing.','Status: awaiting lab administrator.'])}]});
  const conversation=audit+'/blockers/device/conversations/coordinator';
  create(conversation,{id:coordinator,studentID:'fatima',coordinatorName:names[coordinator],createdAt:day(-2)});
  message(conversation,'request',coordinator,'Can you confirm which lab needs a replacement device?',-2);
  message(conversation,'lab','fatima','Room B12. I attached the support ticket.',-1);

  for(const [project,id,studentID,supervisorID,status,offset,agenda,extra] of [
    ['campus','review','dana','leena','pending',2,'Review the accessible campus route.'],
    ['campus','cancel','dana','leena','cancelled',4,'Visit the building entrance.'],
    ['network','review','zainab','noora','accepted',2,'Review the first network graphs.',{scheduledBySupervisor:true,mode:'teams'}],
    ['network','change','jude','noora','accepted',4,'Review the revised test plan.',{rescheduleStartsAt:day(5),
      rescheduleProposedBy:'jude',rescheduleResponses:{noora:'pending'},reschedulePendingCount:1}],
    ['network','past','zainab','noora','accepted',-3,'Compare two traffic samples.'],
    ['network','missed','jude','noora','accepted',-4,'Review the project schedule.'],
    ['audit','check','fatima','leena','pending',1,'Arrange a replacement test device.',{scheduledBySupervisor:true}],
    ['portal','survey','sarah','leena','declined',3,'Review survey findings.',{reply:'Please choose a later date.'}],
    ['portal','past','sarah','leena','accepted',-2,'Review service testing results.']
  ]) create(root(project)+'/meetingRequests/'+id,{id,projectID:'opportunity_'+project,studentID,supervisorID,status,
      startsAt:day(offset),mode:'campus',agenda,createdAt:day(-6),...extra});
  create(network+'/meetingRequests/past/attendance/zainab',{status:'attended',recordedBy:'noora',
    recordedAt:day(-2),verifiedSkills:['communication','teamwork']});
  create(network+'/meetingRequests/missed/attendance/jude',{status:'absent',recordedBy:'noora',
    recordedAt:day(-3),verifiedSkills:[]});
  for(const [id,organizerID,responses,offset,agenda] of [
    ['handover','hamed',{jude:'accepted',noora:'accepted'},8,'Agree the partner handover checklist'],
    ['weekly','noora',{jude:'pending',zainab:'accepted',hamed:'declined'},3,'Weekly traffic dashboard review'],
    ['partner','hamed',{zainab:'pending',noora:'accepted'},6,'Present the dashboard to the operations team'],
    ['checkin',coordinator,{jude:'accepted',noora:'accepted'},7,'Discuss student support and workload'],
    ['retro','noora',{zainab:'accepted',jude:'accepted'},-1,'Discuss the test plan together']
  ]) create(network+'/teamMeetings/'+id,{id,projectID:'opportunity_network',organizerID,
    participantIDs:[organizerID,...Object.keys(responses)],responses,startsAt:day(offset),agenda,createdAt:day(-5),
    cancelled:false,mode:id==='partner'?'teams':'campus',...(organizerID===coordinator?{coordinatorOrganized:true}:{})});

  for(const [recipientID,destination,recordID,title,readAt=null,extra={}] of [
    ['noor','application','noor_design','Placement offer received'],
    ['noor','application','noor_api','Application update',day(-0.2)],
    ['hamed','application','ali_data','New data visualisation applicant'],
    ['eng-fatima','application','mariam_market','New market research applicant'],
    ['leena','submission','dana_campus_stage_0','Project proposal ready for review'],
    ['jude','milestone','jude_network_stage_3','Changes requested on Reflection 3'],
    ['zainab','meeting','opportunity_network','New invitation from Hamed'],
    ['zainab','project','opportunity_network','Weekend traffic sample requested',day(-0.1)],
    ['noora','meeting','opportunity_network','Jude proposed another time'],
    [coordinator,'blockerMessage','opportunity_audit','New private blocker message',null,
      {coordinatorID:coordinator,blockerID:'device'}],
    ['dana','clpStructure','spring_v2','New project proposal requirements'],
    ['ali','opportunity','api','New API testing opportunity']
  ]){
    const id=destination+'_'+recordID;
    create('users/'+recipientID+'/notifications/'+id,{id,recipientID,destination,recordID,title,
      message:'Open to view the details.',createdAt:day(-0.25),readAt,...extra});
  }
}
