import {getFirestore} from 'firebase-admin/firestore';
import {onDocumentWritten} from 'firebase-functions/v2/firestore';
import {syncStudentDisplay} from './student-display.js';

export const syncProjectStudentDisplay = onDocumentWritten({
  document: 'projects/{projectID}', region: 'us-central1', retry: true
}, async event => {
  const ids = new Set([
    ...(event.data?.before.data()?.studentIDs ?? []),
    ...(event.data?.after.data()?.studentIDs ?? [])
  ]);
  for (const id of ids) {
    if (typeof id === 'string' && id && !id.includes('/')) {
      await syncStudentDisplay(getFirestore(), event.params.projectID, id);
    }
  }
});

export const syncStudentDisplayName = onDocumentWritten({
  document: 'users/{studentID}', region: 'us-central1', retry: true
}, async event => {
  const db = getFirestore();
  const projects = await db.collection('projects')
    .where('studentIDs', 'array-contains', event.params.studentID).get();
  for (const project of projects.docs) {
    await syncStudentDisplay(db, project.id, event.params.studentID);
  }
});
