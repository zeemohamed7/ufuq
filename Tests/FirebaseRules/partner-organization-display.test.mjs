import {readFile} from 'node:fs/promises';
import {after, before, test} from 'node:test';
import assert from 'node:assert/strict';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment
} from '@firebase/rules-unit-testing';
import {doc, getDoc, setDoc, updateDoc} from 'firebase/firestore';

const projectID = 'demo-ufuq-partner-organization-display';
const projectPath = 'projects/opportunity_listing';
let env;

const db = uid => env.authenticatedContext(uid).firestore();

before(async () => {
  const [host, port] = process.env.FIRESTORE_EMULATOR_HOST.split(':');
  env = await initializeTestEnvironment({
    projectId: projectID,
    firestore: {
      host,
      port: Number(port),
      rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8')
    }
  });
  await env.withSecurityRulesDisabled(async context => {
    const firestore = context.firestore();
    const records = {
      'users/partner': {status: 'active', roles: ['industryPartner']},
      'users/otherPartner': {status: 'active', roles: ['industryPartner']},
      'users/student': {status: 'active', roles: ['student']},
      'users/supervisor': {status: 'active', roles: ['supervisor']},
      'studentEnrollments/student_cohort': {
        studentID: 'student', cohortID: 'cohort', status: 'active'
      },
      'supervisorParticipations/supervisor_cohort': {
        supervisorID: 'supervisor', cohortID: 'cohort', status: 'active'
      },
      'opportunities/listing': {
        id: 'listing',
        publisherID: 'partner',
        contactIDs: [],
        organizationName: 'Example Works',
        status: 'closed'
      },
      [projectPath]: {
        id: 'opportunity_listing',
        opportunityID: 'listing',
        studentIDs: ['student'],
        supervisorIDs: ['supervisor'],
        industryPartnerIDs: ['partner'],
        coordinatorIDs: [],
        cohortID: 'cohort',
        status: 'active'
      }
    };
    for (const [path, data] of Object.entries(records)) {
      await setDoc(doc(firestore, path), data);
    }
  });
});

after(async () => {
  await env?.cleanup();
});

test('assigned project members can set only the linked organization name', async () => {
  await assertSucceeds(updateDoc(doc(db('student'), projectPath), {
    industryPartnerOrganizationName: 'Example Works'
  }));
  await assertSucceeds(getDoc(doc(db('student'), projectPath)));
  await assertSucceeds(getDoc(doc(db('supervisor'), projectPath)));

  await assertFails(updateDoc(doc(db('student'), projectPath), {
    industryPartnerOrganizationName: 'Forged name'
  }));
  await assertFails(updateDoc(doc(db('otherPartner'), projectPath), {
    industryPartnerOrganizationName: 'Example Works'
  }));
  await assertFails(updateDoc(doc(db('partner'), projectPath), {
    industryPartnerOrganizationName: 'Forged name'
  }));
  await assertFails(updateDoc(doc(db('partner'), projectPath), {
    industryPartnerOrganizationName: 'Example Works',
    title: 'Unexpected project edit'
  }));
});
