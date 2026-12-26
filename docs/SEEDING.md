# Ufuq local seeding and test accounts

**Shared password for all 15 local accounts** — `123456`

Run `npm run demo` from the repository folder containing `firebase.json`.
Wait for **Local demo ready** and keep the terminal open while testing.
For a first run, follow the setup below. Start with `coordinator@ufuq.test` to see both cohorts.

Each teammate gets a separate local copy of the data. To test two roles together,
switch accounts or run two simulators on the same Mac against the same emulator session.

## First-time setup

Use Node.js 22 or 24, Java 17 or 21 and the Firebase CLI pinned in the repository.
Install the dependencies once, then start the demo.

```sh
npm ci
npm ci --prefix Tests/FirebaseRules
npm run demo
```

1. In Xcode, duplicate the **Ufuq** scheme, name it **Ufuq Local** and uncheck **Shared**.
2. In **Edit Scheme → Run → Info**, choose **Debug**.
3. In **Run → Arguments → Arguments Passed On Launch**, add and tick `--use-firebase-emulators`. Leave `UFUQ_FIREBASE_EMULATOR_HOST` unset.
4. Use your normal local Firebase plist and a dedicated iOS Simulator. Launch from Xcode with **⌘ + R**. Opening the app from the Home Screen or using Release can connect to hosted Firebase.
5. Sign in with a test email below and `123456`. The two registry accounts need onboarding first.

## Test accounts

### Coordinator

| Name | Email | What to test |
| --- | --- | --- |
| Maha Nasser | coordinator@ufuq.test | Semester 1 has a published template. Semester 2 starts empty. Assign a supervisor to Fatima Parker or test granting and revoking access. |

### Students

| Name | Email | What to test |
| --- | --- | --- |
| Dana Redha | dana@ufuq.test | Campus wayfinding app with Dr. Leena. Overdue proposal, open blocker, chat and pending meeting. |
| Zainab Mohamed | zainab@ufuq.test | Network monitoring dashboard with Noora. Approved proposal, first reflection in progress, resolved blocker and confirmed meeting. |
| Fatima Parker | fatima@ufuq.test | First-time onboarding for Accessibility audit. Waiting for supervisor assignment. |
| Jude Ali | jude@ufuq.test | Browse and apply to an open listing. No active placement or prior application. |
| Sarah Ahmed | sarah@ufuq.test | Data visualisation application awaiting Hamed’s decision. |
| Omar Salem | omar@ufuq.test | Mobile usability application awaiting Eng. Fatima’s decision. |
| Hiba Hassan | hiba@ufuq.test | Accept or decline a single-place offer for Accessible checkout redesign. Check placement creation on acceptance. |

### Supervisors

| Name | Email | What to test |
| --- | --- | --- |
| Dr. Leena Abbas | leena@ufuq.test | Reply to Dana, resolve her blocker and respond to her meeting request. |
| Noora Qassim | noora@ufuq.test | Open Students → Details to email or privately message Zainab. Jude is awaiting placement. Open Details → Message student, then sign in as Jude to check Chat → Private and reply. Check Zainab’s progress and meeting. Dana’s project discussion should be inaccessible. |
| Dr. Sami Khalid | sami@ufuq.test | No assignments. Assign to Fatima Parker and compare before and after. |

### Industry partners

| Name | Email | What to test |
| --- | --- | --- |
| Eng. Fatima | eng-fatima@ufuq.test | Palm Digital Studio. Review Omar, track Hiba’s offer and check the closed listing. |
| Hamed Sayed | hamed@ufuq.test | Pearl Systems. Review Sarah and edit the draft. Check that Omar’s application is private to the other partner. |

### Registry accounts for onboarding

| Name | Email | What to test |
| --- | --- | --- |
| Laila Kareem | new-student@ufuq.test | Registry only. Onboard through Student Management, then sign in. |
| Dr. Ahmed Anwar | new-supervisor@ufuq.test | Registry only. Onboard through Supervisor Management and retry to check duplicates. |

## Workflows to try

- **Onboarding** — Sign in as Maha, choose Semester 1 and add Laila through Student Management. Add Dr. Ahmed through Supervisor Management. Try the same email twice, then try a student email in the supervisor form.
- **Assignment** — Open Fatima Parker’s placement, then switch to Maha and assign Dr. Sami. Check both Fatima’s team and Dr. Sami’s student list.
- **Applications** — Review Sarah’s application as Hamed. Switch to Sarah to check the decision. Use Hiba for a pending offer you can accept or decline immediately.
- **Collaboration** — Open Dana’s project, then switch to Dr. Leena to reply, resolve the blocker and respond to the meeting. Check Dana’s view again. Compare with Zainab and Noora’s confirmed meeting.
- **CLP structure** — Compare Semester 1’s published template with Semester 2’s empty state. Save a Semester 1 draft, switch cohorts and return to check that the draft is restored.

## Reset or return to hosted Firebase

**Resetting discards changes to local Auth, Firestore and Storage.** Sign out, stop the app,
press **Ctrl+C** in the terminal and wait for shutdown. Run `npm run demo` again and relaunch
from Xcode. Rebuilding the app alone keeps the current session.

To return to hosted Firebase, sign out and run the original Ufuq scheme with
`--use-firebase-emulators` unchecked. Keep test passwords and seed data out of hosted Firebase.

## Troubleshooting and data boundaries

- **Client is offline** — Check that the terminal still shows **Local demo ready** and that you launched the Debug scheme from Xcode with the argument enabled.
- **Port already in use** — Stop the other emulator session or rules suite. The demo uses localhost ports 9099 for Auth, 8080 for Firestore and 9199 for Storage.
- **Old account or data appears** — Sign out and relaunch. If needed, reinstall Ufuq on the dedicated test simulator.
- **Missing files** — The seed includes no PDFs, CVs or prior submission uploads. Cloudinary is external. Only upload synthetic files because those uploads survive a local reset.

The [seed script](../tools/local-demo.mjs) uses the app’s project ID `ufuq-afa76` as a local
namespace. It requires loopback emulator addresses, checks for empty Auth and Firestore
and uses create-only writes. No service account file is required. Startup checks 15 sign-ins
and 17 allowed or denied reads. The workflows above still need testing in the app.
