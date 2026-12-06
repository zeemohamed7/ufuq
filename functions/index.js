import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore, Timestamp} from 'firebase-admin/firestore';
import {getStorage} from 'firebase-admin/storage';
import {onRequest} from 'firebase-functions/v2/https';
import {defineSecret, defineString} from 'firebase-functions/params';
import {v2 as cloudinary} from 'cloudinary';
import {createCVHandler} from './cv-handler.js';

initializeApp();
const cloudName = defineString('CLOUDINARY_CLOUD_NAME');
const apiKey = defineSecret('CLOUDINARY_API_KEY');
const apiSecret = defineSecret('CLOUDINARY_API_SECRET');

// Optional future Firebase hosting adapter; Render uses server.js instead.
export const cvFiles = onRequest({
  region: 'us-central1', secrets: [apiKey, apiSecret],
  timeoutSeconds: 120, memory: '512MiB', maxInstances: 5
}, (req, res) => createCVHandler({
  getAuth, getFirestore, getStorage, Timestamp, cloudinary,
  config: {cloudName: cloudName.value(), apiKey: apiKey.value(), apiSecret: apiSecret.value()}
})(req, res));
