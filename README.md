# Ufuq

Bahrain Polytechnic opportunity and CLP app. This foundation includes a SwiftUI iOS app and a shared Swift models package.

## Run the app

1. Open `Ufuq.xcodeproj` in Xcode 26.6 or later.
2. Select the **Ufuq** scheme and an iOS 26+ simulator.
3. Run, then sign in with an active provisioned Firebase account.

For a physical device, select your own development team in Signing & Capabilities and use a unique bundle identifier if required. No team or provisioning profile is committed.

Signed-in students can browse published placements, save and resume application drafts, and review their profile/CV selection. My applications groups records into Active, Drafts and History with dates, status details and owner withdrawal before acceptance. Industry partners can filter received applications, inspect the submitted CV, mark applications under review and offer or reject applicants. Students receive in-app notifications with application-status links. Publisher decisions require deployment of the matching Firestore rules. Other unfinished features show explicit placeholders. Demo entry and sample records have been removed.

Industry partner signup and coordinator review are implemented on `feature/ip-onboarding`; onboarding rules were deployed on 12 December 2026. See [Partner onboarding](docs/IP_ONBOARDING.md).

## Known limitations

### University sign-in and password recovery

All four roles use Firebase Authentication for email and password sign-in. Students, supervisors and coordinators use their university email addresses, but their Ufuq passwords are managed separately. Changing a university password does not change the Ufuq password.

Users in any role can select **Forgot password?** on the sign-in screen to request a reset link at their registered email address. The link resets only the Ufuq password. University single sign-on (SSO) is planned as a future enhancement for academic users.

### Opportunity closure notifications

When an industry partner closes an opportunity, the notification feature alerts **up to 16 eligible applicants**. It prioritises applications in this order — offered, shortlisted, under review, then submitted. Within each status, the most recent applications come first. Any remaining applicants receive no closure alert. Their application status stays unchanged.

Ufuq closes the opportunity and creates the alerts in one transaction. [Firestore allows 20 document access calls](https://firebase.google.com/docs/firestore/manage-data/transactions#security_rules_limits) when security rules evaluate the whole transaction. Ufuq caps alerts at 16 to leave room for permission and opportunity checks. The current rules require alerts to be created at closure, so a later batch cannot reach the remaining applicants.

### Group chats

A new project group chat can have **3–20 participants, including the creator**. The creator selects 2–19 people from one active project. The creator is the first admin. Tap the group header to rename the group or add eligible project members. Use the menu beside a participant to remove them or transfer admin. Transfer admin before leaving an active group with other participants.

**Before placement**, a student with an assigned supervisor can create an academic support group with that supervisor and their cohort coordinator. Its three roles are fixed. The student can rename it. It has its own history, separate from the private supervisor chat.

**History is shared in project groups.** People you add can read earlier messages. Removal revokes access to the group and leaves project access unchanged. Direct chats and the main project discussion have no group admin controls.

Deploy the matching Firestore rules before creating groups with the updated app. Existing named groups without an `adminID` keep their previous behaviour. An authorised operator can set that field to a verified current participant's UID after confirming ownership. The app never infers ownership from the order of names.

Ufuq sets the 20-person cap in the app and enforces it in Firestore security rules. The rules check invitees against the project's member list, so the group size is independent of Firestore's transaction access limit.

## Local demo and test accounts

See [Seeding and test accounts](docs/SEEDING.md) for first-time setup, logins, the shared
demo password, test workflows and reset instructions. After setup, run `npm run demo`
and keep the terminal open while testing. Use the [team testing plan](docs/TESTING.md) for named feature cases, light and dark mode coverage, keyboard checks and handoffs.

## Import university accounts

Use this local **Admin SDK** command to prepare a whole intake of students and academic supervisors. Run it once per new roster or for individual additions. Both roles can share one CSV. No Cloud Functions deployment or Blaze upgrade is needed for this tool.

**There are two steps.** A trusted operator imports university identities. A coordinator then grants access to an authorized cohort inside Ufuq. Someone created separately in the Firebase Auth console still needs to be included in an import. This command runs on demand, with no background trigger.

### 1. Prepare the roster

From the repository folder containing `firebase.json`, use Node.js 22 and run `npm ci --prefix functions --include=dev`. Enable Email/Password sign-in and create the default Firestore database as described in [Firebase setup](docs/FIREBASE_SETUP.md).

For a hosted import, use an authorized administrator's Application Default Credentials with access to Firebase Auth and Firestore in the target project. If you use the Google Cloud CLI, run `gcloud auth application-default login` once. Alternatively, point `GOOGLE_APPLICATION_CREDENTIALS` at an existing trusted credential file outside the repository. Firebase CLI sign-in alone does not supply these credentials. Never commit credentials or rosters.

Save a UTF-8 CSV **outside the repository**, for example at `~/Downloads/ufuq-roster.csv`. Use approved accounts only. The sample addresses below are fictional.

```csv
email,name,role
sara@example.org,Sara Ahmed,student
ali@example.org,"Hassan, Ali",supervisor
```

- Use the header shown and a name of 1–120 characters. Quote names containing commas. Emails are trimmed and lowercased. Duplicate emails, malformed rows and roles other than `student` or `supervisor` stop the import.
- Do not include passwords, cohort IDs, programmes, coordinator accounts or industry partners.
- An optional fourth column, `uid`, pins a row to a known Firebase Auth UID. Leave it blank for new accounts. Providing a UID prevents creation if that account is missing or has a different UID.
- For an existing **unverified** Auth identity with no matching Ufuq account or trusted registry record, first confirm ownership against the approved university records. Then supply the confirmed UID from Authentication → Users. Never trust an unverified email alone. An example with a mixed roster follows.

```csv
email,name,role,uid
sara@example.org,Sara Ahmed,student,
ali@example.org,Ali Hassan,supervisor,REPLACE_WITH_CONFIRMED_AUTH_UID
```

### 2. Preview and apply

Run from the repository root. Set the project explicitly and verify it before applying. For hosted use, make sure `FIREBASE_AUTH_EMULATOR_HOST` and `FIRESTORE_EMULATOR_HOST` are unset.

```sh
PROJECT="your-firebase-project-id"
ROSTER="$HOME/Downloads/ufuq-roster.csv"
node functions/import-university-accounts.js --project "$PROJECT" --csv "$ROSTER"
```

The default **dry run** reads Auth and Firestore and prints row numbers, roles, planned actions and totals. It does not print names, emails, passwords or UIDs. Check every planned creation for typos, especially if you expected an existing account.

| Plan | Effect with `--apply` |
| --- | --- |
| `createAuthAndRegistry` | Create an email/password Auth account and its registry entry. |
| `createRegistry` | Reuse the existing Auth UID and create only the missing registry entry. |
| `unchanged` | Skip a matching registry entry. |
| `conflicts` | Stop before any writes. Check the reported rows for disabled accounts, identity, name or role mismatches, old records or partner registrations. |

After reviewing the plan, run the first command below to apply and the second to verify. A successful repeat preview should show only `unchanged` rows.

```sh
node functions/import-university-accounts.js --project "$PROJECT" --csv "$ROSTER" --apply
node functions/import-university-accounts.js --project "$PROJECT" --csv "$ROSTER"
```

The importer creates `universityAccounts/{normalizedEmail}` with `id` equal to the Auth UID, `normalizedEmail`, `displayName`, `permittedRole` and `isEnabled: true`. It preserves existing passwords, verification flags, names, roles, profiles, assignments and registry records. No `eligibleCohortIDs` or per-cohort backfill is needed for normal onboarding. For older UID-keyed data, see the [legacy migration instructions](docs/FIREBASE_SETUP.md).

**Recovery.** Each registry creation uses a Firestore transaction. Auth and Firestore cannot commit together. A runtime failure can leave earlier rows completed or a new Auth account without its registry entry. Check the reported row in Auth, confirm its UID if needed, and repeat the dry run before applying again. Do not delete or recreate the account. Avoid concurrent imports.

### 3. Grant access and sign in

1. In the coordinator workspace, open **Manage Students** or **Manage Academic Supervisors**. Choose the programme and active cohort, then open the corresponding bulk onboarding form.
2. Paste the emails for that role, review the results and confirm. Ufuq creates the access and directory records plus student enrolments or supervisor participation. Restore revoked access separately from the person's directory details.
3. Existing users keep their sign-in credentials. New users receive a unique random password that is never printed or saved by the importer. Use **Forgot password?** in Ufuq to set a password via email. The importer does not send invitations or mark email addresses as verified. Use a reachable mailbox for new hosted accounts. For mailbox-free demonstrations, use the Auth emulator's password reset link or import existing approved demo accounts with known credentials.

### Local verification

Install the test tooling with `npm ci --prefix Tests/FirebaseRules` and have Java available for Firestore. The following commands run the tests and exercise the CSV command against a temporary local project. Use a synthetic roster without pre-existing UIDs for the local example.

```sh
Tests/FirebaseRules/node_modules/.bin/firebase emulators:exec --project demo-ufuq --only auth,firestore \
  'npm test --prefix functions'

Tests/FirebaseRules/node_modules/.bin/firebase emulators:exec --project demo-ufuq --only auth,firestore \
  'node functions/import-university-accounts.js --project demo-ufuq --csv "$HOME/Downloads/ufuq-demo.csv" --apply'
```

The importer rejects a partial emulator configuration. Both services must run on localhost with a `demo-` project ID. The temporary emulator data disappears when the command exits.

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

## Loading and Firestore lookups

Student Home queries the signed-in student's offers and fetches listing titles for offers still open. Explore and Saved load the catalogue for search and filtering. Shared Files displays ten PDFs per page and fetches one extra record to decide whether to show **Load more files**. Pull to refresh to return to the newest files.

Avatars and opportunity covers share an in-memory image cache with a 32 MiB cost target and an 80-image count target. Switching accounts or signing out clears the decoded images. Private PDFs and access checks bypass this cache.

The [Firestore index configuration](firestore.indexes.json) covers enrolments, milestones, submissions, team meetings, reviewer notes and offers. For a hosted release, review the index differences for the target project, deploy the indexes and wait for them to finish building. Local emulator tests verify query results and permissions. They cannot confirm hosted index readiness or speed.

## Backend status

The Firebase SDKs, optional initialization and account service are prepared on the Firebase setup branch; see [Firebase setup](docs/FIREBASE_SETUP.md). The sign-in screen verifies the account and opens its assigned role’s navigation. Profile displays real account details and supports sign-out. Signed-in students can browse published Firestore opportunities from Explore and save, resume and review real application drafts from Home. Their provisioned student profile supplies the shared profile fields and optional CV metadata. Incomplete drafts can be saved before completing the profile and CV. Final submission uses a transaction validated by Firestore rules, with a frozen profile/CV snapshot and an atomic event. Deploy the reviewed submission rules before live use; see [Application submissions](docs/APPLICATION_SUBMISSIONS.md). Project journeys use the shared Firebase project service. Other unfinished feature screens remain placeholders. The checked-in Firestore rules now include active-student opportunity/profile reads and private application drafts. These updated rules must be tested and explicitly deployed to the intended Firebase project before live use. Direct Cloudinary CV uploads use an unsigned PDF preset; configure it and deploy the reviewed profile rules before live use. Before connecting live data, implement the permissions and state transitions described in the data contract. Cloudinary secrets belong on a trusted backend. Local Firebase configuration is ignored by Git.

Direct Cloudinary CV upload setup: [Cloudinary CV setup](docs/CLOUDINARY_CV_SETUP.md). This integration requires a configured unsigned PDF preset and reviewed Firestore rules.
