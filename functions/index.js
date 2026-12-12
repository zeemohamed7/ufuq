import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {onCall} from 'firebase-functions/v2/https';
import {createAcademicProvisioningHandlers} from './academic-provisioning.js';

initializeApp();

// CVs use direct Cloudinary REST uploads; retain main's supervisor projections.
export {syncProjectStudentDisplay, syncStudentDisplayName} from './student-display-triggers.js';

const academicProvisioning = createAcademicProvisioningHandlers({
  auth: getAuth(),
  db: getFirestore()
});

export const createCohort = onCall({region: 'us-central1'}, academicProvisioning.createCohort);
export const updateCohort = onCall({region: 'us-central1'}, academicProvisioning.updateCohort);
export const provisionAcademicAccounts = onCall(
  {region: 'us-central1'},
  academicProvisioning.provisionAcademicAccounts
);
