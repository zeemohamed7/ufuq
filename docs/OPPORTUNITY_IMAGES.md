# Opportunity cover images on Spark

The existing optional `Opportunity.coverImage` field stores public Cloudinary metadata.
No new Firestore collection, Firebase Storage bucket or Cloud Function is used. No
API key/secret belongs in the app. Existing listings without images still work.

## One-time Cloudinary setup

In the existing Cloudinary product environment `hkzrvbvf`, create an upload preset
named `ufuq_opportunity_covers` under Settings → Upload → Upload presets:

- Signing mode: **Unsigned**. Delivery type: **upload**, public access.
- Allowed formats: **jpg** only. Do not reuse the private CV preset.
- Generate unique random public IDs: `use_filename: false`, `unique_filename: true`,
  `disallow_public_id: true`. Unsigned uploads cannot overwrite existing assets.
- Dynamic folder mode: use `asset_folder: opportunity-covers` and
  `public_id_prefix: opportunity-covers`. Disable any extra asset-folder-as-prefix
  option that would add the prefix twice.
- Legacy fixed folder mode: use `folder: opportunity-covers` instead.
- Incoming transformation: limit dimensions to 1600 × 1600 without upscaling
  (`c_limit,w_1600,h_1600`). Keep JPEG output; no extra URL transformations.

The resulting public ID must be `opportunity-covers/<random-id>` and delivery URL
`https://res.cloudinary.com/hkzrvbvf/image/upload/v<VERSION>/opportunity-covers/<random-id>.jpg`.
The app checks this response before attaching the image. If your cloud changes,
update OpportunityCoverPolicy and the corresponding Firestore rule together.

Unsigned preset names are public and upload requests are not authenticated by Firebase.
Firestore rules restrict which publisher can attach metadata to a draft, but cannot
prove who uploaded a Cloudinary asset or prevent someone using the public preset
outside the app. Use only public cover imagery, monitor Cloudinary usage, and disable
or rotate the preset if abused. Private/identity-sensitive uploads need a signed
backend instead. Presets do not provide a per-preset byte limit; the app caps source
photos at 20 MB, downsamples to 1600 px, strips original metadata by JPEG re-encoding,
and uploads at most 3 MB. These app limits do not constrain external upload clients.

## Activate Firestore access

From the repository root:

```sh
./Tests/FirebaseRules/node_modules/.bin/firebase deploy --project ufuq-afa76 --only firestore:rules
```

Only a draft's active owner can add/replace/remove cover metadata. Published and
closed images remain read-only. Rules constrain keys, URL host/path/version, JPEG
extension and dimensions. Replacing or removing a cover changes the Firestore
reference; it does **not** delete the public Cloudinary asset. Use Cloudinary's console
to clean up unreferenced uploads. No deletion credentials are embedded in the app.
Duplicate retains the cover reference to the same public image; no upload is repeated.

## Live check

Create an incomplete draft, choose a photo, wait for upload and Saved confirmation,
reopen it, replace/remove the photo, and check the list and preview. Confirm another
publisher cannot edit its image and published/closed metadata stays immutable. Check
an unsupported photo, offline upload, and a missing preset: retain the previous cover
and show an error, never report a failed upload as saved.

References: [Cloudinary upload presets](https://cloudinary.com/documentation/upload_presets),
[client-side uploading](https://cloudinary.com/documentation/client_side_uploading).

## Seeded opportunity photography

The synthetic catalogue uses seven original AI-generated editorial photographs, shared by relevant subject areas across all 25 postings. These illustrate the opportunity topics; they do not depict the named employers' actual premises. Final JPEGs and the built-in generator prompts are stored in [seed-assets/opportunity-covers](../seed-assets/opportunity-covers/). The rejected illustrated variants are not included.

`covers.json` contains verified public Cloudinary metadata. `tools/opportunity-covers.mjs` maps listing IDs to the photographs. Normal local and hosted seeding reuses these URLs and does not upload duplicate cover assets.

To review or intentionally replace hosted covers:

```sh
node tools/publish-opportunity-covers.mjs --firebase-cli
node tools/publish-opportunity-covers.mjs --apply --firebase-cli --confirm=ufuq-afa76
```

Omit `--firebase-cli` to use Application Default Credentials. The apply command checks every hosted listing against the synthetic catalogue, uploads and verifies all seven JPEGs, then changes only `coverImage` in one transaction. It stops if a listing changed during upload. It does not reset Firestore or edit applications, project status, approvals or Auth accounts.
