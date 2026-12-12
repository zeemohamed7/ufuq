# Firebase setup

This branch uses FirebaseAuth, FirebaseFirestore and FirebaseFunctions, optional startup configuration and account/provisioning services. It does not yet add coordinator management screens or connect those screens to live data. Cloud project creation is a console setup step; no rules or Functions are deployed by the app or its builds.

## Create the shared development project

1. Open https://console.firebase.google.com/ and create a project for Ufuq. Analytics is optional and is not used by this app.
2. Register an Apple app with the exact bundle identifier `bh.edu.polytechnic.ufuq`.
3. Download `GoogleService-Info.plist` and place it at `Ufuq/GoogleService-Info.plist`. The synchronized Xcode app folder includes it as a resource. Keep the filename unchanged. It is ignored by Git; share it with teammates privately.
4. Enable Authentication → Email/Password.
5. Create the default Cloud Firestore database in production mode. Choose the region deliberately with the team before creating it.
6. Review `firestore.rules` and test with the Firebase emulator before deploying. The rules protect account roles and coordinator scope, allow only the documented owner/profile and partner-registration flows, and deny client writes to academic enrollment, participation and cohort records. These local rules are not deployed automatically.

The app remains in demo mode without the plist. A present configuration with a mismatched bundle identifier is rejected without initializing Firebase. This configuration check is local; it does not verify network connectivity.

## Provision a development account

For a coordinator, create a test email/password user in Firebase Authentication. Copy its UID. Through the trusted Firebase Console, create `users/{UID}` with:

| Field | Firestore type | Value |
| --- | --- | --- |
| id | string | Same Auth UID and document ID |
| displayName | string | Test person's name |
| email | string | Test account email |
| roles | array of strings | One or more of student, supervisor, industryPartner, coordinator |
| status | string | active |
| createdAt | timestamp | Creation date |
| updatedAt | timestamp | Last update date |

The optional avatar field may be omitted. Do not store passwords in Firestore. Clients cannot provision or change their own roles. A missing, inactive or malformed account must not enter the live workspace.

Student and academic supervisor accounts are provisioned only through the trusted callable. New emulator accounts receive the documented development password; new accounts in deployed environments receive a unique random password that is never returned or logged, and users set their password through the existing Forgot Password flow. Their email is marked verified under the academic institution's ownership assumption. Existing passwords and verification states are not changed. The callable does not send verification or invitation emails and does not change the coordinator's signed-in session.

Student numbers are optional during initial provisioning. Names are not inferred from email; the account model uses email as the temporary display fallback until the user sets a display name. Demo programme catalogue records and a coordinator with access to both programmes are seeded only in the non-live `demo-ufuq` emulator project. Sign in to the seeded coordinator as `coordinator@ufuq.test` with password `123456`. Newly provisioned student and supervisor accounts use that same development-only password in this emulator. The seeder creates the coordinator if absent and does not reset an existing Auth password. The default is used only when the Functions, Auth and Firestore emulators are all configured for `demo-ufuq`; deployed Functions continue using random initial passwords. Existing Auth credentials are never changed. Coordinators can create cohorts only for explicitly granted programmes or programmes represented by their existing authorized cohorts; cohort creation updates `coordinatorAccess.cohortIDs` atomically. The coordinator catalogue service reads programmes and cohorts dynamically from Firestore within that scope.

## App-side integration

`FirebaseBootstrap.configure()` runs at app initialization. `FirebaseAccountService` provides signIn, restoreAccount and signOut. It reads account records from the server and decodes the existing `UserAccount` model. Failed account authorization signs the Firebase user out. The service is separate from DemoSession and is not yet invoked by the demo selector.

Next implementation slice: create the real sign-in form and a separate authenticated session, handle loading/error states and trusted role selection, then inject live repositories into screens. Do not use arbitrary DemoSession role selection for live access or present sample records as backend results. Permissions must still be enforced by Firestore rules on every operation, even after the app has loaded a role.

Pictures will use Cloudinary through a separate upload service. No Cloudinary secrets belong in the app. Private CV/evidence storage remains a separate decision.

## Verification before live use

- Build once without the plist and confirm demo launch.
- Build with the real plist and verify sign-in for an active provisioned test account.
- Verify wrong password, absent account record, suspended account and offline failures.
- Test rules in the emulator: unauthenticated reads denied; own get allowed; other-user get denied; collection listing denied; all user writes denied; other collections denied.
- Deploy only after those checks, using an explicit project ID. No deployment is performed by builds or by this repository.

Reference: https://firebase.google.com/docs/ios/setup and https://firebase.google.com/docs/firestore/security/rules-conditions

## Interactive connection check

In a Debug build, the temporary role selector includes **Test Firebase connection**. Enter a development account directly in this sheet. The check signs in, reads the matching `users/{UID}` document from the server, validates its ID/status/roles, and signs out. It clears the entered password after the attempt. It does not write database records or open live feature screens. Configuration loaded is not itself proof of backend access.

If Authentication succeeds but Firestore reports permission denied, production-mode rules may still be denying the read. The local rules file is not automatically deployed. Do not enable broad test-mode access to work around that error; deploy the reviewed, tested policy explicitly when authorized.

## Run the local rules tests

The test harness uses the official Auth, Firestore, Functions and Storage emulators under the non-live `demo-ufuq` project and requires Node 22, matching the Functions runtime. It seeds clearly identified demo programmes and a scoped test coordinator in the emulator and never points at the configured cloud project. Firebase CLI 14.27 is pinned here for the installed Java 17; the app's Apple SDK version is independent.

```sh
cd Tests/FirebaseRules
npm ci
npm test
```

Tests cover own-account reads, coordinator cohort scope, denied client writes, callable authorization, cohort creation, student/supervisor provisioning, sign-in with the emulator password, existing-password preservation and idempotent retries. Keep the dependency lockfile committed. No cloud credentials or login are needed.

To run the iOS app against the local emulators, keep the Firebase plist needed for app configuration and add `--use-firebase-emulators` to the Debug scheme's launch arguments. The Debug app then connects Auth, Firestore, Functions and Storage to localhost. `UFUQ_FIREBASE_EMULATOR_HOST` may override the host for a device on the same development network. Without that explicit launch argument, app connections are unchanged.

Validation on 17 November 2026: simulator Debug build passed with local configuration bundled; app launched; all 10 local Firestore rules tests passed. A live successful sign-in/account read still requires a provisioned test account and appropriate deployed rules.

## Sign-in flow

The launch screen now opens Sign in. An active, provisioned account opens the four tabs for its first assigned role. Profile shows the verified name/email, permits switching only among assigned roles, and signs out. This iteration deliberately asks for sign-in on each fresh app launch; automatic restoration is not enabled yet.

Explore demo instead clears any persisted Firebase authentication session before offering demo roles. Demo data and bookmarks remain local. Live feature tabs currently show explicit placeholders; their repositories will be connected in later features. A Firebase account is not shown sample opportunity records as though they were live data.


## Live student applications

Signed-in students now use Firestore opportunities and applications from Home and Explore.
Provision complete records matching `Opportunity` and `StudentProfile` in
`Sources/UfuqModels`. IDs must match their document IDs. A student profile lives at
`studentProfiles/{AuthUID}`. The account must be active and have the student role.
A profile CV is a private `DocumentReference`, with an immutable storage object/version.
The review screen shows that metadata; the trusted submission action will capture the submitted snapshot. CV upload and download
remain the Profile/storage integration's responsibility.

After running the emulator tests, deploy the reviewed rules explicitly to the intended
project with separate authorization. The app reports permission errors until the project
permits the new reads and writes. The local rules permit students to initialize and edit their own profiles under the shared contract. Application submission, publisher decisions and post-submission student edits remain protected backend operations.

New applications use `{studentUID}_{opportunityID}` document IDs. Before deploying
against existing application data, reconcile duplicates and migrate older auto-ID
applications and their dependent references with a trusted migration. Test sign-in with
two provisioned student accounts, save/relaunch/resume, required-CV submission, offline
errors and denied cross-account access. Local emulator tests use synthetic accounts.


### CV Storage setup

CVs now upload directly to Cloudinary REST with an unsigned PDF preset. Follow
[Cloudinary CV setup](CLOUDINARY_CV_SETUP.md). No hosted backend or Firebase billing
upgrade is required for this flow. Review and deploy the profile rules that allow
downloadURL before live metadata saves. CV files are link-accessible; metadata
records retain owner-only Firestore access.
