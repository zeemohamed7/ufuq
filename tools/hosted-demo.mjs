import {randomBytes} from 'node:crypto';
import {homedir} from 'node:os';
import {join} from 'node:path';
import {writeFile} from 'node:fs/promises';
import {applicationDefault,initializeApp,deleteApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {buildDemo} from './demo-data.mjs';
import {demoFiles} from './demo-files.mjs';
import {inventory,publishFiles,replaceData} from './demo-reset.mjs';

const projectId = 'ufuq-afa76';
process.env.GOOGLE_CLOUD_QUOTA_PROJECT = projectId;
const args = process.argv.slice(2);
const apply = args.length===2 && args[0]==='--replace' && args[1]==='--confirm='+projectId;
if (!apply && !(args.length===1 && args[0]==='--preview'))
  throw Error('Run npm run seed:preview first. Replacement requires --confirm='+projectId);
if (Object.keys(process.env).some(key=>key.endsWith('_EMULATOR_HOST')))
  throw Error('Run hosted commands outside the emulator session.');

const run = randomBytes(8).toString('hex');
const demo = buildDemo('-'+run);
const app = initializeApp({projectId,credential:applicationDefault()});
const auth = getAuth(app);
const db = getFirestore(app);
try {
  console.log(projectId,apply?'FULL REPLACEMENT':'READ-ONLY PREVIEW');
  console.log('New seed:',demo.users.length,'accounts,',demo.records.size,'documents,',[...demoFiles()].length,'Cloudinary files.');
  const old = await inventory(auth,db);
  console.log('Delete ALL',old.uids.length,'Authentication users and ALL default Firestore collections including descendants:');
  for (const root of old.roots) console.log(' ',root.id);
  if (apply) {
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
  await deleteApp(app);
}
