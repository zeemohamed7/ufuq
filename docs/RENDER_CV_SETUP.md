# Temporary CV backend on Render

The CV backend can run as a standard Node/Express web service, without deploying
Firebase Cloud Functions or enabling Firebase billing. Firebase Authentication,
Firestore and the shared DocumentReference schema stay in use. Cloudinary stores
the immutable private raw PDFs. Functions and Render use the same cv-handler.js;
index.js is the optional Firebase adapter and server.js starts the portable server.

## Render service

Use the repository's render.yaml Blueprint, or create a Node web service with:

- Root directory: functions
- Build command: npm ci
- Start command: npm start
- Instance plan: Free
- Health check: /health
- Automatic deployment: disabled
- Branch: the reviewed application feature branch

Free services sleep after inactivity and have usage limits. The first request may
be delayed by startup. See https://render.com/docs/free for current limits.
No local disk persistence is required.

Set these values in Render's Environment settings:

- FIREBASE_PROJECT_ID: the existing Firebase project's ID
- FIREBASE_SERVICE_ACCOUNT_JSON: a dedicated service account JSON credential
- CLOUDINARY_CLOUD_NAME: hkzrvbvf
- CLOUDINARY_API_KEY: the Cloudinary API key
- CLOUDINARY_API_SECRET: the Cloudinary API secret
- FIREBASE_STORAGE_BUCKET: optional, only for legacy Firebase Storage downloads

Keep the credential JSON and Cloudinary credentials out of Git, chat and the app.
Create a dedicated backend service account under the intended Google Cloud project.
Grant only the Firestore data access and Firebase Authentication read access needed
by this service (token revocation checking reads user accounts). Legacy Storage
downloads additionally require access to that bucket. Do not grant Owner/Editor
just to make this work. A project administrator may need to provision these grants.
The runtime validates that the credential's project ID matches FIREBASE_PROJECT_ID.

Upload requests verify the Firebase token and active student role, validate the
PDF, await the private Cloudinary upload, and create a server-only cvAssets record.
The app then saves the existing metadata to studentProfiles/{uid}.cv and updates
the visible profile only after acknowledgement. Firestore rules continue to apply
to the app's profile write. Render uses Admin SDK credentials, so the backend
independently checks ownership; Firestore rules do not protect Admin SDK writes.

## Point the app to the deployed host

1. Copy Ufuq/CVServiceConfig.example.plist to Ufuq/CVServiceConfig.plist.
2. Set CVServiceURL to the real HTTPS URL ending in /cvFiles.
3. Rebuild Ufuq. The local config is bundled automatically and ignored by Git.

Only the endpoint belongs in this plist. No API keys, service-account credentials
or Cloudinary secret belong in the app. Missing/invalid configuration fails before
the app sends a Firebase token. Changing hosts later only requires updating this
endpoint and rebuilding; the request and CV metadata contract remain unchanged.

## Validate before use

Run npm test --prefix functions, the PDF checks and the Ufuq simulator build.
After deployment check /health, then verify real student upload, replacement,
profile metadata save/retry and owner PDF preview. Check another student and an
unauthenticated request are denied. Confirm public Cloudinary access fails.
Backend unit/HTTP tests use injected dependencies and do not prove live credentials,
Cloudinary delivery settings, deployed Firestore rules or IAM permissions.

Signed download links stay on the server. Private bytes are not written to disk.
Reviewer access, malware scanning and reference-aware orphan cleanup remain
separate work. Existing immutable CV versions must not be deleted by replacement.
