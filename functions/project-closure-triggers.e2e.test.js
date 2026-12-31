/**
 * End-to-end integration test for shared-project automatic closure via live
 * Firebase Functions triggers (`closeProjectOnPartnerFinalSignOff` and
 * `closeProjectOnMilestoneCompletion`).
 *
 * Safe local emulator usage (preserves existing demo/emulator data by using
 * unique prefixed IDs and deleting all created test documents in `finally`):
 *
 *   1. Start the local Firebase emulators with Firestore + Functions enabled:
 *        Tests/FirebaseRules/node_modules/.bin/firebase emulators:start \
 *          --only auth,firestore,storage,functions --project ufuq-afa76
 *
 *   2. Run this test against the running local emulators:
 *        cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
 *          node --test project-closure-triggers.e2e.test.js
 *
 * Optional environment variables:
 *   - FIREBASE_PROJECT_ID (default: "ufuq-afa76")
 *   - FUNCTIONS_EMULATOR_HOST (default: "127.0.0.1:5001")
 *
 * If the local Functions emulator is not running, the test skips cleanly so
 * unit-only `npm test` runs without the Functions emulator still succeed.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import net from 'node:net';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getFirestore, Timestamp} from 'firebase-admin/firestore';

const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST;
const functionsHost = process.env.FUNCTIONS_EMULATOR_HOST ?? '127.0.0.1:5001';
const projectId = process.env.FIREBASE_PROJECT_ID ?? 'ufuq-afa76';

function isPortListening(hostPort) {
  const [host, portStr] = hostPort.split(':');
  const port = Number(portStr);
  if (!host || !Number.isInteger(port)) return Promise.resolve(false);
  return new Promise(resolve => {
    const socket = net.createConnection({host, port});
    socket.setTimeout(1000);
    socket.once('connect', () => {
      socket.destroy();
      resolve(true);
    });
    socket.once('timeout', () => {
      socket.destroy();
      resolve(false);
    });
    socket.once('error', () => {
      socket.destroy();
      resolve(false);
    });
  });
}

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

async function pollUntil(fn, timeoutMs = 10000, intervalMs = 300) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const value = await fn();
    if (value) return value;
    await sleep(intervalMs);
  }
  return null;
}

test('live Functions triggers keep shared project active until both students complete all requirements, then close once without duplicate notifications', async t => {
  if (!emulatorHost) {
    t.skip('Set FIRESTORE_EMULATOR_HOST (e.g. 127.0.0.1:8080) to run live trigger E2E tests.');
    return;
  }
  if (!(await isPortListening(functionsHost))) {
    t.skip(`Functions emulator not listening on ${functionsHost}; start emulators with --only auth,firestore,storage,functions to run.`);
    return;
  }

  const ts = Date.now();
  const prefix = `e2e_shared_${ts}`;
  const app = initializeApp({projectId}, `e2e-shared-closure-${ts}`);
  const db = getFirestore(app);

  const templateID = `${prefix}_tpl`;
  const projectDocID = `${prefix}_proj`;
  const cohortID = `${prefix}_cohort`;
  const stu1 = `${prefix}_stu1`;
  const stu2 = `${prefix}_stu2`;
  const sup = `${prefix}_sup`;
  const partner = `${prefix}_partner`;
  const coord = `${prefix}_coord`;
  const stakeholders = [stu1, stu2, sup, partner, coord];

  const createdRefs = [];
  const track = ref => {
    createdRefs.push(ref);
    return ref;
  };

  try {
    const now = Timestamp.now();

    await track(db.doc(`journeyTemplates/${templateID}`)).set({
      id: templateID,
      cohortID,
      version: 1,
      publishedAt: now,
      stages: [
        {stage: 'launch', title: 'Project Proposal', instructions: 'Submit proposal'},
        {stage: 'orbit', title: 'Biweekly Reflection 1', instructions: 'Submit reflection'},
        {stage: 'landing', title: 'Demo · Viva Voce', instructions: 'Final presentation'},
      ],
    });

    await track(db.doc(`projects/${projectDocID}`)).set({
      id: projectDocID,
      title: 'E2E Shared Closure Project',
      cohortID,
      status: 'active',
      journeyTemplateID: templateID,
      studentIDs: [stu1, stu2],
      supervisorIDs: [sup],
      industryPartnerIDs: [partner],
      coordinatorIDs: [coord],
      createdAt: now,
      updatedAt: now,
    });

    async function seedStage(studentID, stage, status, stageIndex) {
      const mID = `${prefix}_${studentID}_${stage}`;
      const sID = `${mID}_v1`;
      await track(db.doc(`milestones/${mID}`)).set({
        id: mID,
        projectID: projectDocID,
        studentID,
        stage,
        stageIndex,
        status,
        currentSubmissionID: sID,
        approvedAt: status === 'approved' ? now : null,
        updatedAt: now,
      });
      await track(db.doc(`progressSubmissions/${sID}`)).set({
        id: sID,
        projectID: projectDocID,
        milestoneID: mID,
        studentID,
        version: 1,
        submittedAt: now,
        createdAt: now,
      });
      return {mID, sID};
    }

    // Student 1: all academic stages approved + proposal approved
    const s1Launch = await seedStage(stu1, 'launch', 'approved', 0);
    await seedStage(stu1, 'orbit', 'approved', 1);
    const s1Landing = await seedStage(stu1, 'landing', 'approved', 2);

    await track(db.doc(`partnerProjectDecisions/${s1Launch.sID}`)).set({
      id: s1Launch.sID,
      projectID: projectDocID,
      studentID: stu1,
      milestoneID: s1Launch.mID,
      submissionID: s1Launch.sID,
      kind: 'proposalApproval',
      partnerID: partner,
      createdAt: now,
    });

    // Student 2: launch + landing approved, orbit still inProgress (outstanding academic requirement)
    const s2Launch = await seedStage(stu2, 'launch', 'approved', 0);
    const s2Orbit = await seedStage(stu2, 'orbit', 'inProgress', 1);
    const s2Landing = await seedStage(stu2, 'landing', 'approved', 2);

    await track(db.doc(`partnerProjectDecisions/${s2Launch.sID}`)).set({
      id: s2Launch.sID,
      projectID: projectDocID,
      studentID: stu2,
      milestoneID: s2Launch.mID,
      submissionID: s2Launch.sID,
      kind: 'proposalApproval',
      partnerID: partner,
      createdAt: now,
    });

    // 1. Only Student 1 receives partner final sign-off -> project must remain active
    await track(db.doc(`partnerProjectDecisions/${s1Landing.sID}`)).set({
      id: s1Landing.sID,
      projectID: projectDocID,
      studentID: stu1,
      milestoneID: s1Landing.mID,
      proposalMilestoneID: s1Launch.mID,
      submissionID: s1Landing.sID,
      kind: 'finalSignOff',
      partnerID: partner,
      createdAt: now,
    });
    await sleep(1500);

    let projSnap = await db.doc(`projects/${projectDocID}`).get();
    assert.equal(projSnap.get('status'), 'active', 'Project must stay active when only first student has final sign-off');

    // 2. Student 2 receives partner final sign-off while orbit is still inProgress -> project must remain active
    await track(db.doc(`partnerProjectDecisions/${s2Landing.sID}`)).set({
      id: s2Landing.sID,
      projectID: projectDocID,
      studentID: stu2,
      milestoneID: s2Landing.mID,
      proposalMilestoneID: s2Launch.mID,
      submissionID: s2Landing.sID,
      kind: 'finalSignOff',
      partnerID: partner,
      createdAt: now,
    });
    await sleep(1500);

    projSnap = await db.doc(`projects/${projectDocID}`).get();
    assert.equal(projSnap.get('status'), 'active', 'Project must stay active while second student has an open academic milestone');

    // 3. Student 2 orbit milestone transitions to approved -> closeProjectOnMilestoneCompletion closes project
    await db.doc(`milestones/${s2Orbit.mID}`).update({
      status: 'approved',
      approvedAt: Timestamp.now(),
      updatedAt: Timestamp.now(),
    });

    const closedSnap = await pollUntil(async () => {
      const snap = await db.doc(`projects/${projectDocID}`).get();
      return snap.get('status') === 'completed' ? snap : null;
    }, 10000);

    assert.ok(closedSnap, 'Project should close automatically once both students satisfy all requirements');
    assert.ok(closedSnap.get('completedAt'), 'Closed project should record completedAt');

    // 4. Every stakeholder receives exactly one deterministic completion notification
    const expectedNotifID = `${projectDocID}_projectCompleted`;
    for (const uid of stakeholders) {
      const notifs = await db.collection(`users/${uid}/notifications`).get();
      assert.equal(notifs.size, 1, `Expected 1 notification for ${uid}`);
      track(notifs.docs[0].ref);
      assert.equal(notifs.docs[0].id, expectedNotifID);
      assert.equal(notifs.docs[0].get('title'), 'Project completed');
    }

    // 5. Re-triggering an approved milestone update must not duplicate notifications
    await db.doc(`milestones/${s1Landing.mID}`).update({
      status: 'approved',
      updatedAt: Timestamp.now(),
    });
    await sleep(1500);

    for (const uid of stakeholders) {
      const notifs = await db.collection(`users/${uid}/notifications`).get();
      assert.equal(notifs.size, 1, `Expected no duplicate notification for ${uid}`);
    }

    // 6. Historical records remain intact
    for (const path of [
      `milestones/${s1Launch.mID}`,
      `milestones/${s1Landing.mID}`,
      `milestones/${s2Orbit.mID}`,
      `progressSubmissions/${s1Landing.sID}`,
      `partnerProjectDecisions/${s1Landing.sID}`,
      `partnerProjectDecisions/${s2Landing.sID}`,
    ]) {
      const snap = await db.doc(path).get();
      assert.ok(snap.exists, `Expected historical document to remain intact: ${path}`);
    }
  } finally {
    for (const ref of createdRefs.reverse()) {
      await ref.delete().catch(() => {});
    }
    await deleteApp(app);
  }
});
