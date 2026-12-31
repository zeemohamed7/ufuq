import assert from 'node:assert/strict';
import {demoFiles} from './demo-files.mjs';
import {writeDemo} from './demo-data.mjs';
import {validateDemo} from './demo-validation.mjs';

export async function inventory(auth,db) {
  const uids = [];
  let token;
  do {
    const page = await auth.listUsers(1000,token);
    uids.push(...page.users.map(user=>user.uid));
    token = page.pageToken;
  } while (token);
  return {uids, roots:await db.listCollections()};
}

// The app requires versioned raw assets with IDs matching their Firestore metadata.
export async function publishFiles(records,request=fetch) {
  const urls = new Map();
  for (const [path,bytes] of demoFiles()) {
    const [prefix,id] = path.split('/v000000/');
    assert.equal(prefix,'/hkzrvbvf/raw/upload');
    const cv = id.endsWith('.pdf');
    const form = new FormData();
    form.set('public_id',id);
    form.set('upload_preset',cv ? 'ufuq_cv_unsigned' : 'ufuq_launch_unsigned');
    form.set('file',new Blob([bytes],{type:cv?'application/pdf':'application/json'}),id.split('/').at(-1));
    const result = await request('https://api.cloudinary.com/v1_1'+prefix,
      {method:'POST',body:form,redirect:'error',signal:AbortSignal.timeout(30000)});
    assert(result.ok,'Upload failed for '+id+' ('+result.status+'). Check the unsigned presets.');
    const asset = await result.json();
    assert.equal(asset.public_id,id);
    assert.equal(asset.bytes,bytes.length);
    assert(Number.isSafeInteger(asset.version) && asset.version>0);
    assert.equal(asset.secure_url,'https://res.cloudinary.com'+prefix+'/v'+asset.version+'/'+id);
    const download = await request(asset.secure_url,{redirect:'error',signal:AbortSignal.timeout(30000)});
    assert(download.ok && bytes.equals(Buffer.from(await download.arrayBuffer())),'Cannot verify '+id);
    urls.set('https://res.cloudinary.com'+path,asset.secure_url);
  }
  function replace(value) {
    if (typeof value==='string' && value.includes('/v000000/')) {
      assert(urls.has(value),'Unregistered demo file');
      return urls.get(value);
    }
    if (Array.isArray(value)) return value.map(replace);
    if (value && Object.getPrototypeOf(value)===Object.prototype)
      return Object.fromEntries(Object.entries(value).map(([key,item])=>[key,replace(item)]));
    return value;
  }
  for (const [path,data] of records) records.set(path,replace(data));
}

export async function replaceData(auth,db,{uids,roots},demo,passwordFor) {
  assert(demo.users.length && demo.records.size);
  for (const {uid} of demo.users) assert(passwordFor(uid)?.length>=16);
  for (let i=0;i<uids.length;i+=1000) {
    const result = await auth.deleteUsers(uids.slice(i,i+1000));
    assert.equal(result.failureCount,0,'Failed to delete some accounts');
  }
  for (const root of roots) await db.recursiveDelete(root);
  const remaining = await inventory(auth,db);
  assert(!remaining.uids.length && !remaining.roots.length,'Data remains. Stop other writers and retry.');
  await writeDemo(auth,db,demo,passwordFor,{syncDisplays:true});
  const saved = await auth.listUsers(1000);
  assert.deepEqual(new Set(saved.users.map(u=>u.email)),new Set(demo.users.map(u=>u.email)));
  const paths = [...demo.records.keys()];
  for (let i=0;i<paths.length;i+=100) {
    const docs = await db.getAll(...paths.slice(i,i+100).map(path=>db.doc(path)));
    for (const doc of docs) assert(doc.exists,'Missing '+doc.ref.path);
  }
}

// Firestore-only replacement preserves existing Auth UIDs, passwords and verification flags.
export async function checkExistingDemoAccounts(auth, demo, {allowMissing = false} = {}) {
  const missing = [];
  for (const expected of demo.users) {
    let user;
    try { user = await auth.getUser(expected.uid); }
    catch (error) {
      if (!allowMissing || error.code !== 'auth/user-not-found') throw error;
      // A matching email under a different UID is a conflict, never an account to overwrite.
      try {
        await auth.getUserByEmail(expected.email);
        assert.fail('Hosted demo email belongs to another UID: ' + expected.uid);
      } catch (lookup) { if (lookup.code !== 'auth/user-not-found') throw lookup; }
      missing.push(expected);
      continue;
    }
    assert.equal(user.email, expected.email, 'Hosted demo identity mismatch: ' + expected.uid);
    assert(!user.disabled, 'Disabled demo identity: ' + expected.uid);
  }
  return missing;
}

export async function verifySeedRecords(db, demo) {
  const saved = new Map();
  const paths = [...demo.records.keys()];
  for (let i = 0; i < paths.length; i += 100) {
    const docs = await db.getAll(...paths.slice(i, i + 100).map(path => db.doc(path)));
    for (const doc of docs) {
      assert(doc.exists, 'Missing ' + doc.ref.path);
      saved.set(doc.ref.path, doc.data());
    }
  }
  return validateDemo(saved);
}

export async function replaceFirestoreData(auth, db, {roots}, demo) {
  validateDemo(demo.records);
  await checkExistingDemoAccounts(auth, demo);
  for (const root of roots) await db.recursiveDelete(root);
  assert.equal((await db.listCollections()).length, 0, 'Firestore still has documents. Stop other writers and retry.');
  const entries = [...demo.records];
  for (let i = 0; i < entries.length; i += 350) {
    const batch = db.batch();
    for (const [path, data] of entries.slice(i, i + 350)) {
      if (path.includes('/studentDisplay/')) batch.set(db.doc(path), data);
      else batch.create(db.doc(path), data);
    }
    await batch.commit();
  }
  await checkExistingDemoAccounts(auth, demo);
  return verifySeedRecords(db, demo);
}
