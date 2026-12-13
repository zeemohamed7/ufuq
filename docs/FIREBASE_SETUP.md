# Firebase setup

The iOS app uses Firebase Authentication and Cloud Firestore for sign-in, academic access management and catalogue data. Academic onboarding and cohort management use rules-validated Firestore transactions; they do not depend on Cloud Functions. Existing Functions remain for unrelated trusted triggers. Cloud project creation is a console setup step; no rules or Functions are deployed by the app or its builds.

## Create the shared development project

1. Open https://console.firebase.google.com/ and create a project for Ufuq. Analytics is optional and is not used by this app.
2. Register an Apple app with the exact bundle identifier `bh.edu.polytechnic.ufuq`.
3. Download `GoogleService-Info.plist` and place it at `Ufuq/GoogleService-Info.plist`. The synchronized Xcode app folder includes it as a resource. Keep the filename unchanged. It is ignored by Git; share it with teammates privately.
4. Enable Authentication → Email/Password.
5. Create the default Cloud Firestore database in production mode. Choose the region deliberately with the team before creating it.
6. Review `firestore.rules` and test with the Firebase emulator before deploying. The rules keep the academic account registry inaccessible to clients, allow only cohort-scoped lookup and minimal directory records, validate academic access, cohort and supervisor-assignment transactions, and protect account roles, coordinator scope and partner registration. These local rules are not deployed automatically.

The app remains in demo mode without the plist. A present configuration with a mismatched bundle identifier is rejected without initializing Firebase. This configuration check is local; it does not verify network connectivity.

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

For each student or academic supervisor demonstration identity:

1. Manually create the synthetic account in the hosted Firebase Authentication project using the agreed test password `123456`. Copy the Auth UID. Do not use a real student's personal data.
2. Through trusted developer administration, create `academicAccountRegistry/{UID}` with `id` equal to the Auth UID, `normalizedEmail` as the lowercase/trimmed email, `permittedRole` set to exactly `student` or `supervisor`, `isEnabled` set to `true`, and `eligibleCohortIDs` listing only cohorts the account may join.
3. For each eligible cohort, create `academicAccountLookup/{cohortID}/emails/{normalizedEmail}` with the matching UID, normalized email, role, cohort ID and enabled state. Keep both records synchronized through trusted developer administration; clients cannot read the canonical registry or list lookup records.
4. For each eligible cohort, create `academicAccountManagement/{cohortID}/accounts/{UID}` with only `id`, `cohortID`, `email`, `displayName`, `accountStatus`, `isProvisioned`, `roles` and `updatedAt`. Use the account's existing values when a `users/{UID}` record already exists. Otherwise use the normalized email as `displayName`, `"unprovisioned"` as `accountStatus`, `false` as `isProvisioned`, and an empty roles array. Coordinators can read only this minimal projection in an authorized cohort; they cannot read the full candidate user record.

Before deploying the revised rules to a project with existing academic data, prepare a migration inventory:

- Add cohort eligibility to each registry record and create its per-cohort email lookup.
- Create `academicAccountManagement/{cohortID}/accounts/{UID}` projections for every eligible registry account, reflecting the current `users/{UID}` account status, roles and display name. For accounts with no Ufuq user record, use the unprovisioned values described above.
- Create allowlisted `academicDirectory/{cohortID}/accounts/{UID}` projections for already-onboarded students and supervisors, plus `academicDirectorySync/{UID}` pointers containing their projection cohort IDs.
- Create a `cohortNameReservations/{key}` record for every existing cohort, using `programmeID|trimmed academicYear|lowercased trimmed cohortName`. Check for duplicate keys first; existing duplicates need a reviewed resolution before the rules can enforce uniqueness.
- Do not rewrite existing student profiles or CV metadata. Existing profiles are intentionally not readable by coordinators.

These are hosted data migrations for an authorized operator to perform; the app, tests and build do not change hosted records or deploy rules. Do not deploy the revised rules until the projections are backfilled and reviewed.

The app does not create Auth identities, reset passwords, change email verification, send invitations, sign students in, or interrupt the coordinator's authenticated session. It associates only a registered UID with the requested Ufuq role and academic records through an atomic transaction. Missing registry entries, disabled accounts, duplicate email mappings and role mismatches are reported as failed results; they are not reported as successfully onboarded. The registry cannot prove that the Auth UID still exists or is enabled, so developers must maintain it manually. Student numbers remain optional; names are not inferred from email.

For the local `demo-ufuq` emulators, the seeder creates `coordinator@ufuq.test`, `student.alpha@ufuq.test` and `supervisor.alpha@ufuq.test` with password `123456` only when each Auth account is absent, and never resets an existing password. It seeds synthetic registry mappings, two demo programmes, a demo cohort and the coordinator's programme/cohort permissions. The Auth and Firestore emulators are required for seeding; the academic transaction and rules tests do not require the Functions emulator.

## App-side integration

`FirebaseBootstrap.configure()` runs at app initialization. `FirebaseAccountService` handles sign-in, restoration and sign-out. The shared coordinator academic access service reads the scoped programme/cohort catalogue and per-cohort email lookup, then uses Firestore transactions for student/supervisor access grants, cohort create/update and project supervisor assignments. Directory screens read only the minimal projection for a selected authorized cohort. Firestore rules remain authoritative on every read and write; client-side role and cohort selections are not authorization.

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

The test harness uses the official Auth, Firestore and Storage emulators under the non-live `demo-ufuq` project and requires Node 22, matching the Functions runtime. It seeds clearly identified synthetic Auth accounts, registry entries, demo programmes and a scoped test coordinator, and never points at the configured cloud project. Firebase CLI 14.27 is pinned here for the installed Java 17; the app's Apple SDK version is independent.

```sh
cd Tests/FirebaseRules
npm ci
npm test
```

Tests cover registry enumeration denial, scoped lookup and minimal account management projections, full candidate account-read denial, directories, profile isolation, academic role grants, denied role escalation, cross-cohort access, atomic writes, idempotent retries, cohort uniqueness and project supervisor assignment rules. The emulator seeder uses synthetic accounts and does not connect to hosted Firebase. Keep the dependency lockfile committed. No cloud credentials or login are needed.

To run the iOS app against the local emulators, keep the Firebase plist needed for app configuration and add `--use-firebase-emulators` to the Debug scheme's launch arguments. The Debug app then connects Auth, Firestore and Storage to localhost. `UFUQ_FIREBASE_EMULATOR_HOST` may override the host for a device on the same development network. Without that explicit launch argument, app connections are unchanged.

Validation on 13 December 2026: the Ufuq scheme built for the iPhone 17 / iOS 26.5 simulator, the local Firestore/Auth/Storage emulator suite passed 89 tests, and the UfuqModels package passed 28 tests. These checks do not deploy rules or verify hosted account setup. A hosted sign-in still requires a manually created Auth account, synchronized registry, cohort lookup and management projections, directory projections, name reservations, and reviewed/deployed rules.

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
