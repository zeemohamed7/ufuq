# Ufuq

Bahrain Polytechnic opportunity and CLP app. This foundation includes a SwiftUI iOS app and a shared Swift models package.

## Run the app

1. Open `Ufuq.xcodeproj` in Xcode 26.6 or later.
2. Select the **Ufuq** scheme and an iOS 26+ simulator.
3. Run, then sign in with an active provisioned Firebase account.

For a physical device, select your own development team in Signing & Capabilities and use a unique bundle identifier if required. No team or provisioning profile is committed.

Signed-in students can browse published placements, save and resume application drafts, and review their profile/CV selection. My applications groups records into Active, Drafts and History with dates, status details and owner withdrawal before acceptance. Industry partners can filter received applications, inspect the submitted CV, mark applications under review and offer or reject applicants. Students receive in-app notifications with application-status links. Publisher decisions require deployment of the matching Firestore rules. Other unfinished features show explicit placeholders. Demo entry and sample records have been removed.

Industry partner signup and coordinator review are implemented on `feature/ip-onboarding`; onboarding rules were deployed on 12 December 2026. See [Partner onboarding](docs/IP_ONBOARDING.md).

## Project structure

- `Ufuq/App`: app entry point, authenticated session and role-based tabs.
- `Ufuq/Shared`: adaptive theme, reusable components and placeholder view.
- `Ufuq/Features`: independently editable feature folders.
- `Sources/UfuqModels`: shared Codable records, enums and progress calculation.
- `Tests/UfuqModelsTests`: shared-model tests.
- `docs/DATA_MODEL.md`: collection names, relationships, lifecycle and access requirements.
- `docs/CONTRIBUTING.md`: feature ownership and Git workflow.

The Xcode app references the local UfuqModels package; do not copy its files into the app target. Xcode automatically includes files added under `Ufuq`, avoiding project-file edits for each new screen. The app targets iOS 26. The standalone models package supports iOS 17+ and macOS 14+ for portability and host-side tests.

## Checks

From this folder:

```sh
swift test
xcodebuild -project Ufuq.xcodeproj -scheme Ufuq -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/ufuq-derived CODE_SIGNING_ALLOWED=NO build
```

## Backend status

The Firebase SDKs, optional initialization and account service are prepared on the Firebase setup branch; see [Firebase setup](docs/FIREBASE_SETUP.md). The sign-in screen verifies the account and opens its assigned role’s navigation. Profile displays real account details and supports sign-out. Signed-in students can browse published Firestore opportunities from Explore and save, resume and review real application drafts from Home. Their provisioned student profile supplies the shared profile fields and optional CV metadata. Incomplete drafts can be saved before completing the profile and CV. Final submission uses a transaction validated by Firestore rules, with a frozen profile/CV snapshot and an atomic event. Deploy the reviewed submission rules before live use; see [Application submissions](docs/APPLICATION_SUBMISSIONS.md). Project journeys use the shared Firebase project service. Other unfinished feature screens remain placeholders. The checked-in Firestore rules now include active-student opportunity/profile reads and private application drafts. These updated rules must be tested and explicitly deployed to the intended Firebase project before live use. Direct Cloudinary CV uploads use an unsigned PDF preset; configure it and deploy the reviewed profile rules before live use. Before connecting live data, implement the permissions and state transitions described in the data contract. Cloudinary secrets belong on a trusted backend. Local Firebase configuration is ignored by Git.

Direct Cloudinary CV upload setup: [Cloudinary CV setup](docs/CLOUDINARY_CV_SETUP.md). This integration requires a configured unsigned PDF preset and reviewed Firestore rules.
