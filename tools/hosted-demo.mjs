import {randomBytes} from 'node:crypto';
import {homedir} from 'node:os';
import {join} from 'node:path';
import {writeFile} from 'node:fs/promises';
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {buildDemo} from './demo-data.mjs';
import {demoFiles} from './demo-files.mjs';
import {inventory,publishFiles,replaceData,replaceFirestoreData,checkExistingDemoAccounts} from './demo-reset.mjs';
import {demoCredential,demoFirestore} from './demo-credential.mjs';
import {validateDemo} from './demo-validation.mjs';

const projectId = 'ufuq-afa76';
process.env.GOOGLE_CLOUD_QUOTA_PROJECT = projectId;
const rawArgs = process.argv.slice(2);
const useFirebaseCLI = rawArgs.includes('--firebase-cli');
const firestoreOnly = rawArgs.includes('--firestore-only');
const createMissing = rawArgs.includes('--create-missing-accounts');
if(createMissing && !firestoreOnly) throw Error('--create-missing-accounts requires --firestore-only');
const args = rawArgs.filter(arg => !['--firebase-cli','--firestore-only','--create-missing-accounts'].includes(arg));
const apply = args.length===2 && args[0]==='--replace' && args[1]==='--confirm='+projectId;
if (!apply && !(args.length===1 && args[0]==='--preview'))
  throw Error('Run npm run seed:preview first. Replacement requires --confirm='+projectId);
if (Object.keys(process.env).some(key=>key.endsWith('_EMULATOR_HOST')))
  throw Error('Run hosted commands outside the emulator session.');

const run = randomBytes(8).toString('hex');
const demo = buildDemo('-'+run);
const app = initializeApp({projectId,credential:demoCredential(useFirebaseCLI)});
const auth = getAuth(app);
const db = demoFirestore(app,useFirebaseCLI);
try {
  console.log(projectId,apply?'FULL REPLACEMENT':'READ-ONLY PREVIEW');
  console.log('New seed:',demo.users.length,'accounts,',demo.records.size,'documents,',[...demoFiles()].length,'Cloudinary files.');
  const old = await inventory(auth,db);
  console.log(firestoreOnly ? 'Replace ALL default Firestore collections including descendants; preserve Authentication:' :
    'Delete ALL '+old.uids.length+' Authentication users and ALL default Firestore collections including descendants:');
  console.log('Seed integrity:',validateDemo(demo.records));
  const missing = firestoreOnly ? await checkExistingDemoAccounts(auth,demo,{allowMissing:createMissing}) : [];
  if(missing.length) console.log('Missing synthetic accounts to create:',missing.map(user=>user.uid).join(', '));
  for (const root of old.roots) console.log(' ',root.id);
  if (apply && firestoreOnly) {
    console.log('Uploading and verifying synthetic files before Firestore deletion...');
    await publishFiles(demo.records);
    if(missing.length) {
      const passwords = new Map(missing.map(({uid})=>[uid,'Aa1!'+randomBytes(16).toString('hex')]));
      const file = join(homedir(),'ufuq-demo-new-accounts-'+run+'.tsv');
      await writeFile(file,missing.map(user=>user.email+'\t'+passwords.get(user.uid)+'\n').join(''),{flag:'wx',mode:0o600});
      console.log('Private login list for new accounts only:',file);
      for(const user of missing) await auth.createUser({...user,password:passwords.get(user.uid)});
    }
    console.log('Replacing Firestore only. Existing Authentication accounts and passwords remain unchanged.');
    const summary = await replaceFirestoreData(auth,db,old,demo);
    console.log('Verified hosted Firestore seed:',summary);
  } else if (apply) {
    const passwords = new Map(demo.users.map(({uid})=>[uid,'Aa1!'+randomBytes(16).toString('hex')]));
    const file = join(homedir(),'ufuq-demo-'+run+'.tsv');
    await writeFile(file,demo.users.map(u=>u.email+'\t'+passwords.get(u.uid)+'\n').join(''),{flag:'wx',mode:0o600});
    console.log('Private login list:',file);
    console.log('Uploading and verifying synthetic files before deletion...');
    await publishFiles(demo.records);
    console.log('Replacing Authentication and Firestore...');
    await replaceData(auth,db,old,demo,uid=>passwords.get(uid));
    console.log('Verified hosted accounts and all seeded document paths. Use the normal Xcode scheme.');
  }
} finally {
  await db.terminate();
  await deleteApp(app);
}
