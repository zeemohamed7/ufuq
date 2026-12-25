import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { deleteApp, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const run = promisify(execFile);
const projectId = 'demo-ufuq';

test('shared project migration preserves submitted revisions, evidence and feedback', {
  skip: !process.env.FIRESTORE_EMULATOR_HOST
}, async () => {
  const app = initializeApp({ projectId }, 'shared-migration');
  const db = getFirestore(app);
  const opportunity = 'migration-' + crypto.randomUUID();
  const sourceID = 'prior-' + opportunity;
  const projectID = 'opportunity_' + opportunity;
  const uid = 'migration-student';
  const milestoneID = sourceID + '_stage_0';
  const revisionID = milestoneID + '-revision';
  const batch = db.batch();
  batch.set(db.doc('projects/' + sourceID), {
    id: sourceID, opportunityID: opportunity, status: 'active', studentIDs: [uid],
    cohortID: 'cohort', journeyTemplateID: 'template', supervisorIDs: ['supervisor'],
    industryPartnerIDs: [], coordinatorIDs: []
  });
  batch.set(db.doc('projectMemberships/' + sourceID), { projectID: sourceID, studentID: uid });
  batch.set(db.doc('activePlacements/' + uid), { projectID: sourceID });
  batch.set(db.doc('milestones/' + milestoneID), {
    projectID: sourceID, studentID: uid, status: 'changesRequested', currentSubmissionID: revisionID
  });
  batch.set(db.doc('progressSubmissions/' + revisionID), { projectID: sourceID, milestoneID, studentID: uid, version: 1 });
  batch.set(db.doc('submissionReviews/' + revisionID), { submissionID: revisionID, feedback: 'Clarify scope.' });
  batch.set(db.doc('launchProposalPDFs/' + revisionID), { data: Buffer.from('synthetic evidence') });
  await batch.commit();

  const command = [fileURLToPath(new URL('./migrate-shared-placement-projects.js', import.meta.url)),
    '--project=' + projectId, '--opportunity=' + opportunity];
  try {
    await run(process.execPath, command);
    assert.equal((await db.doc('projects/' + projectID).get()).exists, false);
    for (const collection of ['files', 'messages', 'meetingRequests', 'teamMeetings', 'blockers', 'brief']) {
      const record = db.doc(`projects/${sourceID}/${collection}/record`);
      await record.set({value: 'preserve'});
      await assert.rejects(run(process.execPath, [...command, '--apply']), /Reconcile these records before migration/);
      assert.equal((await db.doc('projects/' + projectID).get()).exists, false);
      assert.equal((await db.doc('projects/' + sourceID).get()).get('status'), 'active');
      await record.delete();
    }
    await run(process.execPath, [...command, '--apply']);
    assert.deepEqual((await db.doc('projects/' + projectID).get()).get('studentIDs'), [uid]);
    assert.equal((await db.doc('activePlacements/' + uid).get()).get('projectID'), projectID);
    assert.equal((await db.doc('milestones/' + milestoneID).get()).get('currentSubmissionID'), revisionID);
    assert.equal((await db.doc('progressSubmissions/' + revisionID).get()).get('projectID'), projectID);
    assert.equal((await db.doc('submissionReviews/' + revisionID).get()).get('feedback'), 'Clarify scope.');
    assert.equal((await db.doc('launchProposalPDFs/' + revisionID).get()).get('data').toString(), 'synthetic evidence');
    await run(process.execPath, [...command, '--apply']);
  } finally {
    await deleteApp(app);
  }
});
