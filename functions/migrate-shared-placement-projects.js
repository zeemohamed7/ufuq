import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const args = process.argv.slice(2);
const projectId = args.find(value => value.startsWith('--project='))?.slice(10);
const opportunityID = args.find(value => value.startsWith('--opportunity='))?.slice(14);
const apply = args.includes('--apply');
if (!projectId || !opportunityID || opportunityID.includes('/')) {
  throw new Error('Usage: node functions/migrate-shared-placement-projects.js --project=ID --opportunity=ID [--apply]');
}
if (process.env.FIRESTORE_EMULATOR_HOST && !projectId.startsWith('demo-')) {
  throw new Error('Use a demo project ID with the emulator.');
}

const db = getFirestore(initializeApp({ projectId, credential: applicationDefault() }));
const target = db.collection('projects').doc('opportunity_' + opportunityID);

try {
  const result = await db.runTransaction(async tx => {
    const projects = await tx.get(db.collection('projects').where('opportunityID', '==', opportunityID));
    const active = projects.docs.filter(project => project.get('status') === 'active');
    const sources = active.filter(project => project.id !== target.id);
    if (!sources.length) return { projectsMoved: 0 };
    const canonical = active.find(project => project.id === target.id) ?? sources[0];
    const targetSnapshot = await tx.get(target);
    if (targetSnapshot.exists && targetSnapshot.get('status') !== 'active') {
      throw new Error('The shared project ID is already occupied by an inactive project.');
    }
    const fields = canonical.data();
    for (const project of active) {
      for (const key of ['cohortID', 'journeyTemplateID', 'supervisorIDs', 'industryPartnerIDs', 'coordinatorIDs']) {
        const normalize = value => Array.isArray(value) ? [...value].sort() : value;
        if (JSON.stringify(normalize(project.get(key))) !== JSON.stringify(normalize(fields[key]))) {
          throw new Error('Projects have different academic or staff assignments. Reconcile access before migrating.');
        }
      }
    }
    const students = active.flatMap(project => project.get('studentIDs') ?? []);
    if (!students.length || new Set(students).size !== students.length) {
      throw new Error('Expected one active project per student before migration.');
    }
    const names = Object.assign({}, ...active.map(project => project.get('supervisorNames') ?? {}));
    const updates = [];
    const projections = [];
    let milestonesMoved = 0;
    let submissionsMoved = 0;
    for (const from of sources) {
      const roster = new Set(from.get('studentIDs'));
      const protectedCollections = ['files', 'messages', 'meetingRequests', 'teamMeetings', 'blockers', 'brief'];
      const [members, milestones, submissions, display, ...protectedRecords] = await Promise.all([
        ...['projectMemberships', 'milestones', 'progressSubmissions'].map(collection =>
          tx.get(db.collection(collection).where('projectID', '==', from.id))),
        tx.get(from.ref.collection('studentDisplay')),
        ...protectedCollections.map(collection => tx.get(from.ref.collection(collection).limit(1)))
      ]);
      if (protectedRecords.some(snapshot => !snapshot.empty)) {
        throw new Error('A source project contains files, messages, meetings, blockers or a brief. Reconcile these records before migration.');
      }
      if (members.size !== roster.size ||
          new Set(members.docs.map(member => member.get('studentID'))).size !== roster.size) {
        throw new Error('A source project has missing or duplicate placement memberships.');
      }
      const byMilestone = new Map(milestones.docs.map(record => [record.id, record.get('studentID')]));
      for (const sub of submissions.docs) {
        if (byMilestone.get(sub.get('milestoneID')) !== sub.get('studentID')) {
          throw new Error('A submission does not match a milestone owned by its student.');
        }
      }
      for (const record of [...members.docs, ...milestones.docs, ...submissions.docs]) {
        if (!roster.has(record.get('studentID'))) throw new Error('A Journey record is outside the source roster.');
        updates.push([record.ref, { projectID: target.id }]);
      }
      for (const member of members.docs) {
        const uid = member.get('studentID');
        const slot = db.collection('activePlacements').doc(uid);
        const current = await tx.get(slot);
        if (current.exists && current.get('projectID') !== from.id) {
          throw new Error('A student already has a different active placement.');
        }
        projections.push([slot, { projectID: target.id }]);
        const onboarding = await tx.get(db.doc('users/' + uid + '/placementOnboarding/' + from.id));
        if (onboarding.exists) {
          projections.push([db.doc('users/' + uid + '/placementOnboarding/' + target.id),
            { ...onboarding.data(), projectID: target.id }]);
        }
      }
      for (const record of display.docs) {
        if (roster.has(record.id)) projections.push([target.collection('studentDisplay').doc(record.id), record.data()]);
      }
      // Preserve source projects for administrative traceability and remove their old roster.
      updates.push([from.ref, { status: 'completed', studentIDs: [], supersededByProjectID: target.id }]);
      milestonesMoved += milestones.size;
      submissionsMoved += submissions.size;
    }
    if (updates.length + projections.length + 1 > 500) throw new Error('This migration exceeds one atomic transaction.');
    if (apply) {
      tx.set(target, { ...fields, id: target.id, studentIDs: students, supervisorNames: names });
      for (const [ref, data] of updates) tx.update(ref, data);
      for (const [ref, data] of projections) tx.set(ref, data);
    }
    // Reviews and encrypted PDFs reference submission IDs, which the migration preserves.
    return { projectsMoved: sources.length, students: students.length, milestonesMoved, submissionsMoved };
  });
  console.log(JSON.stringify({ mode: apply ? 'apply' : 'preview', opportunityID, ...result }));
} finally {
  await db.terminate();
}
