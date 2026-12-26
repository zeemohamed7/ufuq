import {getFirestore} from 'firebase-admin/firestore';
import {warn} from 'firebase-functions/logger';
import {onDocumentUpdated} from 'firebase-functions/v2/firestore';
import {provisionAcceptedPlacement} from './accepted-placement.js';

export const provisionAcceptedApplication = onDocumentUpdated({
  document: 'applications/{applicationID}', region: 'us-central1', retry: true
}, async event => {
  if (event.data?.before.get('status') !== 'offered' || event.data?.after.get('status') !== 'accepted') return;
  const result = await provisionAcceptedPlacement(getFirestore(), event.params.applicationID);
  if (result.status === 'blocked') {
    warn('Accepted placement needs provisioning review', {reason: result.reason});
  }
});
