import {randomUUID} from 'node:crypto';
import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore, Timestamp} from 'firebase-admin/firestore';
import {getStorage} from 'firebase-admin/storage';
import {onRequest} from 'firebase-functions/v2/https';
import {defineSecret, defineString} from 'firebase-functions/params';
import {v2 as cloudinary} from 'cloudinary';
import {PDFDocument} from 'pdf-lib';
import {maxBytes, requireStudent, validateInput, ownedAsset} from './cv-policy.js';

initializeApp();
const cloudName = defineString('CLOUDINARY_CLOUD_NAME');
const apiKey = defineSecret('CLOUDINARY_API_KEY');
const apiSecret = defineSecret('CLOUDINARY_API_SECRET');
const fail = (status, message) => Object.assign(new Error(message), {status});

export const cvFiles = onRequest({
  region: 'us-central1', secrets: [apiKey, apiSecret],
  timeoutSeconds: 120, memory: '512MiB', maxInstances: 5
}, async (req, res) => {
  res.set('Cache-Control', 'no-store');
  try {
    if (!['POST', 'GET'].includes(req.method)) throw fail(405, 'Method not allowed.');
    const token = /^Bearer (.+)$/.exec(req.get('Authorization') || '')?.[1];
    if (!token) throw fail(401, 'Sign in to access your CV.');
    let uid;
    try { ({uid} = await getAuth().verifyIdToken(token, true)); }
    catch { throw fail(401, 'Sign in again to access your CV.'); }
    const db = getFirestore();
    requireStudent((await db.doc(`users/${uid}`).get()).data());
    cloudinary.config({cloud_name: cloudName.value(), api_key: apiKey.value(),
      api_secret: apiSecret.value(), secure: true});

    if (req.method === 'POST') {
      if (!(await db.doc(`studentProfiles/${uid}`).get()).exists) {
        throw fail(409, 'Complete your student profile before uploading a CV.');
      }
      let name;
      try { name = decodeURIComponent(req.get('X-CV-Filename') || ''); }
      catch { throw fail(400, 'Invalid filename.'); }
      validateInput(req.rawBody, name, req.get('Content-Type'));
      try {
        const pdf = await PDFDocument.load(req.rawBody);
        if (!pdf.getPageCount()) throw new Error();
      } catch { throw fail(400, 'Choose a readable, unencrypted PDF.'); }
      const id = randomUUID();
      const path = `cvs/${uid}/${id}`;
      // Use an immutable private raw asset: no public PDF or transformed previews.
      const asset = await new Promise((resolve, reject) => {
        cloudinary.uploader.upload_stream({
          resource_type: 'raw', type: 'private', public_id: path + '.pdf',
          overwrite: false, unique_filename: false
        }, (error, result) => error ? reject(error) : resolve(result)).end(req.rawBody);
      });
      if (asset.type !== 'private' || asset.resource_type !== 'raw' ||
          asset.bytes !== req.rawBody.length) throw fail(502, 'The private upload could not be verified.');
      const metadata = {id, storagePath: path, fileName: name,
        contentType: 'application/pdf', byteCount: asset.bytes,
        uploadedBy: uid, uploadedAt: Timestamp.fromDate(new Date(asset.created_at))};
      // Never return metadata until its protected provider mapping is durable.
      await db.doc(`cvAssets/${id}`).create({metadata, publicID: asset.public_id,
        assetID: asset.asset_id, version: asset.version, provider: 'cloudinary'});
      res.json({...metadata, uploadedAt: metadata.uploadedAt.toDate().toISOString()});
      return;
    }

    const id = req.query.id;
    if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(id)) throw fail(400, 'Invalid CV ID.');
    const record = await db.doc(`cvAssets/${id}`).get();
    let bytes;
    if (record.exists) {
      const asset = record.data();
      if (!ownedAsset(asset, uid, id)) throw fail(403, 'This CV does not belong to your account.');
      // Signed delivery URL stays on the server and expires after one minute.
      const url = cloudinary.utils.private_download_url(asset.publicID, '', {
        resource_type: 'raw', type: 'private', expires_at: Math.floor(Date.now()/1000) + 60
      });
      const upstream = await fetch(url, {signal: AbortSignal.timeout(30000)});
      if (!upstream.ok) throw fail(502, 'Unable to download the private CV.');
      const chunks = [];
      let size = 0;
      for await (const chunk of upstream.body) {
        size += chunk.length;
        if (size > maxBytes) throw fail(502, 'CV exceeds the download limit.');
        chunks.push(chunk);
      }
      bytes = Buffer.concat(chunks);
    } else {
      // Preserve existing immutable Firebase CV references during migration.
      const file = getStorage().bucket().file(`cvs/${uid}/${id}`);
      const [metadata] = await file.getMetadata();
      if (Number(metadata.size) > maxBytes || metadata.contentType !== 'application/pdf') {
        throw fail(400, 'Invalid CV file.');
      }
      [bytes] = await file.download();
    }
    res.type('application/pdf').send(bytes);
  } catch (error) {
    const status = error.status || 500;
    // Provider details stay in server logs; never log PDF bytes, tokens or signed URLs.
    if (status === 500) console.error('CV service failed', {code: error.code || 'provider-error'});
    res.status(status).json({error: status === 500 ? 'CV storage failed. Try again or contact the project owner.' : error.message});
  }
});

export {syncProjectStudentDisplay, syncStudentDisplayName} from './student-display-triggers.js';
