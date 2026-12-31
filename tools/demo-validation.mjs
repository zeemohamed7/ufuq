import assert from 'node:assert/strict';

const direct = (path, collection) => path.startsWith(collection + '/') && path.split('/').length === 2;
const date = value => value?.toDate ? value.toDate() : value;
const timestamp = value => date(value)?.getTime();

// Used before any reset and again against records read back from Firestore.
export function validateDemo(records) {
  const values = collection => [...records].filter(([path]) => direct(path, collection)).map(([, value]) => value);
  const projectFor = (studentID, projectID) => {
    const project = records.get('projects/' + projectID);
    assert(project && ['active', 'completed'].includes(project.status) && project.studentIDs.includes(studentID),
      `Missing ongoing/completed project for ${studentID}: ${projectID}`);
    return project;
  };
  const approved = submissionID => {
    const submission = records.get('progressSubmissions/' + submissionID);
    const review = records.get('submissionReviews/' + submissionID);
    assert(submission && review?.decision === 'approved', `Missing academic approval: ${submissionID}`);
    const project = projectFor(submission.studentID, submission.projectID);
    assert(project.supervisorIDs.includes(review.reviewerID), `Unassigned academic reviewer: ${submissionID}`);
    assert(timestamp(review.createdAt) >= timestamp(submission.submittedAt), `Review predates submission: ${submissionID}`);
    return {submission, review};
  };
  const proposalFor = submission => {
    const launch = records.get('milestones/' + submission.launchMilestoneID);
    assert(launch?.stage === 'launch' && launch.status === 'approved' &&
      launch.studentID === submission.studentID && launch.projectID === submission.projectID,
    `Invalid proposal prerequisite: ${submission.id}`);
    const {review} = approved(launch.currentSubmissionID);
    const partner = records.get('partnerProjectDecisions/' + launch.currentSubmissionID);
    assert(partner?.kind === 'proposalApproval' && partner.studentID === submission.studentID &&
      partner.projectID === submission.projectID && partner.milestoneID === launch.id,
    `Missing partner proposal approval: ${submission.id}`);
    assert(timestamp(review.createdAt) <= timestamp(submission.submittedAt) &&
      timestamp(partner.createdAt) <= timestamp(submission.submittedAt),
    `Stage submitted before both proposal approvals: ${submission.id}`);
    return launch;
  };
  for (const submission of values('progressSubmissions')) {
    projectFor(submission.studentID, submission.projectID);
    if (records.get('milestones/' + submission.milestoneID)?.stage !== 'launch') proposalFor(submission);
  }
  for (const decision of values('partnerProjectDecisions')) {
    const {submission, review} = approved(decision.submissionID);
    const milestone = records.get('milestones/' + submission.milestoneID);
    const project = projectFor(decision.studentID, decision.projectID);
    assert(decision.id === submission.id && decision.milestoneID === milestone?.id &&
      decision.studentID === submission.studentID && decision.projectID === submission.projectID &&
      project.industryPartnerIDs.includes(decision.partnerID), `Invalid partner receipt: ${decision.id}`);
    assert(timestamp(decision.createdAt) >= timestamp(review.createdAt), `Partner approval predates academic approval: ${decision.id}`);
    assert((decision.kind === 'proposalApproval' && milestone.stage === 'launch') ||
      (decision.kind === 'finalSignOff' && milestone.stage === 'landing'), `Invalid approval stage: ${decision.id}`);
    if (decision.kind === 'finalSignOff') {
      const proposal = proposalFor(submission);
      assert.equal(decision.proposalMilestoneID, proposal.id);
    }
  }
  for (const review of values('submissionReviews')) {
    if (!review.verifiedSkills?.length) continue;
    const {submission} = approved(review.submissionID);
    projectFor(submission.studentID, submission.projectID);
  }
  for (const [path, attendance] of records) {
    if (!path.includes('/attendance/') || !attendance.verifiedSkills?.length) continue;
    const meeting = records.get(path.split('/attendance/')[0]);
    const project = projectFor(path.split('/').at(-1), meeting.projectID);
    assert(attendance.status === 'attended' && project.supervisorIDs.includes(attendance.recordedBy), `Invalid skill attendance: ${path}`);
  }
  const completeFor = (project, studentID) => {
    const milestones = values('milestones').filter(m => m.projectID === project.id && m.studentID === studentID);
    const template = records.get('journeyTemplates/' + project.journeyTemplateID);
    assert(template && milestones.length === template.stages.length &&
      milestones.every(m => ['approved', 'notApplicable'].includes(m.status)), `Incomplete completed journey: ${studentID}`);
    for (const milestone of milestones) {
      if (milestone.status === 'approved') approved(milestone.currentSubmissionID);
      if (!['launch', 'landing'].includes(milestone.stage)) continue;
      const receipt = records.get('partnerProjectDecisions/' + milestone.currentSubmissionID);
      assert(receipt?.kind === (milestone.stage === 'launch' ? 'proposalApproval' : 'finalSignOff'),
        `Completed journey missing partner approval: ${studentID}/${milestone.stage}`);
      assert(timestamp(project.completedAt) >= timestamp(receipt.createdAt), `Project closed before sign-off: ${studentID}`);
    }
  };
  for (const project of values('projects').filter(p => p.status === 'completed')) {
    for (const studentID of project.studentIDs) completeFor(project, studentID);
  }
  for (const [path, award] of records) {
    if (!/^users\/[^/]+\/achievements\/[^/]+$/.test(path)) continue;
    assert.equal(path.split('/')[1], award.studentID);
    const project = projectFor(award.studentID, award.projectID);
    assert(award.supportingReviewIDs.length, `Award without evidence: ${path}`);
    const evidence = award.supportingReviewIDs.map(id => approved(id));
    assert(evidence.every(({submission,review}) => submission.studentID === award.studentID &&
      submission.projectID === project.id && timestamp(review.createdAt) <= timestamp(award.awardedAt)), `Wrong award evidence: ${path}`);
    if (['firstProjectCompleted','industryExperience','milestoneMaster'].includes(award.kind)) {
      assert.equal(project.status, 'completed'); completeFor(project, award.studentID);
    } else if (award.kind === 'researchContributor') {
      assert(evidence.some(({submission}) => records.get('milestones/' + submission.milestoneID).stage === 'finalOrbit'));
    } else { assert.equal(award.kind, 'teamCollaborator'); assert(project.studentIDs.length > 1); }
  }
  const maryam = values('projects').find(p => p.status === 'completed' && p.studentIDs.includes('maryam'));
  assert(maryam, 'Maryam needs a completed project');
  const maryamReviews = values('submissionReviews').filter(r => r.decision === 'approved' &&
    records.get('progressSubmissions/' + r.submissionID)?.studentID === 'maryam');
  assert.equal(new Set(maryamReviews.flatMap(r => r.verifiedSkills)).size, 8, 'Maryam needs all eight verified skills');
  assert.equal([...records].filter(([p]) => p.startsWith('users/maryam/achievements/')).length, 5, 'Maryam needs five evidence-backed awards');
  return {projects: values('projects').length, partnerApprovals: values('partnerProjectDecisions').length,
    awards: [...records.keys()].filter(p => /^users\/[^/]+\/achievements\/[^/]+$/.test(p)).length};
}
