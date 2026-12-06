# Private CV storage with Cloudinary

The application PDF picker validates a PDF up to 10 MiB, then calls the Firebase
HTTP function cvFiles with a Firebase ID token. The function checks the active
student account, existing profile, PDF bytes and filename. It uploads an immutable
private raw PDF to Cloudinary and creates a server-only cvAssets record. Only then
does it return DocumentReference metadata. The app writes that metadata to
studentProfiles/{uid}.cv, awaiting Firestore acknowledgement before updating the
visible profile. A failed profile save retains pending metadata for retry without
another upload.

The shared CV schema is unchanged. storagePath is the logical identifier
cvs/{uid}/{id}, not a public URL. cvAssets/{id} resolves that identifier to the
Cloudinary asset ID, public ID and version. It is covered by Firestore's default
deny rule; clients cannot read or write this collection. Cloudinary stores the
original as raw/private with a generated immutable public ID ending in .pdf.
Replacements never overwrite existing CV versions.

Preview requests go through the same function, which checks ownership and fetches
the private asset with a one-minute signed URL kept on the server. PDF bytes are
returned with no-store caching. The app uses an ephemeral URLSession and PDFKit.
Existing Firebase Storage versions remain readable through the backend's legacy
fallback when their old bucket exists. Reviewer access is not implemented here;
it must verify access to a submitted application snapshot separately.

## Hosting

Use [temporary Render hosting](RENDER_CV_SETUP.md) while Firebase remains on Spark.
The Firebase Functions adapter below is retained for a later move.

## Configure and deploy on Firebase

These commands require Firebase project access. Deployment is a separate,
explicitly authorized step. Cloud Functions requires suitable billing; Cloudinary
account settings must permit private PDF delivery.

1. Install dependencies with npm ci --prefix functions.
2. Copy functions/.env.example to functions/.env.<your Firebase project ID>.
   The supplied cloud name is hkzrvbvf.
3. Sign in using the Firebase CLI and select the intended project.
4. Set secrets interactively, outside chat and Git:

       firebase functions:secrets:set CLOUDINARY_API_KEY --project <project-id>
       firebase functions:secrets:set CLOUDINARY_API_SECRET --project <project-id>

5. After reviewing and authorizing deployment:

       firebase deploy --only functions:cvFiles --project <project-id>

Set the deployed HTTPS endpoint in the ignored Ufuq/CVServiceConfig.plist.
No Cloudinary configuration or secret is needed in the iOS bundle.
The function uses its deployment service account to verify Firebase tokens and
access Firestore. Review its project IAM access during deployment.

Do not enable unsigned/public CV presets. Do not put the API secret in an Xcode
setting, plist, source file, screenshot or repository. Files under functions/.env.*
and local secret files must remain ignored.

## Verification

Run npm test --prefix functions, the existing PDF checks, Firebase rule tests and
the Ufuq simulator build. Then use a real active student account to verify:

- Upload creates a private raw Cloudinary PDF and a server-only cvAssets record.
- studentProfiles/{uid}.cv matches the returned shared metadata after acknowledgement.
- Replace creates a new ID and preserves the old immutable file.
- Preview works for the owner; a second student cannot access it.
- Anonymous/public Cloudinary delivery fails.
- Upload failure leaves profile CV unchanged.
- Profile-write failure exposes metadata-only retry.
- No private PDF, token, API secret or signed URL appears in logs.

The function parses PDFs but does not implement malware scanning. Private orphaned
uploads can remain after an interrupted request; future cleanup must check profile
and submitted-snapshot references before deleting any immutable version.

References: [Cloudinary private delivery](https://cloudinary.com/documentation/control_access_to_media) and [Firebase secret configuration](https://firebase.google.com/docs/functions/config-env).
