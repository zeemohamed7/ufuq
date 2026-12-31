import {getFirestore} from 'firebase-admin/firestore';
import {onDocumentCreated, onDocumentUpdated} from 'firebase-functions/v2/firestore';
import {evaluateAndCloseProject} from './project-closure.js';

export const closeProjectOnPartnerFinalSignOff = onDocumentCreated({
  document: 'partnerProjectDecisions/{decisionID}',
  region: 'us-central1',
  retry: true
}, async event => {
  const data = event.data?.data();
  if (!data || data.kind !== 'finalSignOff') return;
  if (typeof data.projectID !== 'string' || !data.projectID || data.projectID.includes('/')) return;
  await evaluateAndCloseProject(getFirestore(), data.projectID);
});

export const closeProjectOnMilestoneCompletion = onDocumentUpdated({
  document: 'milestones/{milestoneID}',
  region: 'us-central1',
  retry: true
}, async event => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!after || before?.status === after.status) return;
  if (after.status !== 'approved' && after.status !== 'notApplicable') return;
  if (typeof after.projectID !== 'string' || !after.projectID || after.projectID.includes('/')) return;
  await evaluateAndCloseProject(getFirestore(), after.projectID);
});
