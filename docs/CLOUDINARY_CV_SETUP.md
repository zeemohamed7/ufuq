# Direct Cloudinary CV uploads

The app uploads PDFs directly to Cloudinary's REST API using an unsigned preset.
No Render service, Firebase Cloud Function, service-account key or Cloudinary API
secret is required. Firebase Authentication still identifies the signed-in student;
Firestore stores their profile and application metadata.

The agreed access model is link-accessible CVs. Anyone holding downloadURL can
retrieve the PDF outside Ufuq. Firestore rules protect the metadata record, not
access to the Cloudinary file. Do not describe these files as private.

## Cloudinary preset

In Cloudinary Console open Settings, Upload, Upload Presets, Add upload preset:

- Name: ufuq_cv_unsigned
- Signing mode: Unsigned
- Asset folder: ufuq-cvs
- Delivery type: Upload
- Allowed formats: pdf
- Maximum file size: 10485760 bytes (10 MiB)
- Overwrite: disabled (unsigned uploads cannot overwrite existing assets)
- Allow the app to specify public_id; no public-ID prefix or folder prefix
- Do not force the asset folder into the public ID

Asset folder organizes the media library; it does not need to match the public ID.
The app supplies a new public ID cvs/{uid}/{uuid}.pdf on each upload. It rejects
responses whose public ID or file size differs from the requested PDF.

If PDF download is blocked, check Cloudinary Settings, Security and allow PDF/ZIP
delivery. Confirm the preset/account accepts raw PDFs before using real CVs.

## App configuration

Copy Ufuq/CVServiceConfig.example.plist to Ufuq/CVServiceConfig.plist and set
CloudinaryCloudName and CloudinaryUploadPreset. The suggested cloud is hkzrvbvf.
The local configuration is ignored by Git and bundled by Xcode. These values are
not secrets; API secrets must never be placed in this file.

## Upload and save sequence

1. Files picker validates readable PDF bytes up to 10 MiB.
2. App sends multipart form data to the cloud's raw/upload endpoint, with file,
   upload_preset and a unique public_id. No Firebase token is sent to Cloudinary.
3. App awaits the response and verifies public_id, delivery type, resource type,
   byte count and the versioned HTTPS secure_url.
4. Returned DocumentReference preserves existing fields and adds optional
   downloadURL. storagePath remains cvs/{uid}/{uuid}; the raw Cloudinary public ID
   adds .pdf. Existing records without downloadURL still decode.
5. App awaits studentProfiles/{uid}.cv and updatedAt writes before changing the
   visible profile. Firestore failure retains pending metadata for a save-only retry.
6. Preview reads the saved link through an ephemeral URLSession and validates the
   PDF before PDFKit display. Legacy references use Firebase Storage when available.

Replacement uses a fresh ID and never deletes old CVs referenced by applications.
A failed upload never writes its generated path to Firestore. A failed metadata
save can leave an uploaded file; deletion/retention needs reference-aware cleanup.

## Rules and validation

The checked-in Firestore rules accept only versioned HTTPS raw PDF links for the
configured Cloudinary cloud, matching the metadata's owner and document ID.
The CV-link-only validation patch was deployed on 7 December 2026; other local rule changes remain undeployed. The
rules cannot verify Cloudinary ownership, actual file contents or preset settings.
The Cloudinary preset enforces provider-side format/size limits; the app also
validates PDFs locally. This is not malware scanning.

Run swift test, Tests/CVUploads/run.sh, the Firebase emulator tests and a simulator
build. Live verification must check the actual preset, PDF delivery, profile save,
replacement, preview and failed-write retry. Local tests alone do not prove those
external settings are configured.

References: https://cloudinary.com/documentation/client_side_uploading and
https://cloudinary.com/documentation/upload_presets
