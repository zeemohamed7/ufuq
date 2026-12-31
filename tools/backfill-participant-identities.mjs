// Preview by default. Copies only trusted names and photo metadata, never emails.
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {demoCredential, demoFirestore} from './demo-credential.mjs';
const apply = process.argv.includes('--apply');
const projectId = process.env.GCLOUD_PROJECT || 'ufuq-afa76';
if (apply && !process.argv.includes(`--confirm=${projectId}`)) throw Error('Confirm the target project explicitly.');
const cli = process.argv.includes('--firebase-cli');
const app = initializeApp({projectId, credential: demoCredential(cli)});
const db = demoFirestore(app, cli);
try {
  const accounts = await db.collection('users').get();
  let count = 0;
  for (const account of accounts.docs) {
    const {displayName, avatar} = account.data();
    if (typeof displayName !== 'string' || !displayName.trim() || displayName.length > 120) continue;
    if (apply) {
      await db.runTransaction(async transaction => {
        const current = await transaction.get(account.ref);
        if (current.get('displayName') !== displayName || JSON.stringify(current.get('avatar')) !== JSON.stringify(avatar))
          throw Error('Account changed during backfill; retry.');
        transaction.set(db.collection('participantNames').doc(account.id), {displayName});
        transaction.set(db.collection('profilePhotos').doc(account.id), {avatar: avatar ?? null});
      });
    }
    count++;
  }
  console.log(`${apply ? 'Updated' : 'Would update'} ${count} name and photo projections.`);
} finally { await db.terminate(); await deleteApp(app); }
