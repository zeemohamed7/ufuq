// Local trusted operator tool. Never import this from the Functions entry point.
import { randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';
import { pathToFileURL } from 'node:url';
import { parse } from 'csv-parse/sync';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

class ImportError extends Error {}
function requireValid(ok, reason) {
  if (!ok) throw new ImportError(reason);
}

const normalize = value => typeof value === 'string' ? value.trim().toLowerCase() : '';
const validUID = uid => uid && uid.length <= 128 && !/[\/\x00-\x1f]/.test(uid) &&
  !['.', '..'].includes(uid) && !/^__.*__$/.test(uid);

export function readRoster(text) {
  let records;
  try {
    records = parse(text, {bom: true, trim: true, skip_empty_lines: true});
  } catch {
    throw new ImportError('Invalid CSV quoting or inconsistent column count.');
  }
  const header = records.shift()?.map(normalize);
  const columns = ['email', 'name', 'role', 'uid'];
  requireValid(header && [3, 4].includes(header.length) && header.every((key, i) => key === columns[i]),
    'Expected email,name,role and optional uid column.');
  requireValid(records.length, 'The roster is empty.');
  const emails = new Set();
  return records.map(([address, name, role, uid = ''], index) => {
    const row = index + 2;
    const email = normalize(address);
    name = name.trim();
    role = normalize(role);
    uid = uid.trim();
    requireValid(email.length <= 254 && /^[a-z0-9_+.%'-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(email) &&
      !email.includes('..') && !email.startsWith('.') && !email.includes('.@') &&
      !/(?:@|\.)-|-(?:\.|$)/.test(email), 'Row ' + row + ': invalid email.');
    requireValid(name && name.length <= 120 && !/[\x00-\x1f@]/.test(name), 'Row ' + row + ': invalid name.');
    requireValid(['student', 'supervisor'].includes(role), 'Row ' + row + ': invalid role.');
    requireValid(!uid || validUID(uid), 'Row ' + row + ': invalid UID.');
    requireValid(!emails.has(email), 'Row ' + row + ': duplicate email.');
    emails.add(email);
    return {row, email, name, role, uid};
  });
}

export function validateTarget(project, env = process.env) {
  requireValid(/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project ?? ''), 'Provide --project PROJECT_ID.');
  const auth = env.FIREBASE_AUTH_EMULATOR_HOST;
  const firestore = env.FIRESTORE_EMULATOR_HOST;
  const local = host => /^(localhost|127\.0\.0\.1):\d+$/.test(host ?? '');
  if (auth || firestore || project.startsWith('demo-')) {
    requireValid(local(auth) && local(firestore) && project.startsWith('demo-'),
      'Use both local Auth and Firestore emulators with a demo- project, or neither for hosted imports.');
    return 'emulator';
  }
  return 'hosted';
}

async function lookup(auth, email) {
  try { return await auth.getUserByEmail(email); }
  catch (error) {
    if (error.code === 'auth/user-not-found') return null;
    throw error;
  }
}

// Re-read all Firestore guards within the write transaction. Never replace existing data.
async function inspect(db, row, identity, tx) {
  const {email, role, name, uid} = row;
  const registry = db.collection('universityAccounts');
  const ref = registry.doc(email);
  const read = target => tx ? tx.get(target) : target.get();
  const existing = (await read(ref)).data();
  if (!identity) {
    requireValid(!uid && !existing, 'Expected Auth account missing. Check the UID and registry.');
    return 'createAuthAndRegistry';
  }
  const id = identity.uid;
  requireValid(validUID(id) && (!uid || uid === id) && normalize(identity.email) === email,
    'Auth identity mismatch.');
  requireValid(!identity.disabled, 'Auth account disabled.');
  const desired = {id, normalizedEmail: email, displayName: name, permittedRole: role, isEnabled: true};
  if (existing) {
    requireValid(Object.entries(desired).every(([k,v]) => existing[k] === v),
      'Registry conflict or disabled entry. Review the UID, role, name and enabled flag.');
  }
  const aliases = await read(registry.where('id', '==', id).limit(2));
  requireValid(aliases.docs.every(doc => doc.id === email), 'UID registered under a different address.');
  const user = (await read(db.collection('users').doc(id))).data();
  if (user) {
    requireValid(user.id === id && normalize(user.email) === email && user.status === 'active' &&
      Array.isArray(user.roles) && user.roles.includes(role), 'Conflicting Ufuq account, role or status.');
  }
  const legacy = (await read(db.collection('academicAccountRegistry').doc(id))).data();
  if (legacy && !existing) {
    requireValid(legacy.id === id && normalize(legacy.normalizedEmail ?? legacy.email) === email &&
      legacy.isEnabled === true && legacy.permittedRole === role, 'Legacy registry conflict.');
  }
  if (existing) return 'unchanged';
  requireValid(!(await read(db.collection('industryPartnerRegistrations').doc(id))).exists,
    'Existing partner registration needs review.');
  requireValid(identity.emailVerified || uid || user || legacy,
    'Unverified Auth identity. Confirm ownership and supply the known Auth UID in the uid column.');
  if (tx) tx.create(ref, desired);
  return 'createRegistry';
}

function safeReason(error) {
  if (error instanceof ImportError) return error.message;
  const code = String(error.code ?? '');
  return 'Firebase or file operation failed' + (/^[a-z0-9_/-]{1,50}$/i.test(code) ? ' (' + code + ')' : '') +
    '. Check credentials, project, permissions and file path.';
}

export async function importRoster({auth, db, rows, apply = false, log = console.log}) {
  const plan = [];
  let conflicts = 0;
  for (const row of rows) {
    try {
      const identity = await lookup(auth, row.email);
      const action = await inspect(db, row, identity);
      plan.push({row, action, id: identity?.uid});
      log('Row ' + row.row + ' · ' + row.role + ' · ' + action);
    } catch (error) {
      if (!(error instanceof ImportError)) throw error;
      log('Row ' + row.row + ' · ' + error.message);
      conflicts++;
    }
  }
  const counts = {createAuthAndRegistry: 0, createRegistry: 0, unchanged: 0, conflicts};
  for (const item of plan) counts[item.action]++;
  log('Plan ' + JSON.stringify(counts));
  requireValid(!conflicts, 'Resolve conflicts and retry. No writes made.');
  if (!apply) return counts;

  let written = 0;
  for (const {row, action, id} of plan) {
    if (action === 'unchanged') continue;
    try {
      let identity = await lookup(auth, row.email);
      requireValid(identity?.uid === id, 'Auth changed since preview. Retry.');
      if (!identity) {
        requireValid(!(await db.collection('universityAccounts').doc(row.email).get()).exists,
          'Registry changed since preview. Retry.');
        identity = await auth.createUser({email: row.email, displayName: row.name,
          password: randomBytes(32).toString('base64url') + 'aA1!', emailVerified: false});
      }
      const result = await db.runTransaction(tx => inspect(db, {...row, uid: identity.uid}, identity, tx));
      if (result === 'createRegistry') written++;
    } catch (error) {
      throw new ImportError('Stopped at row ' + row.row + ' after ' + written + ' registry writes. ' +
        safeReason(error) + ' Check for a newly created Auth account before retrying.');
    }
  }
  log('Registry records created: ' + written);
  return counts;
}

async function main() {
  let args;
  try {
    args = parseArgs({options: {project: {type:'string'}, csv: {type:'string'}, apply: {type:'boolean'}}}).values;
  } catch { throw new ImportError('Usage: --project PROJECT_ID --csv PATH [--apply]'); }
  const target = validateTarget(args.project);
  requireValid(args.csv, 'Provide --csv PATH.');
  const rows = readRoster(await readFile(args.csv, 'utf8'));
  console.log(args.project, target, args.apply ? 'APPLY' : 'DRY RUN');
  const app = initializeApp({projectId: args.project});
  try {
    await importRoster({auth: getAuth(app), db: getFirestore(app), rows, apply: args.apply});
  } finally { await deleteApp(app); }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { console.error(safeReason(error)); process.exitCode = 1; });
}
