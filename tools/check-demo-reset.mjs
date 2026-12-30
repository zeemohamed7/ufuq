// Only run with the isolated Auth and Firestore emulators after local-demo.mjs --check.
import assert from 'node:assert/strict';
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {buildDemo} from './demo-data.mjs';
import {inventory,publishFiles,replaceData} from './demo-reset.mjs';

assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:19099');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:18080');
const app = initializeApp({projectId:'ufuq-afa76'});
const auth = getAuth(app);
const db = getFirestore(app);
try {
  await auth.createUser({uid:'old-user'});
  const orphan = db.doc('old/missing/children/test');
  await orphan.set({old:true});
  const old = await inventory(auth,db);
  assert(old.uids.includes('old-user'));
  const demo = buildDemo('-check');
  await assert.rejects(publishFiles(demo.records,async()=>new Response('',{status:400})),/Upload failed/);
  assert((await orphan.get()).exists);
  const assets = new Map();
  await publishFiles(demo.records,async(url,options)=>{
    if (!options.body) return new Response(assets.get(url));
    const id = options.body.get('public_id');
    const blob = options.body.get('file');
    assert(id.includes('-check.'));
    const secure_url = 'https://res.cloudinary.com/hkzrvbvf/raw/upload/v123/'+id;
    assets.set(secure_url,blob);
    return Response.json({secure_url,public_id:id,bytes:blob.size,version:123});
  });
  await replaceData(auth,db,old,demo,()=>'Local-only-test123!');
  assert(!(await orphan.get()).exists);
  assert(!(await inventory(auth,db)).uids.includes('old-user'));
  const cv = (await db.doc('studentProfiles/zainab').get()).get('cv');
  assert(assets.has(cv.downloadURL));
  assert(!JSON.stringify([...demo.records]).includes('/v000000/'));
  console.log('Reset passed with simulated Cloudinary uploads.');
} finally {
  await deleteApp(app);
}
