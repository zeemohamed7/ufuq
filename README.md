# Ufuq

Bahrain Polytechnic opportunity and CLP app. This foundation includes a SwiftUI iOS app and a shared Swift models package.

## Run the app

1. Open `Ufuq.xcodeproj` in Xcode 26.6 or later.
2. Select the **Ufuq** scheme and an iOS 26+ simulator.
3. Run, then sign in with an active provisioned Firebase account, or choose Explore demo instead and select a demo role. No backend credentials are required for demo mode.

For a physical device, select your own development team in Signing & Capabilities and use a unique bundle identifier if required. No team or provisioning profile is committed.

Demo mode includes role-based tabs, a searchable opportunity list, opportunity details, and bookmarks shared across tabs. Bookmarks reset on role switch or relaunch. Remaining feature views are intentional placeholders. This is an app foundation based on the design document's palette, not a completed implementation of the Figma screens.

## Project structure

- `Ufuq/App`: app entry point, demo session and role-based tabs.
- `Ufuq/Shared`: adaptive theme, reusable cards, placeholder view and sample fixtures.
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

The Firebase SDKs, optional initialization and account service are prepared on the Firebase setup branch; see [Firebase setup](docs/FIREBASE_SETUP.md). The sign-in screen verifies the account and opens its assigned role’s navigation. Profile displays real account details and supports sign-out. Live feature repositories are still placeholders; sample content stays in demo mode. A Debug-only connection-check sheet remains available from the demo selector. Initial restrictive Firestore rules passed 10 local emulator tests; they have not been deployed by this repository. Cloudinary uploads are not connected yet. Demo role selection is not authentication or authorization. Before connecting live data, implement the permissions and state transitions described in the data contract. Cloudinary secrets belong on a trusted backend. Local Firebase configuration is ignored by Git.
