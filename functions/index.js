import {initializeApp} from 'firebase-admin/app';

initializeApp();

// CVs use direct Cloudinary REST uploads; retain main's supervisor projections.
export {syncProjectStudentDisplay, syncStudentDisplayName} from './student-display-triggers.js';
export {
  closeProjectOnPartnerFinalSignOff,
  closeProjectOnMilestoneCompletion
} from './project-closure-triggers.js';
