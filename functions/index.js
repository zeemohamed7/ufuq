import {initializeApp} from 'firebase-admin/app';

initializeApp();

// CVs use direct Cloudinary REST uploads; retain main's supervisor projections.
export {syncProjectStudentDisplay, syncStudentDisplayName} from './student-display-triggers.js';

import {FieldValue, getFirestore} from 'firebase-admin/firestore';
import {onDocumentCreated} from 'firebase-functions/v2/firestore';
import {processPartnerRequest} from './partner-contacts.js';

export const managePartnerContacts = onDocumentCreated({
  document: 'partnerOrganisationRequests/{id}', region: 'us-central1', retry: true
}, event => processPartnerRequest(getFirestore(), event.data.ref, () => FieldValue.serverTimestamp()));
