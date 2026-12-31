import {FieldValue} from 'firebase-admin/firestore';

function isValidKey(value) {
  return typeof value === 'string' && value.length > 0 && !value.includes('/');
}

function uniqueValidIDs(values) {
  if (!Array.isArray(values)) return [];
  const seen = new Set();
  const out = [];
  for (const id of values) {
    if (isValidKey(id) && !seen.has(id)) {
      seen.add(id);
      out.push(id);
    }
  }
  return out;
}

function isPublishedTemplateForProject(template, project) {
  if (!template || template.id !== project.journeyTemplateID || template.cohortID !== project.cohortID) {
    return false;
  }
  if (!template.publishedAt || !Array.isArray(template.stages) || template.stages.length === 0) {
    return false;
  }
  const stages = template.stages.map(item => item?.stage).filter(Boolean);
  return stages.length === template.stages.length && new Set(stages).size === stages.length;
}

function isStudentAcademicallyComplete(milestones, publishedTemplate) {
  if (publishedTemplate) {
    const byStage = new Map();
    for (const m of milestones) {
      if (m.stage && !byStage.has(m.stage)) byStage.set(m.stage, m);
    }
    let applicableCount = 0;
    for (const stageDef of publishedTemplate.stages) {
      const m = byStage.get(stageDef.stage);
      if (!m) return false;
      if (m.status === 'notApplicable') continue;
      applicableCount += 1;
      if (m.status !== 'approved') return false;
    }
    return applicableCount > 0;
  }

  let applicableCount = 0;
  for (const m of milestones) {
    if (m.status === 'notApplicable') continue;
    applicableCount += 1;
    if (m.status !== 'approved') return false;
  }
  return applicableCount > 0;
}

function isValidPartnerDecision(decision, expected) {
  if (!decision) return false;
  if (decision.id !== expected.submissionID || decision.submissionID !== expected.submissionID) return false;
  if (decision.milestoneID !== expected.milestoneID) return false;
  if (decision.projectID !== expected.projectID || decision.studentID !== expected.studentID) return false;
  if (decision.kind !== expected.kind) return false;
  if (!expected.partnerIDs.includes(decision.partnerID)) return false;
  if (expected.proposalMilestoneID && decision.proposalMilestoneID !== expected.proposalMilestoneID) return false;
  return true;
}

/**
 * Server-authoritative transactional evaluator for automatic project closure.
 * Closes an active project to `status: 'completed'` only when every assigned student
 * has completed all required academic milestones and has valid partner proposal approval
 * and final sign-off receipts. Leaves `activePlacements` and historical records intact.
 */
export async function evaluateAndCloseProject(db, projectID) {
  if (!isValidKey(projectID)) return {status: 'ignored', reason: 'invalid-project-id'};

  const projectRef = db.collection('projects').doc(projectID);
  const initialMilestonesSnap = await db.collection('milestones')
    .where('projectID', '==', projectID)
    .get();
  const candidateMilestoneRefs = initialMilestonesSnap.docs.map(doc => doc.ref);

  return db.runTransaction(async transaction => {
    const projectSnap = await transaction.get(projectRef);
    if (!projectSnap.exists) return {status: 'ignored', reason: 'project-not-found'};

    const project = projectSnap.data() ?? {};
    if (project.status !== 'active') {
      return {status: 'unchanged', reason: 'not-active', projectStatus: project.status ?? null};
    }

    const studentIDs = uniqueValidIDs(project.studentIDs);
    const partnerIDs = uniqueValidIDs(project.industryPartnerIDs);
    const supervisorIDs = uniqueValidIDs(project.supervisorIDs);
    if (studentIDs.length === 0) return {status: 'incomplete', reason: 'no-students'};
    if (partnerIDs.length === 0) return {status: 'incomplete', reason: 'no-industry-partner'};

    const templateSnap = isValidKey(project.journeyTemplateID)
      ? await transaction.get(db.collection('journeyTemplates').doc(project.journeyTemplateID))
      : null;
    const rawTemplate = templateSnap?.exists ? templateSnap.data() : null;
    const publishedTemplate = isPublishedTemplateForProject(rawTemplate, project) ? rawTemplate : null;

    const cohortSnap = isValidKey(project.cohortID)
      ? await transaction.get(db.collection('cohorts').doc(project.cohortID))
      : null;
    const cohortCoordinatorID = cohortSnap?.exists ? cohortSnap.get('createdBy') : null;

    const milestoneSnaps = await Promise.all(candidateMilestoneRefs.map(ref => transaction.get(ref)));
    const milestonesByStudent = new Map(studentIDs.map(id => [id, []]));
    for (const snap of milestoneSnaps) {
      if (!snap.exists) continue;
      const data = snap.data() ?? {};
      if (data.projectID !== projectID) continue;
      if (!milestonesByStudent.has(data.studentID)) continue;
      milestonesByStudent.get(data.studentID).push({...data, id: snap.id});
    }

    // Collect partner decision refs to verify atomically inside the transaction.
    const decisionReads = new Map();
    const studentChecks = [];
    const incompleteStudentIDs = [];

    for (const studentID of studentIDs) {
      const studentMilestones = milestonesByStudent.get(studentID) ?? [];
      if (!isStudentAcademicallyComplete(studentMilestones, publishedTemplate)) {
        incompleteStudentIDs.push(studentID);
        continue;
      }

      const launch = studentMilestones.find(m => m.stage === 'launch');
      const landing = studentMilestones.find(m => m.stage === 'landing');
      const launchSubID = launch?.currentSubmissionID;
      const landingSubID = landing?.currentSubmissionID;

      if (!launch || !landing || landing.status !== 'approved' ||
          !isValidKey(launchSubID) || !isValidKey(landingSubID)) {
        incompleteStudentIDs.push(studentID);
        continue;
      }

      if (!decisionReads.has(launchSubID)) {
        decisionReads.set(launchSubID, db.collection('partnerProjectDecisions').doc(launchSubID));
      }
      if (!decisionReads.has(landingSubID)) {
        decisionReads.set(landingSubID, db.collection('partnerProjectDecisions').doc(landingSubID));
      }
      studentChecks.push({studentID, launch, landing, launchSubID, landingSubID});
    }

    if (incompleteStudentIDs.length > 0) {
      return {status: 'incomplete', reason: 'students-incomplete', incompleteStudentIDs};
    }

    const decisionEntries = Array.from(decisionReads.entries());
    const decisionSnaps = await Promise.all(decisionEntries.map(([, ref]) => transaction.get(ref)));
    const decisionsByID = new Map();
    decisionEntries.forEach(([id], idx) => {
      const snap = decisionSnaps[idx];
      if (snap.exists) decisionsByID.set(id, snap.data());
    });

    for (const check of studentChecks) {
      const proposalDecision = decisionsByID.get(check.launchSubID);
      const finalDecision = decisionsByID.get(check.landingSubID);
      const validProposal = isValidPartnerDecision(proposalDecision, {
        submissionID: check.launchSubID,
        milestoneID: check.launch.id,
        projectID,
        studentID: check.studentID,
        kind: 'proposalApproval',
        partnerIDs
      });
      const validFinal = isValidPartnerDecision(finalDecision, {
        submissionID: check.landingSubID,
        milestoneID: check.landing.id,
        projectID,
        studentID: check.studentID,
        kind: 'finalSignOff',
        partnerIDs,
        proposalMilestoneID: check.launch.id
      });
      if (!validProposal || !validFinal) {
        incompleteStudentIDs.push(check.studentID);
      }
    }

    if (incompleteStudentIDs.length > 0) {
      return {status: 'incomplete', reason: 'partner-signoff-incomplete', incompleteStudentIDs};
    }

    const coordinatorIDs = uniqueValidIDs(
      Array.isArray(project.coordinatorIDs) && project.coordinatorIDs.length > 0
        ? project.coordinatorIDs
        : (isValidKey(cohortCoordinatorID) ? [cohortCoordinatorID] : [])
    );
    const recipients = uniqueValidIDs([
      ...studentIDs,
      ...supervisorIDs,
      ...partnerIDs,
      ...coordinatorIDs
    ]);
    const notificationID = `${projectID}_projectCompleted`;
    const notificationRefs = recipients.map(uid => ({
      uid,
      ref: db.collection('users').doc(uid).collection('notifications').doc(notificationID)
    }));
    const existingNotifications = await Promise.all(notificationRefs.map(({ref}) => transaction.get(ref)));

    const timestamp = FieldValue.serverTimestamp();
    transaction.update(projectRef, {
      status: 'completed',
      completedAt: timestamp,
      updatedAt: timestamp
    });

    const projectTitle = typeof project.title === 'string' && project.title.trim().length > 0
      ? project.title.trim()
      : 'your project';
    let notifiedCount = 0;
    notificationRefs.forEach(({uid, ref}, idx) => {
      if (existingNotifications[idx].exists) return;
      transaction.set(ref, {
        id: notificationID,
        recipientID: uid,
        title: 'Project completed',
        message: `${projectTitle} has been completed and closed after academic approval and partner final sign-off.`,
        destination: 'project',
        recordID: projectID,
        createdAt: timestamp,
        readAt: null
      });
      notifiedCount += 1;
    });

    return {
      status: 'closed',
      projectID,
      studentCount: studentIDs.length,
      notifiedCount
    };
  });
}
