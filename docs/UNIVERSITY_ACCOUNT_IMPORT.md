# Import university accounts

[← Back to README](../README.md)


Use this local **Admin SDK** command to prepare a whole intake of students and academic supervisors. Run it once per new roster or for individual additions. Both roles can share one CSV. No Cloud Functions deployment or Blaze upgrade is needed for this tool.

**There are two steps.** A trusted operator imports university identities. A coordinator then grants access to an authorized cohort inside Ufuq. Someone created separately in the Firebase Auth console still needs to be included in an import. This command runs on demand, with no background trigger.

### 1. Prepare the roster

From the repository folder containing `firebase.json`, use Node.js 22 and run `npm ci --prefix functions --include=dev`. Enable Email/Password sign-in and create the default Firestore database as described in [Firebase setup](FIREBASE_SETUP.md).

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

The importer creates `universityAccounts/{normalizedEmail}` with `id` equal to the Auth UID, `normalizedEmail`, `displayName`, `permittedRole` and `isEnabled: true`. It preserves existing passwords, verification flags, names, roles, profiles, assignments and registry records. No `eligibleCohortIDs` or per-cohort backfill is needed for normal onboarding. For older UID-keyed data, see the [legacy migration instructions](FIREBASE_SETUP.md).

**Recovery.** Each registry creation uses a Firestore transaction. Auth and Firestore cannot commit together. A runtime failure can leave earlier rows completed or a new Auth account without its registry entry. Check the reported row in Auth, confirm its UID if needed, and repeat the dry run before applying again. Do not delete or recreate the account. Avoid concurrent imports.

### 3. Grant access and sign in

1. In the coordinator workspace, open **Manage Students** or **Manage Academic Supervisors**. Choose an active cohort in your assigned programme, then open the corresponding bulk onboarding form.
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
