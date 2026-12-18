import test from 'node:test';
import assert from 'node:assert/strict';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {importRoster, readRoster, validateTarget} from './import-university-accounts.js';

test('normalizes a mixed CSV with quoted names and optional existing UIDs', () => {
  const rows = readRoster('\uFEFFEmail,Name,Role,UID\r\n TEST@Example.org ,"Doe, Jo",Student,abc\r\ns@example.org,Sam, supervisor ,');
  assert.deepEqual(rows[0], {row:2,email:'test@example.org',name:'Doe, Jo',role:'student',uid:'abc'});
  assert.equal(rows[1].role,'supervisor');
});

test('rejects duplicate, malformed, empty and privileged inputs', () => {
  for (const data of ['', 'a@b.c,A,student\nA@b.c,B,supervisor','bad,A,student','a@b.c,,supervisor',
    'a@b.c,A,coordinator','a@b.c,A,industryPartner','a@b.c,"broken,student','a@b.c,A,student,password']) {
    assert.throws(() => readRoster('email,name,role\n' + data));
  }
});

test('refuses mixed hosted and emulator targets and missing project', () => {
  const local = {FIREBASE_AUTH_EMULATOR_HOST:'localhost:9099',FIRESTORE_EMULATOR_HOST:'127.0.0.1:8080'};
  assert.equal(validateTarget('demo-ufuq', local),'emulator');
  assert.equal(validateTarget('example-project', {}),'hosted');
  assert.throws(() => validateTarget('demo-ufuq', {}));
  assert.throws(() => validateTarget(undefined, {}));
  assert.throws(() => validateTarget('example-project', local));
  assert.throws(() => validateTarget('demo-ufuq', {...local,FIRESTORE_EMULATOR_HOST:''}));
});

test('Auth + Firestore roster import', {skip: !process.env.FIRESTORE_EMULATOR_HOST}, async t => {
  const projectId = 'demo-ufuq';
  assert.equal(validateTarget(projectId),'emulator');
  const app = initializeApp({projectId},'roster');
  t.after(() => deleteApp(app));
  const auth = getAuth(app), db = getFirestore(app);
  const logs = [];
  const run = (csv,apply=false) => importRoster({auth,db,rows:readRoster(csv),apply,log:x=>logs.push(x)});
  const csv = 'email,name,role\nnew@example.org,Student Name,student\nexisting@example.org,Staff Name,supervisor';
  const registry = email => db.collection('universityAccounts').doc(email);
  const existing = await auth.createUser({email:'existing@example.org',displayName:'Original',
    password:'Emulator-only-123!',emailVerified:true});
  await t.test('dry run makes no writes',async()=>{
    assert.deepEqual(await run(csv),{createAuthAndRegistry:1,createRegistry:1,unchanged:0,conflicts:0});
    await assert.rejects(auth.getUserByEmail('new@example.org'),{code:'auth/user-not-found'});
    assert.equal((await registry(existing.email).get()).exists,false);
  });
  await t.test('creates both roles, preserves existing sign-in and grants no app access',async()=>{
    await run(csv,true);
    const student = await auth.getUserByEmail('new@example.org');
    assert.equal(student.emailVerified,false);
    for (const [account,role,name] of [[student,'student','Student Name'],[existing,'supervisor','Staff Name']]) {
      assert.deepEqual((await registry(account.email).get()).data(),{id:account.uid,normalizedEmail:account.email,
        displayName:name,permittedRole:role,isEnabled:true});
      assert.equal((await db.doc('users/'+account.uid).get()).exists,false);
    }
    assert.equal((await auth.getUser(existing.uid)).displayName,'Original');
    const response = await fetch('http://'+process.env.FIREBASE_AUTH_EMULATOR_HOST+
      '/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo',{method:'POST',
      headers:{'Content-Type':'application/json'},body:JSON.stringify({email:existing.email,password:'Emulator-only-123!'})});
    assert.equal((await response.json()).localId,existing.uid);
    assert.equal((await run(csv,true)).unchanged,2);
    assert.doesNotMatch(logs.join(' '),/@|Staff Name|Student Name/);
  });
  await t.test('unverified identity requires a matching UID, and partner registrations are protected',async()=>{
    const user = await auth.createUser({email:'check@example.org'});
    const base = 'email,name,role,uid\ncheck@example.org,Staff,supervisor,';
    await assert.rejects(run(base,true),/conflicts/);
    await assert.rejects(run(base+'wrong',true),/conflicts/);
    const partner = db.doc('industryPartnerRegistrations/'+user.uid);
    await partner.create({status:'pending'});
    await assert.rejects(run(base+user.uid,true),/conflicts/);
    await partner.delete();
    assert.equal((await run(base+user.uid,true)).createRegistry,1);
  });
  await t.test('conflicts block the entire batch, including role changes and disabled records',async()=>{
    const base = 'email,name,role\nlater@example.org,Later,student\n';
    await assert.rejects(run(base+'existing@example.org,Staff Name,student',true),/conflicts/);
    await registry(existing.email).update({isEnabled:false});
    await assert.rejects(run(base+'existing@example.org,Staff Name,supervisor',true),/conflicts/);
    assert.equal((await registry(existing.email).get()).data().isEnabled,false);
    await assert.rejects(auth.getUserByEmail('later@example.org'),{code:'auth/user-not-found'});
  });
});
