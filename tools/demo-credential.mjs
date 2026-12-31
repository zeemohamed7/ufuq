import {applicationDefault} from 'firebase-admin/app';
import {Firestore, getFirestore} from 'firebase-admin/firestore';
import {createRequire} from 'node:module';

// Explicit opt-in for maintainers already signed into the locally installed Firebase CLI.
// Never print, save or put access/refresh tokens in command arguments.
export function demoCredential(useFirebaseCLI = false) {
  if (!useFirebaseCLI) return applicationDefault();
  const require = createRequire(import.meta.url);
  const auth = require('../Tests/FirebaseRules/node_modules/firebase-tools/lib/auth.js');
  const account = auth.getGlobalDefaultAccount();
  if (!account?.tokens?.refresh_token) throw Error('Sign into Firebase CLI first, or use Application Default Credentials.');
  return {async getAccessToken() {
    const token = await auth.getAccessToken(account.tokens.refresh_token, [
      'https://www.googleapis.com/auth/cloud-platform',
      'https://www.googleapis.com/auth/firebase'
    ]);
    return {access_token:token.access_token, expires_in:Math.max(1,Math.floor((token.expires_at-Date.now())/1000))};
  }};
}

export function demoFirestore(app, useFirebaseCLI = false) {
  if (!useFirebaseCLI) return getFirestore(app);
  const require = createRequire(import.meta.url);
  const auth = require('../Tests/FirebaseRules/node_modules/firebase-tools/lib/auth.js');
  const api = require('../Tests/FirebaseRules/node_modules/firebase-tools/lib/api.js');
  const account = auth.getGlobalDefaultAccount();
  if (!account?.tokens?.refresh_token) throw Error('Firebase CLI login is unavailable.');
  const {GoogleAuth,UserRefreshClient} = require('google-auth-library');
  const authClient = new UserRefreshClient({clientId:api.clientId(),clientSecret:api.clientSecret(),
    refreshToken:account.tokens.refresh_token});
  return new Firestore({projectId:app.options.projectId,auth:new GoogleAuth({authClient})});
}
