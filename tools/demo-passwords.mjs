// Update only existing synthetic demo logins. Never recreate users or touch Firestore.
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {people} from './demo-catalogue.mjs';

const projectId = 'ufuq-afa76';
const password = process.env.UFUQ_DEMO_PASSWORD;
if (process.argv.length !== 3 || process.argv[2] !== '--confirm='+projectId ||
    !password || password.length < 6 || process.env.FIREBASE_AUTH_EMULATOR_HOST)
  throw Error('Hosted demo only. Set UFUQ_DEMO_PASSWORD and confirm the target project.');

process.env.GOOGLE_CLOUD_QUOTA_PROJECT = projectId;
const app = initializeApp({projectId});
try {
  const auth = getAuth(app);
  const roster = people.map(([uid])=>({uid}));
  const {users} = await auth.getUsers(roster);
  if (!roster.every(({uid})=>users.some(user=>user.uid===uid && user.email===uid+'@ufuq.test')))
    throw Error('Demo account mismatch. No passwords changed.');
  let changed = 0;
  for (const {uid} of roster) {
    try {
      await auth.updateUser(uid,{password});
      changed++;
    } catch (error) {
      console.error('Update stopped at',uid,'after',changed,'successful changes.',error.code);
      process.exitCode = 1;
      break;
    }
  }
  console.log('Updated',changed,'of',roster.length,'demo accounts.');
} finally {
  await deleteApp(app);
}
