import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertSucceeds, assertFails} from '@firebase/rules-unit-testing';
import {collection, query, where, getDocs, doc, getDoc, setDoc, updateDoc, serverTimestamp, Timestamp, writeBatch} from 'firebase/firestore';

let env;
const root = 'programme-scope';
const coordinator = root + '-coordinator';
const own = root + '-own';
const other = root + '-other';
const programme = root + '-ict';
const outside = root + '-business';
const db = () => env.authenticatedContext(coordinator).firestore();
const read = path => getDoc(doc(db(), path));
async function seed(records) {
  await env.withSecurityRulesDisabled(async context => {
    for (const [path, data] of Object.entries(records)) await setDoc(doc(context.firestore(), path), data);
  });
}
before(async () => {
  const [host, port] = process.env.FIRESTORE_EMULATOR_HOST.split(':');
  env = await initializeTestEnvironment({projectId: 'demo-ufuq', firestore: {
    host, port: Number(port), rules: await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || new URL('../../firestore.rules', import.meta.url), 'utf8')
  }});
  const stamp = Timestamp.fromMillis(1000);
  await seed({
    ['users/' + coordinator]: {id: coordinator, status: 'active', roles: ['coordinator']},
    ['coordinatorAccess/' + coordinator]: {id: coordinator, programmeID: programme,
      programmeIDs: [outside, programme], cohortIDs: [own, other]},
    ['programmes/' + programme]: {id: programme, name: 'ICT', isActive: true},
    ['programmes/' + outside]: {id: outside, name: 'Business', isActive: true},
    ['cohorts/' + own]: {id: own, programmeID: programme, isActive: true},
    ['cohorts/' + other]: {id: other, programmeID: outside, isActive: true},
    ['academicDirectory/' + own + '/accounts/student']: {id: 'student', cohortID: own},
    ['academicDirectory/' + other + '/accounts/student']: {id: 'student', cohortID: other},
    ['journeyTemplates/' + own]: {id: own, cohortID: own, version: 1, stages: [{stage: 'proposal'}], publishedAt: stamp},
    ['journeyTemplates/' + other]: {id: other, cohortID: other, version: 1, stages: [{stage: 'proposal'}], publishedAt: stamp}
  });
});
after(async () => env?.cleanup());

test('Home and Cohort can list projects only in the assigned programme', async () => {
  const projects = collection(db(), 'projects');
  const list = id => getDocs(query(projects, where('cohortID', '==', id)));
  await assertSucceeds(list(own));
  await assertFails(list(other));
});

test('single programme excludes stale foreign cohort grants from management and structure', async () => {
  for (const prefix of ['cohorts/', 'journeyTemplates/']) {
    await assertSucceeds(read(prefix + own));
    await assertFails(read(prefix + other));
  }
  await assertSucceeds(read('academicDirectory/' + own + '/accounts/student'));
  await assertFails(read('academicDirectory/' + other + '/accounts/student'));
  const draft = cohortID => ({cohortID, version: 2, stages: [{stage: 'proposal'}], updatedBy: coordinator});
  await assertSucceeds(setDoc(doc(db(), 'journeyTemplateDrafts/' + own), draft(own)));
  await assertFails(setDoc(doc(db(), 'journeyTemplateDrafts/' + other), draft(other)));
  const template = cohortID => ({id: cohortID + '-v2', cohortID, version: 2,
    stages: [{stage: 'proposal'}], publishedAt: serverTimestamp()});
  await assertSucceeds(setDoc(doc(db(), 'journeyTemplates/' + own + '-v2'), template(own)));
  await assertFails(setDoc(doc(db(), 'journeyTemplates/' + other + '-v2'), template(other)));
  await assertFails(updateDoc(doc(db(), 'cohorts/' + other), {isActive: false, updatedBy: coordinator, updatedAt: serverTimestamp()}));
});

test('coordinator cannot change their programme and reassignment revokes old scope', async () => {
  await assertFails(updateDoc(doc(db(), 'coordinatorAccess/' + coordinator), {programmeID: outside}));
  await seed({['coordinatorAccess/' + coordinator]: {id: coordinator, programmeID: outside, cohortIDs: [own, other]}});
  await assertFails(read('cohorts/' + own));
  await assertSucceeds(read('cohorts/' + other));
  await assertFails(read('journeyTemplates/' + own));
  await assertSucceeds(read('journeyTemplates/' + other));
});

test('legacy multi-programme grants cannot select a later programme', async () => {
  await seed({['coordinatorAccess/' + coordinator]: {id: coordinator, programmeIDs: [programme, outside], cohortIDs: [own, other]}});
  await assertSucceeds(read('cohorts/' + own));
  await assertFails(read('cohorts/' + other));
  await seed({['coordinatorAccess/' + coordinator]: {id: coordinator, cohortIDs: [own, other]}});
  await assertSucceeds(read('cohorts/' + own));
  await assertFails(read('cohorts/' + other));
});

test('cohort creation cannot reorder a legacy grant to change the assigned programme', async () => {
  await seed({['coordinatorAccess/' + coordinator]: {id: coordinator, cohortIDs: [own, other]}});
  const id = root + '-created';
  const year = '2100-2101';
  const name = 'New ICT cohort';
  const reservation = programme + '|' + year + '|' + name.toLowerCase();
  const create = reorder => {
    const client = db();
    const batch = writeBatch(client);
    batch.set(doc(client, 'cohorts/' + id), {id, programmeID: programme, name, academicYear: year,
      isActive: true, createdBy: coordinator, updatedBy: coordinator,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp()});
    batch.set(doc(client, 'cohortCreationRequests/' + id), {id, requestID: 'request', cohortID: id,
      actorID: coordinator, programmeID: programme, scopeCohortID: own, name, academicYear: year,
      isActive: true, createdAt: serverTimestamp()});
    batch.set(doc(client, 'cohortNameReservations/' + reservation), {id: reservation, cohortID: id,
      programmeID: programme, academicYear: year, normalizedName: name.toLowerCase()});
    batch.update(doc(client, 'coordinatorAccess/' + coordinator), {
      cohortIDs: reorder ? [other, own, id] : [own, other, id], updatedAt: serverTimestamp()});
    return batch.commit();
  };
  await assertFails(create(true));
  await assertSucceeds(create(false));
  await assertSucceeds(read('cohorts/' + id));
  await assertFails(read('cohorts/' + other));
});
