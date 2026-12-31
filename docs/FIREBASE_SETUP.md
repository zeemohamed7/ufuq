# Firebase setup

The iOS app uses Firebase Authentication, Cloud Firestore and Firebase Storage (only as a compatibility path for older private CV files). Current CV, profile-photo, opportunity-cover and encrypted project-PDF media flows use Cloudinary. Live updates use Cloud Firestore snapshot listeners; Firebase Realtime Database and Firebase Analytics are not integrated. Academic onboarding and cohort management use rules-validated Firestore transactions and do not depend on Cloud Functions. No rules, indexes or Functions are deployed by the app or its builds.

## Create the shared development project

1. Open https://console.firebase.google.com/ and create a project for Ufuq. Analytics is optional and is not used by this app.
2. Register an Apple app with the exact bundle identifier `bh.edu.polytechnic.ufuq`.
3. Download `GoogleService-Info.plist` and place it at `Ufuq/GoogleService-Info.plist`. The synchronized Xcode app folder includes it as a resource. Keep the filename unchanged. It is ignored by Git; share it with teammates privately.
4. Enable Authentication → Email/Password.
5. Create the default Cloud Firestore database in production mode. Choose the region deliberately with the team before creating it.
6. Review `firestore.rules` and test with the Firebase emulator before deploying. Coordinators can perform only direct email lookups in the protected university registry; rules validate academic onboarding, cohort and supervisor-assignment transactions, and protect account roles, coordinator scope and partner registration. These local rules are not deployed automatically.

Without the plist, Firebase is not configured and authenticated features cannot run; the app does not enter an in-app demo-role mode. A plist with a mismatched bundle identifier is rejected. Local emulator use also requires the plist so Firebase can initialize. This configuration check is local and does not verify network connectivity.

## Choose hosted Firebase or local emulators

| Target | App configuration |
| --- | --- |
| Hosted project | Use a matching `GoogleService-Info.plist` and disable `--use-firebase-emulators` in the Debug scheme's Run arguments. The signed-in account, current Firestore rules and required indexes must exist in that hosted project. |
| Local simulator demo | Start the seeded local services using [Seeding and test accounts](SEEDING.md). Enable `--use-firebase-emulators` in the Debug Run arguments. The app connects Auth on port 9099, Firestore on 8080 and Storage on 9199 at `127.0.0.1`. |
| Physical device | Hosted Firebase uses the same plist with the emulator argument disabled. For local emulators, set the app's `UFUQ_FIREBASE_EMULATOR_HOST` environment variable to the Mac's reachable LAN address and ensure the emulator processes accept LAN connections. The checked-in `firebase.json` binds them to `127.0.0.1`, so changing the app variable alone is not sufficient for a physical device. |

`--use-firebase-emulators` is honored by Debug builds only. Check the actual Run arguments before testing; the scheme name alone does not select the backend. `FirebaseBootstrap` records which backend was last used and signs out an existing Firebase session when switching between hosted and emulator endpoints, so sign in again after switching. The emulator does not replace Cloudinary: existing synthetic demo assets are served locally by the demo setup, while new media uploads can still reach Cloudinary. Use synthetic files and photos.

## Prepare coordinator and academic demo accounts

For a coordinator, create a test email/password user in Firebase Authentication. Copy its UID. Through trusted developer administration, create `users/{UID}` with:

| Field | Firestore type | Value |
| --- | --- | --- |
| id | string | Same Auth UID and document ID |
| displayName | string | Test person's name |
| email | string | Test account email |
| roles | array of strings | One or more of student, supervisor, industryPartner, coordinator |
| status | string | active |
| createdAt | timestamp | Creation date |
| updatedAt | timestamp | Last update date |

The optional avatar field may be omitted. Do not store passwords in Firestore. Clients cannot assign roles except through the narrowly scoped, registry-validated academic access transaction. A missing, inactive or malformed account must not enter the live workspace.

For students and academic supervisors, use the [CSV importer](../README.md#import-university-accounts) to prepare Firebase Authentication and the registry together. The following manual equivalent explains the records the app expects:

1. Ensure the synthetic account already exists in Firebase Authentication. Copy the Auth UID. Do not use real student data.
2. Through trusted developer administration, add `universityAccounts/{normalizedEmail}` with `id` equal to the Auth UID, `normalizedEmail` in lowercase/trimmed form, `permittedRole` set to exactly `student` or `supervisor`, `isEnabled` set to `true`, and a trusted `displayName`. This is the simulated university registry; it is not editable or listable by clients. There is no `eligibleCohortIDs` field.
3. Do not create a Firestore `users/{UID}`, `academicAccountManagement`, directory, enrollment or participation record for a new academic account. The coordinator's confirmed Firestore transaction creates those Ufuq records atomically. Firebase Authentication users and passwords are never created or changed by that transaction.

For an existing student whose profile names a different cohort, use **Bulk Student Onboarding** and confirm the intended programme and cohort. The first grant can correct the profile cohort only when both cohorts are in the coordinator's scope and share the programme, the previous cohort has no enrolment record, and the student has no academic directory sync record. The selected cohort must be active. The correction updates only `cohortID` and `updatedAt`. It cannot transfer an enrolled student or override a revocation.

For an active legacy membership with a directory sync entry but no grant operation, submit the address through normal onboarding. The transaction retains the membership and existing cohort list, links the grant and refreshes the directory. A synchronized user display name may differ from the registry name. Identity and role still come from the registry.

For revoked access, open the student or supervisor in the directory and confirm **Restore cohort access**. This reactivates the existing membership, including access to any projects still assigned. The coordinator must manage the cohort, the cohort and programme must be active, and the account and enabled university record must still match. A student's existing profile must belong to that cohort. Bulk onboarding cannot reactivate revoked access.

Before deploying the revised rules to a project with existing academic data, migrate the old UID-keyed academic registry and projections:

- First inspect a dry run: `node functions/migrate-academic-university-registry.js --project PROJECT_ID`.
- After reviewing the inventory and confirming the Auth UID/email mappings, apply it with `node functions/migrate-academic-university-registry.js --project PROJECT_ID --apply`. The one-time Admin SDK script migrates `academicAccountRegistry/{UID}` to the email-keyed registry and updates existing management projections; it does not create Auth accounts or delete the legacy documents.
- Backfill cohort name reservations as described below before enabling cohort creation or editing.
- Do not rewrite existing student profiles or CV metadata. An active coordinator can read a single student profile when the student account and enrolment are active and the profile cohort is within scope. This includes all stored fields and CV metadata. Legacy private storage files retain owner-only access.

These are hosted data migrations for an authorized operator to perform; the app, tests and build do not change hosted records or deploy rules. Do not deploy the revised rules until the migration and cohort reservations are reviewed.

### Backfill cohort name reservations

The create and edit transactions depend on a reservation for **every** existing cohort, including those outside the current coordinator's scope. Without this backfill, a new duplicate can be created and edits to legacy cohorts can fail. The Admin SDK script uses `programmeID|trimmed academicYear|lowercased trimmed cohortName`, inventories all cohorts and reservations, and stops on duplicate keys, conflicting reservations or unsupported metadata. It does not change cohort records or delete reservations.

Use authorized Application Default Credentials as described in the [import instructions](../README.md#import-university-accounts). Confirm the project and emulator environment before running. Schedule a maintenance window: stop **all** cohort creation and editing, including trusted administrative writes, from before the first preview until the final verification. Per-record transactions recheck records but cannot protect the global inventory from concurrent writes.

```sh
node functions/backfill-cohort-name-reservations.js --project PROJECT_ID
node functions/backfill-cohort-name-reservations.js --project PROJECT_ID --apply
node functions/backfill-cohort-name-reservations.js --project PROJECT_ID
```

The first and last commands are read-only; apply only after reviewing the preview. The final preview must report zero missing reservations. If duplicates, conflicts, unsupported IDs, names, or whitespace in academic years are reported, stop and have an authorized administrator review and resolve the underlying data before retrying. Do not silently rename cohorts. A failed apply can leave earlier reservations in place; repeat the preview and apply after resolving the error. No Cloud Functions deployment is required.

The app does not create Auth identities, reset passwords, change email verification, send invitations, sign students in, or interrupt the coordinator's authenticated session. It associates only the UID in a matching enabled registry record with its permitted Ufuq role and selected cohort through an atomic transaction. Missing registry entries, disabled accounts, duplicate emails and role mismatches are reported as failed results; they are not reported as successfully onboarded. Firestore rules cannot confirm that an Auth UID still exists after the migration, so trusted operators must keep registry records synchronized with the university source. Student numbers remain optional; names are not inferred from email.

The `demo-ufuq` setup below describes the rules-test emulator seeder: it creates `coordinator@ufuq.test`, `student.alpha@ufuq.test` and `supervisor.alpha@ufuq.test` with password `123456` only when each Auth account is absent, and never resets an existing password. It seeds email-keyed synthetic university records, two demo programmes, a demo cohort and the coordinator's programme/cohort permissions. The Auth and Firestore emulators are required for seeding; the academic transaction and rules tests do not require the Functions emulator. The app's seeded demo uses the separate `npm run demo` workflow documented in [Seeding and test accounts](SEEDING.md).

## App-side integration

`FirebaseBootstrap.configure()` runs at app initialization. Firebase Authentication persists its session across launches; the app restores it and verifies current account access before opening a role workspace. `FirebaseAccountService` handles sign-in, restoration and sign-out. The app uses Firestore reads, writes, transactions and snapshot listeners for records and real-time updates. The shared coordinator academic access service reads the assigned programme/cohort catalogue, validates pasted emails against the university registry, and uses Firestore transactions for student/supervisor access grants, cohort create/update and project supervisor assignments. Academic directories read only the minimal projection for selected authorized cohorts. The partner directory permits active coordinators to query complete partner account documents, including inactive and multi-role accounts; other roles and broader user queries remain denied. Coordinators can suspend or restore only partner-only accounts with an atomic audit. Firestore rules remain authoritative on every read and write; client-side role and cohort selections are not authorization.

Cloudinary stores current CV uploads, profile photos, opportunity cover images, and encrypted project briefs/evidence. The app uses unsigned upload presets and stores the resulting media references separately in Firestore; no Cloudinary API secret belongs in the app. Firebase Storage is retained only for legacy private CV downloads.

CV and encrypted project-PDF uploads require local `Ufuq/CVServiceConfig.plist` based on `Ufuq/CVServiceConfig.example.plist`, with the Cloudinary cloud name and unsigned presets configured. Profile-photo and opportunity-cover uploads use their app-defined unsigned presets. The local config is ignored by Git; do not add API secrets. See [Cloudinary CV setup](CLOUDINARY_CV_SETUP.md).

## Verification before live use

- Without the plist, verify the app reports that Firebase is unavailable; this is not a demo mode. Use the local emulator setup for a seeded demo.
- Build with the real plist and verify sign-in for an active provisioned test account.
- Verify wrong password, absent account record, suspended account and offline failures.
- Test rules in the emulator: unauthenticated reads denied; own get allowed; other-user get denied except for explicitly authorized flows; broad user collection listing denied; partner queries allowed only to active coordinators; role writes remain restricted; partner access changes require an atomic audit and reject multi-role accounts.
- Review and deploy the `users` roles/status composite index together with the matching rules before using the active-partner directory against hosted Firebase. Builds do not deploy either.
- Deploy only after those checks, using an explicit project ID. No deployment is performed by builds or by this repository.

Reference: https://firebase.google.com/docs/ios/setup and https://firebase.google.com/docs/firestore/security/rules-conditions

## Verify a Firebase connection

`FirebaseCheckView` is a Debug-only developer view, but it is not linked from the current app navigation. Do not expect a connection-check button in the sign-in flow. Verify setup by signing in with an active provisioned test account. If Authentication succeeds but Firestore reports permission denied, the hosted rules may not allow the required read or may not have been deployed. Do not enable broad test-mode access; deploy only the reviewed, tested policy when authorized.

## Run the local rules tests

The test harness uses the official Auth, Firestore and Storage emulators under the non-live `demo-ufuq` project and requires Node 22, matching the Functions runtime. It seeds clearly identified synthetic Auth accounts, registry entries, demo programmes and a scoped test coordinator, and never points at the configured cloud project. Firebase CLI 14.27 is pinned here for the installed Java 17; the app's Apple SDK version is independent.

```sh
cd Tests/FirebaseRules
npm ci
npm test
```

Tests cover registry enumeration denial, scoped lookup and minimal account management projections, full candidate account-read denial, directories, profile isolation, academic role grants, denied role escalation, cross-cohort access, atomic writes, idempotent retries, cohort uniqueness, project supervisor assignment, project discussion membership/content/immutability and student display-name isolation. The emulator seeder uses synthetic accounts and does not connect to hosted Firebase. Keep the dependency lockfile committed. No cloud credentials or login are needed.

### Project discussions

Deploy the updated Firestore rules before using rooms, inbox preferences, group exits, message editing, deletion, mentions or shared read receipts on hosted Firebase. Existing project messages remain compatible. Assigned students, supervisors and industry partners can use project chat. Students and supervisors also need active cohort access. Coordinators retain their separate private blocker conversations.

Room discovery uses a single-field array-contains query on `memberIDs`. Message history uses `createdAt`. The inbox supplies grouped in-app alerts and highlights mentions without copying message bodies into notification documents. There is no remote push delivery. The app listens to each academic participant’s own cohort grant because changes to a separate grant may not immediately invalidate an open message listener.

To run the iOS app against the local emulators, keep the Firebase plist needed for app configuration and add `--use-firebase-emulators` to the Debug scheme's launch arguments. The Debug app then connects Auth, Firestore and Storage to localhost. `UFUQ_FIREBASE_EMULATOR_HOST` may override the host for a device on the same development network. Without that explicit launch argument, app connections are unchanged.

Validation on 13 December 2026: the Ufuq scheme built for the iPhone 17 / iOS 26.5 simulator, the local Firestore/Auth/Storage emulator suite passed 89 tests, and the UfuqModels package passed 28 tests. These checks do not deploy rules or verify hosted account setup. A hosted sign-in still requires a manually created Auth account, synchronized registry, cohort lookup and management projections, directory projections, name reservations, and reviewed/deployed rules.

## Sign-in flow

At launch, the app checks for a persisted Firebase Authentication session and restores it, then verifies that the account is active and provisioned before opening the assigned role's workspace. The splash retries a failed restore once; if it still fails, Sign in offers **Retry session check**. Signed-out users see Sign in. Profile shows the verified account details, permits switching only among assigned roles, and supports sign-out. A restore failure never grants workspace access.

There is no in-app demo-role selector. For synthetic test accounts and records, use the local emulator workflow in [Seeding and test accounts](SEEDING.md); do not use seeded records as hosted data.


## Live student applications

Signed-in students use Firestore opportunities, profiles and applications from Home and Explore. Records must match the shared models in `Sources/UfuqModels`, and record IDs must match their Firestore document IDs. A student profile lives at `studentProfiles/{AuthUID}`. The account must be active and have the student role. Incomplete application drafts can be saved; final submission uses a rules-validated Firestore transaction with a frozen profile/CV snapshot and an atomic event. Publisher decisions and post-submission edits are also constrained by Firestore rules. See [Application submissions](APPLICATION_SUBMISSIONS.md) for the deployed data contract and rollout requirements.

After running the emulator tests, deploy the reviewed rules explicitly to the intended
project with separate authorization. The app reports permission errors until the project
permits the new reads and writes. The local rules permit students to initialize and edit
their own profiles under the shared contract. Application submission, publisher decisions
and post-submission student edits use client Firestore operations protected by deployed
security rules; they are not callable Cloud Function endpoints.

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

### Academic supervision and meeting time proposals

Apply the updated Firestore rules before rolling out the client. On an emulator, open Coordinator Home and refresh Cohort to fill missing academic supervisors for existing active enrolments. This can write enrolment records. Check a student without a placement on Student Home and the assigned supervisor’s Students tab. Confirm the supervisor cannot open unrelated projects. A cohort without any eligible supervisors should show pending assignments until a supervisor joins.

For an upcoming confirmed meeting, propose another time as an invited student. Verify that the organiser receives the proposal and the original time stays in place until all other participants accept. Repeat with a decline and check the original time remains.
