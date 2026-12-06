import {initializeApp, cert} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore, Timestamp} from 'firebase-admin/firestore';
import {getStorage} from 'firebase-admin/storage';
import {v2 as cloudinary} from 'cloudinary';
import {createCVHandler} from './cv-handler.js';
import {createApp} from './app.js';

// Fail at startup instead of accepting uploads with missing/incorrect credentials.
for (const name of ['FIREBASE_PROJECT_ID', 'FIREBASE_SERVICE_ACCOUNT_JSON',
  'CLOUDINARY_CLOUD_NAME', 'CLOUDINARY_API_KEY', 'CLOUDINARY_API_SECRET']) {
  if (!process.env[name]) throw new Error('Missing backend configuration: ' + name);
}
let serviceAccount;
try { serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON); }
catch { throw new Error('FIREBASE_SERVICE_ACCOUNT_JSON must be valid JSON.'); }
if (serviceAccount.project_id !== process.env.FIREBASE_PROJECT_ID) {
  throw new Error('Firebase service account and project ID do not match.');
}
initializeApp({credential: cert(serviceAccount), projectId: process.env.FIREBASE_PROJECT_ID,
  ...(process.env.FIREBASE_STORAGE_BUCKET ? {storageBucket: process.env.FIREBASE_STORAGE_BUCKET} : {})});
const app = createApp(createCVHandler({
  getAuth, getFirestore, getStorage, Timestamp, cloudinary,
  config: {cloudName: process.env.CLOUDINARY_CLOUD_NAME, apiKey: process.env.CLOUDINARY_API_KEY,
    apiSecret: process.env.CLOUDINARY_API_SECRET}
}));
const server = app.listen(Number(process.env.PORT || 10000), '0.0.0.0', () => {
  console.log('Private CV service ready');
});
server.requestTimeout = 120000;
process.on('SIGTERM', () => server.close());
