import {FieldValue} from 'firebase-admin/firestore';

function isID(value) {
  return typeof value === 'string' && value.length > 0 && !value.includes('/');
}

function hasRole(account, id, role) {
  return account?.id === id && account.status === 'active' && account.roles?.includes(role);
}

// Keep existing assignments intact and create both records in the same transaction.
export async function provisionAcceptedPlacement(db, applicationID) {
  if (!isID(applicationID)) return {status: 'ineligible'};
  const appRef = db.collection('applications').doc(applicationID);
  const memberRef = db.collection('projectMemberships').doc(applicationID);
  const projectRef = db.collection('projects').doc(applicationID);

  return db.runTransaction(async transaction => {
    const [applicationDoc, membershipDoc, projectDoc] = await transaction.getAll(appRef, memberRef, projectRef);
    const application = applicationDoc.data();
    if (application?.status !== 'accepted') return {status: 'ineligible'};
    const {studentID, opportunityID} = application;
    if (application.id !== applicationID || !isID(studentID) || !isID(opportunityID)) {
      return {status: 'blocked', reason: 'invalid-application'};
    }
    if (membershipDoc.exists) {
      const membership = membershipDoc.data();
      if (membership.id !== applicationID || membership.applicationID !== applicationID ||
          membership.studentID !== studentID || !isID(membership.projectID)) {
        return {status: 'blocked', reason: 'invalid-membership'};
      }
      const assigned = membership.projectID === projectRef.id
        ? projectDoc.data()
        : (await transaction.get(db.collection('projects').doc(membership.projectID))).data();
      return assigned?.opportunityID === opportunityID && assigned.studentIDs?.includes(studentID)
        ? {status: 'existing', projectID: membership.projectID}
        : {status: 'blocked', reason: 'invalid-existing-project'};
    }
    if (projectDoc.exists) return {status: 'blocked', reason: 'project-id-conflict'};

    const [studentDoc, profileDoc, listingDoc] = await transaction.getAll(
      db.collection('users').doc(studentID),
      db.collection('studentProfiles').doc(studentID),
      db.collection('opportunities').doc(opportunityID)
    );
    const listing = listingDoc.data();
    const profile = profileDoc.data();
    if (!hasRole(studentDoc.data(), studentID, 'student') || profile?.id !== studentID || !isID(profile.cohortID)) {
      return {status: 'blocked', reason: 'student-cohort-unavailable'};
    }
    if (listing?.id !== opportunityID || !['published', 'closed'].includes(listing.status) ||
        !isID(listing.publisherID) || listing.publisherID === studentID || !listing.title?.trim()) {
      return {status: 'blocked', reason: 'invalid-opportunity'};
    }

    const cohortID = profile.cohortID;
    const [cohortDoc, enrollmentDoc, publisherDoc] = await transaction.getAll(
      db.collection('cohorts').doc(cohortID),
      db.collection('studentEnrollments').doc(studentID + '_' + cohortID),
      db.collection('users').doc(listing.publisherID)
    );
    const cohort = cohortDoc.data();
    const enrollment = enrollmentDoc.data();
    if (cohort?.id !== cohortID || cohort.isActive !== true || enrollment?.status !== 'active' ||
        enrollment.studentID !== studentID || enrollment.cohortID !== cohortID ||
        enrollment.programmeID !== cohort.programmeID) {
      return {status: 'blocked', reason: 'inactive-enrollment'};
    }

    const publisher = publisherDoc.data();
    const partner = hasRole(publisher, listing.publisherID, 'industryPartner');
    if (!partner && !hasRole(publisher, listing.publisherID, 'supervisor')) {
      return {status: 'blocked', reason: 'invalid-publisher'};
    }

    const templates = await transaction.get(db.collection('journeyTemplates').where('cohortID', '==', cohortID));
    const published = templates.docs.filter(doc => {
      const value = doc.data();
      return value.id === doc.id && value.publishedAt?.toMillis?.() > 0 &&
        Number.isSafeInteger(value.version) && value.version > 0 && value.stages?.length > 0;
    }).sort((a, b) => b.data().version - a.data().version);
    if (!published.length || published[0].data().version === published[1]?.data().version) {
      return {status: 'blocked', reason: 'published-journey-unavailable'};
    }

    const supervisorID = listing.supervisorID ?? (partner ? null : listing.publisherID);
    const supervisorIDs = [];
    const supervisorNames = {};
    if (isID(supervisorID) && supervisorID !== studentID) {
      const [user, participation] = await transaction.getAll(
        db.collection('users').doc(supervisorID),
        db.collection('supervisorParticipations').doc(supervisorID + '_' + cohortID)
      );
      const assignment = participation.data();
      if (hasRole(user.data(), supervisorID, 'supervisor') && assignment?.status === 'active' &&
          assignment.supervisorID === supervisorID && assignment.cohortID === cohortID) {
        supervisorIDs.push(supervisorID);
        if (user.data().displayName) supervisorNames[supervisorID] = user.data().displayName;
      }
    }

    transaction.create(projectRef, {
      id: projectRef.id, opportunityID, title: listing.title,
      studentIDs: [studentID], supervisorIDs, supervisorNames,
      industryPartnerIDs: partner ? [listing.publisherID, ...(listing.contactIDs ?? [])] : [],
      coordinatorIDs: [], cohortID, journeyTemplateID: published[0].id,
      status: 'active', createdAt: FieldValue.serverTimestamp()
    });
    transaction.create(memberRef, {
      id: applicationID, applicationID, projectID: projectRef.id, studentID,
      joinedAt: FieldValue.serverTimestamp()
    });
    return {status: 'created', projectID: projectRef.id};
  });
}
