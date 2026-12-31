# Ufuq • Team demo and testing guide

Section 05 · Group 01 · Based on the **final feature list**, 26 December 2026

**Local password for all 28 accounts — `123456`.** In the walkthroughs, `leena` means `leena@ufuq.test`. Use the [full account directory](#account-directory) to jump straight to any stage. Dates move with the seed, so find records by title or name.

Use the [team testing plan](TESTING.md) for individual assignments, negative cases and keyboard checks.

## Find your two demo features

| Presenter | First demo | Second demo | Also developed | Test these for teammates |
| --- | --- | --- | --- | --- |
| Zainab Mohamed | [05 Workspace](#f05) | [11 Accounts and cohorts](#f11) | Shared access, [03 Posting](#f03), [A1 Chat](#a1), [A2 Meetings](#a2) | [02 Bookmarks and alerts](#f02), [06](#f06), [08](#f08) |
| Dana Alajmi | [04 Applications](#f04) | [06 Deliverables](#f06) | [A3 Partner approval](#a3) | [05](#f05), [09](#f09), [11](#f11) |
| Widad Mohammed | [07 Supervision](#f07) | [08 CLP and monitoring](#f08) | — | [01](#f01), [10](#f10) |
| Shahad Mohammed | [02 Discovery and alerts](#f02) | [09 Horizon](#f09) | — | [03](#f03), [07](#f07) |
| Sara Alsobah | [01 Profile and CV](#f01) | [10 AI recommendations](#f10) | — | [02 Discovery](#f02), [04](#f04) |

## Replace the shared Firebase demo (maintainer only)

**This deletes every Firebase Authentication account and every document in the default Firestore database of `ufuq-afa76`, including nested collections.** No backup or automatic rollback. Ask everyone to sign out and stop testing first. Existing Cloudinary assets, Storage objects, rules, indexes and project settings stay in place.

1. From the directory with `firebase.json`, run `npm ci` once. Use Google Application Default Credentials with Auth and Firestore admin access (`gcloud auth application-default login` if needed).
2. Run `npm run seed:preview`. This reads the user count and root collection names without writing anything.
3. Only for a full reset, run `npm run seed:firebase -- --confirm=ufuq-afa76`. It uploads synthetic CVs and encrypted files using the app’s Cloudinary presets and checks each download before deletion. A failed upload can leave Cloudinary assets. If replacement fails after deletion, fix the error and rerun the full reset with testing still paused.
4. Wait for **Verified hosted accounts**. The terminal shows the private login file in your home folder (`ufuq-demo-*.tsv`). Each run generates fresh passwords. Share only the needed logins privately. Never commit the file.
5. Launch the normal Ufuq scheme with `--use-firebase-emulators` disabled. Check Ghassan’s coordinator dashboard, Zainab’s shared brief and Fatima’s blocker evidence. Everyone shares this database. Use the local steps below for repeatable tests and emulator email links.

### Reseed hosted Firestore while preserving logins

Use this path when refreshing demo records without resetting existing passwords. It replaces **all documents in the default Firestore database of `ufuq-afa76`**, including nested collections. Ask the team to sign out and pause writes first. Rules, indexes, Storage objects and existing Auth accounts remain unchanged. Synthetic Cloudinary uploads are verified before Firestore deletion.

```sh
node tools/hosted-demo.mjs --preview --firestore-only
node tools/hosted-demo.mjs --replace --firestore-only --confirm=ufuq-afa76
```

These commands use Application Default Credentials. Maintainers already signed into the locally installed Firebase CLI can explicitly add `--firebase-cli` to both commands instead. Credentials are never printed or saved by the tool.

A missing Auth identity stops the reset. To add missing synthetic demo identities while preserving all existing accounts and passwords, review the preview and explicitly add `--create-missing-accounts` to both commands. An email registered under a different UID is a conflict and stops the operation. New passwords, if needed, are saved only in a private `~/ufuq-demo-new-accounts-*.tsv` file; never commit or post it. No existing password changes.

### Latest hosted Firestore refresh · 31 December 2026

Refreshed `ufuq-afa76` with **640 documents, eight projects, ten partner decision receipts and 13 awards**. Existing 26 Auth accounts/passwords were preserved; the missing `sara.hr` and `palm-contact` synthetic contacts were created, bringing the demo to 28 identities. The private login list for those new contacts stays outside the repository. Rules, indexes and Storage configuration were not deployed.

Validation passed: eight seed regression cases; isolated emulator rehearsal with 28 sign-ins and 91 access checks; full and Firestore-only resets with password preservation; hosted read-back integrity for every seeded document. The current main app also built successfully for the simulator. These automated checks do not replace a new manual walkthrough of every screen.

### Approval and achievement integrity

Every generated seed, and the records read back after a Firestore-only reset, must pass `tools/demo-validation.mjs`:

- **Proposal gate:** the student's current proposal needs supervisor academic approval **and** the assigned industry partner's proposal receipt before any reflection or later-stage submission. Both approval dates precede the later submission.
- **Final sign-off:** Demo & viva voce needs academic approval and the assigned partner's final sign-off before project completion. Final sign-off happens after the reflections and final submission; it is not a prerequisite for starting reflections.
- **Maryam:** Clinic waiting time analytics is completed, all seven stages are academically approved, both partner receipts exist, all eight skills have verified review evidence, and five awards are stored under her account.
- **Earned skills and awards:** each evidence source belongs to that student and an ongoing or completed project. No pre-placement account receives earned Horizon skills or awards. CV keywords and recommendation interests are not earned skills.
- **Opportunity covers:** all 25 postings include one of seven professionally styled editorial photographs. Metadata is preserved in `seed-assets/opportunity-covers/covers.json` and reused on every reset.
- **Awards:** 13 explicit `users/{uid}/achievements` records back the passport examples. Maryam and Yusuf each have five; Omar has research contributor; Zainab and Jude have team collaborator. Every award points to approved supervisor review evidence from its recipient's project.

Run `node --test tools/demo-validation.test.mjs` for negative regression cases and `npm run seed:check` for the isolated emulator rehearsal, access checks and reset verification. A malformed seed fails before destructive writes.

### Change hosted demo passwords without resetting data

For a temporary shared login, set `UFUQ_DEMO_PASSWORD` privately in your shell and run `npm run seed:passwords -- --confirm=ufuq-afa76`. Then unset the variable. This checks every demo UID and email before updating Firebase Authentication, including the coordinator. It leaves Firestore untouched. Share the password privately. The previous TSV passwords will no longer work. A full reseed generates fresh individual passwords again.

For a disposable rehearsal run `npm run seed:check` after installing both sets of local dependencies below. This uses isolated emulator ports and simulated Cloudinary uploads.

## Start or reset locally

1. Open `Ufuq.xcodeproj` in Xcode 26.6 or later. Check that the team's private `Ufuq/GoogleService-Info.plist` is present. See [Firebase setup](FIREBASE_SETUP.md). Use Node.js 22 or 24 and Java 21.
2. From the folder containing `firebase.json`, run the first two commands once, then the last command for each session.

   ```sh
   npm ci
   npm ci --prefix Tests/FirebaseRules
   npm run demo
   ```

3. Wait for **Local demo ready**. Keep the terminal open. In Xcode, duplicate the Ufuq scheme as **Ufuq Local**, uncheck **Shared** and select **Run → Info → Debug**. Under **Run → Arguments → Arguments Passed On Launch**, add and enable `--use-firebase-emulators`. Leave `UFUQ_FIREBASE_EMULATOR_HOST` unset.
4. Run with **⌘R** on an iOS 26+ simulator. Always launch through this scheme. A Home Screen launch or Release build can use hosted Firebase. Sign in as `coordinator@ufuq.test` and confirm you see **Ghassan Alshajjar**. If the expected records are missing, check the scheme before editing anything.
5. For handoffs, run two simulators on the **same Mac** against the same terminal session, or sign out and switch accounts. Refresh or reopen the destination after the other person acts. Separate Macs have separate data.

**Reset between rehearsals** — Sign out, stop both apps, press **Ctrl+C** in the demo terminal, wait for shutdown, then run `npm run demo` and relaunch through Xcode. This discards local edits for everyone on that session. Rebuilding alone keeps them. To use hosted Firebase again, sign out and return to the original scheme.

## Before presenting

- **Prepare** two accounts for your first handoff. Have a small synthetic PDF ready in Files. Use synthetic documents and photos only. New uploads can reach Cloudinary and survive a reset.
- **Show** the starting state, perform one change, then show the result as the receiving account. Explain who can do it and what happens if access is missing. A seeded result is a useful shortcut, but it doesn't prove the action just succeeded.
- **Protect the next person's examples.** Show Reema's recommendations before editing her CV, Ali's pre-placement chat before accepting his offer and Mariam's unassigned state before onboarding a Business supervisor. Use Dana for approval and Sarah for revision. Transfer chat admin and publish CLP changes last.
- **Record test results** with the feature ID, accounts, action, expected result, actual result and a screenshot if it fails. Mark unavailable paths as blocked. Reset before retrying a one-time decision.

**Shared access · Zainab** — Try an incorrect password, then sign in correctly and check the role's Home and tabs. Sign out before switching roles. Try **Forgot password?** with a seeded address and check the Auth emulator output for a reset link. The emulator sends no real email. Avoid changing a shared demo password during rehearsal.

## Assigned feature walkthroughs

<a id="f01"></a>
### 01 · Student Profile and CV

**Sara → Widad** (developer → tester) · `reema` or `ali`

1. Open **Profile**. Show the CV, interests, experience and portfolio links. Open Horizon to show earned skills. Reema's CV includes Figma and Illustrator.
2. Edit a profile field, save and reopen it. Check the saved value survives signing out and back in. Cancel a second edit and check it is discarded.
3. Preview a CV before applying. Test a replacement with a synthetic PDF after [10](#f10). Check an unsupported file is filtered out or rejected and the previous CV remains available.

<a id="f02"></a>
### 02 · Opportunity Discovery, Bookmarks and Notifications

**Shahad → Sara** for discovery · **Shahad → Zainab** for bookmarks and alerts

1. As `ali`, open **Explore → Programme → ICT**. Expect three published listings on a fresh seed. Search for **Booking API testing**, try a location filter, then clear the filters. Check that an unmatched search gives an empty state.
2. Save a listing, reopen **Saved** and remove it. **Water pump modelling** starts saved. Check both screens agree after refresh.
3. As `noor`, open the bell → **Unread** → **Placement offer received**. Check it opens the checkout application and leaves Unread once read. Compare **All** and check a preference survives reopening settings. For other roles try Leena's proposal, Hamed's applicant and Ghassan's blocker message.

<a id="f03"></a>
### 03 · Opportunity Posting

**Zainab → Shahad** · `hamed` → `ali`

1. In **Postings**, open **Traffic analysis toolkit**. Confirm Ali cannot find the draft in Explore.
2. Edit the requirements, capacity and dates. Use **ICT** for eligibility. Preview and publish. Refresh Ali's Explore and check the title and programme filter.
3. Edit the published listing, verify the update, then close it and check it no longer accepts applications. For a closure alert, use **Data visualisation internship** with Ali's submitted application after [04](#f04). Confirm the application stays submitted if no decision was made.

<a id="f04"></a>
### 04 · Applications and Application Status

**Dana → Sara** · `mariam` → `eng-fatima` → `ali`

1. As Mariam, resume **My applications → Drafts → Sales forecasting**. Review the application, confirm consent and submit. Check the status changes from draft to submitted and Palm Digital Studio can find it under **Applicants**.
2. As Eng. Fatima, open Ali's shortlisted **iOS development internship** application. Inspect his CV and private note, then offer the single place. Check Ali sees the offer and terms without the private note.
3. Accept as Ali and check placement onboarding. For an immediate decision use `noor` → **Accessible checkout redesign** instead. Decline and verify no placement opens. Reset to test both outcomes on the same offer.

<a id="f05"></a>
### 05 · Active Project Workspace

**Zainab → Dana** · `zainab` → `jude` → `noora`

1. Open **Home → Open journey** for **Network monitoring dashboard**. Show the team, current stage and deadline. Open the shared brief and send a project discussion message.
2. As Jude, check the same message and project files. His Reflection 3 needs revision while Zainab is on Reflection 1. Their submission histories should differ.
3. As Zainab, report a blocker with category, urgency and a synthetic attachment. As Noora, open **Reported blockers** and check the evidence. For a ready-made escalation use [08](#f08). Show [meetings](#a2) from the workspace. For first-time onboarding use `ahmed`.

<a id="f06"></a>
### 06 · Milestones and Deliverables

**Dana → Zainab** · `zainab` → `noora` or `leena` → `dana`

1. As Zainab, inspect the lock on Reflection 2, submit Reflection 1 and reopen the journey. Check Reflection 2 unlocks on submission. Zainab already has both proposal approvals.
2. As Noora, find the new submission. For a ready-to-review PDF, use Leena → **Submission reviews → Dana → Project proposal**. Open the PDF, approve with one demonstrated skill, then check Dana's feedback, progress and Horizon evidence.
3. Jump to Hiba for thesis evidence or Omar for the final presentation. Follow the partner checks in [coverage limits](#coverage-limits).

<a id="f07"></a>
### 07 · Student Progress Monitoring and Supervisor Feedback

**Widad → Shahad** · `leena` → `sarah`

1. Open **Students** and find Fatima Parker's overdue Reflection 2. Compare the due date with the action queue. Open progress and expand milestones.
2. Open **Submission reviews → Sarah → Reflection 4**. Check version 2 and previous feedback. Request a revision with a specific instruction such as “Explain the change you made after user testing.”
3. As Sarah, reopen **Updates & feedback**. Verify the instruction, revise and submit. As Leena, check the next version arrives for review. Use Jude's Reflection 3 to show a pre-existing request.
4. For blocker escalation, open Dana's campus blocker as Leena. Escalate and check Ghassan receives the case. Keep Fatima's existing case for 08.

<a id="f08"></a>
### 08 · Coordinator Monitoring and CLP Structure Management

**Widad → Zainab** · `coordinator` → `fatima`

1. In **Cohort**, find Fatima under **Overdue**. Open her progress. In **Home → Escalated blockers**, open her Accessibility audit report, inspect **Lab ticket.pdf**, send a private reply and resolve with a note.
2. As Fatima, check **My blockers** and the private conversation. Verify the case is resolved and no longer counted as open on Ghassan's dashboard.
3. As Ghassan, open **CLP structure → Semester 1 → Published → Version history**. Select Version 2 and choose **Compare with → Version 1**. Confirm that only Version 2 requires a risk register for the project proposal. Use an ICT cohort for a fresh draft; Engineering and other programmes must not be selectable. Add, edit, reorder and remove a test stage where permitted. Review the differences before publishing. Reopen the published structure and confirm earlier projects retain their version.

<a id="f09"></a>
### 09 · Horizon Competencies and Skill Evidence

**Shahad → Dana** · `maryam` → `leena` → `sarah`

1. Open **Home → Horizon competencies → Progress** as Maryam. Compare seven approvals with **Skills** (eight verified) and **Awards** (five evidence-backed stamps). Open a constellation and inspect the supporting work. Compare with an unfinished skill on Dana's account.
2. As Leena, open **Meetings → History → Sarah**. Record attendance, enable demonstrated skills and select one. Check Sarah's evidence source after refresh. Compare Jude's absence with Zainab's attended meeting.
3. Confirm attendance alone does not verify skills. A supervisor must select them. Repeated evidence for one skill should increase evidence without counting a new skill. Awards are automatic.

<a id="f10"></a>
### 10 · AI Opportunity Recommendations · Advanced

**Sara → Widad** · `reema` and `mariam`

1. As Reema, inspect the Figma and Illustrator CV, then open **Explore → Orbit Radar**. Look for **Accessible checkout redesign**. Compare the match reasons with the listing and CV. The two radar markers highlight up to two profile matches.
2. On a supported device with Apple Intelligence available and a reachable test CV, compare each quoted line with the source. Identify a requirement with no supporting evidence. Keep hiring decisions separate from suggestions.
3. Compare Mariam's consent-off state before enabling recommendations. See [coverage limits](#coverage-limits) for device and ranking limitations.
4. As `eng-fatima`, open **Applicants → Best match**. Filter to one listing. Open a consenting applicant and inspect **Why this match**. When CV evidence is available, compare **Show CV lines** with the submitted CV. Check **Newest** restores submission order and that unscored applicants remain visible.

<a id="f11"></a>
### 11 · Academic Account and Cohort Management

**Zainab → Dana** · `coordinator` → `new-student` → `leena` → `sami`

1. Open **Home → Cohorts**. Create a uniquely named test cohort, edit it, then deactivate it. Check it disappears from onboarding. Use **ICT → Semester 1** for the next step.
2. In **Students → Bulk student onboarding**, paste `new-student@ufuq.test` twice with an invalid address. Review the results, remove invalid entries and enrol Laila once. Check her assignment and sign in as Laila.
3. Show **Cohort → Unassigned → Mariam** before adding `new-supervisor@ufuq.test` to Business placement. Refresh and check assignment. If still unassigned, use the manual action and record what happened.
4. Open **Bus journey planner** as Leena. Confirm she can see Ahmed’s project and milestones immediately. Check that Sami cannot see the project and Ghassan has no pending assignment for it. Check restoration separately using Amal in the [restricted accounts](#accounts-that-need-an-action-first).

## Additional features

<a id="a1"></a>
### A1 · Real-time messaging

**Developer — Zainab.** Start on a fresh seed. Open **Chat → All**, choose a group and tap its header. Each admin already owns a different group, so nobody needs to transfer ownership to start the demo.

| Group | Sign in as admin | Compare with a member | Test on a fresh seed |
| --- | --- | --- | --- |
| Traffic analysis | zainab@ufuq.test | Jude | Add Hamed, verify history, then remove him. |
| Reflection clinic | noora@ufuq.test | Zainab | Rename as Noora. Check the title updates for Zainab and she cannot rename it. |
| Partner handover | hamed@ufuq.test | Noora | Add Zainab. Transfer admin to Noora and check Hamed loses the controls. |
| Campus route planning | coordinator@ufuq.test | Dana | Add Eng. Fatima from Palm Digital Studio. Confirm unrelated project members are absent. |
| Placement advice | ali@ufuq.test | Noora or Ghassan | Open **Group info** and rename as Ali. This pre-placement group has fixed membership. Check that the private CV chat with Noora stays separate. |

**Quick comparison** — Sign in as Zainab. Compare **Traffic analysis** with **Reflection clinic**. The same three people are in both, but Zainab only manages the first. Direct chats and the whole-project discussion have no admin controls.

**Full walkthrough**

1. As Zainab, open **Chat → Traffic analysis**. Send a mention to Jude. Have Jude open and reply, then check read receipts, search, edit and delete on your own message.
2. Tap the header. **Admin** appears beside Zainab in Participants. Hamed belongs to the project but starts outside this group. Rename the group, add Hamed, refresh his inbox and check earlier messages. Remove him and verify access is lost. Transfer admin to Noora last and check the controls switch accounts.
3. Test **Compose → New group** as Zainab. Expect Jude, Noora, Pearl Systems and the cohort coordinator. Create a group with two invitees and check the creator badge. As Ali before placement, start a separate group with Noora and the coordinator. Compare with **New message → Noora**, which stays private.

<a id="a2"></a>
### A2 · Meeting management

**Zainab** · `dana` → `leena`, `jude` → `noora`

1. From the workspace or **Home → Meetings**, select a project, search for invitees, set a future date, location and agenda. Send and check the other account's response badge.
2. For a ready-made request, accept Dana's invitation as Leena. Check Upcoming on both sides. Open Jude's proposed time as Noora and respond. Compare the confirmed time with Jude's view.
3. In **Weekly traffic dashboard review**, compare Jude's pending, Zainab's accepted and Hamed's declined responses before changing them. Confirm one reply does not overwrite another. Try a Teams link only on a suitable test meeting.

<a id="a3"></a>
### A3 · Industry partner registration and approval

**Dana** · `pending-partner` → `coordinator` → `pending-partner`

1. Show Aisha's pending Reef Design request and check she cannot post. Update a pending contact field if needed.
2. As Ghassan open **Industry partners → Registration requests**, check the details, approve and sign back in as Aisha. Confirm posting access.
3. Reset before testing rejection with a reason. Check the rejected account cannot publish. For a new registration use synthetic contact details and the Auth emulator verification link.

## Account directory

**Check similar names** — `maryam` has finished her placement. `mariam` is unassigned. `noor` has an offer. `noora` is a supervisor. `fatima` is a student. `eng-fatima` is a partner.

### Staff and partners

| Name | Email | Starting point and checks |
| --- | --- | --- |
| Ghassan Alshajjar · coordinator | coordinator@ufuq.test | Home → Management for student, supervisor, partner, cohort and CLP directories. Assigned programme: ICT only. Test KPIs, the queue, pagination, cohort filters and notifications; other programmes’ cohorts and students must not appear. Open Cohort → Unassigned for Mariam or Overdue for Fatima. Meetings has a confirmed check-in with Jude and Noora. |
| Dr. Leena Abbas · supervisor | leena@ufuq.test | Review Dana and Sarah, respond to Dana’s meeting request, record Sarah’s attendance and review Fatima’s overdue checkpoint. Check Ahmed’s Bus journey planner workspace, the open campus blocker and edit About me. |
| Noora Qassim · supervisor | noora@ufuq.test | Check Profile → About me for her mobile and game development and tutoring bio. Students → Ali → Message before placement. Respond to Jude’s proposed time, record attendance for the past group meeting and compare Zainab’s and Jude’s progress in one workspace. |
| Dr. Sami Khalid · supervisor | sami@ufuq.test | Check Reema in Students and the empty project list. Ahmed’s project should only appear for Leena among supervisors. |
| Sara Hassan · Palm Digital Studio | sara.hr@ufuq.test | Already linked to Eng. Fatima. Verify all Palm postings and no other organisation’s postings in Test 38. |
| Maha Hassan · Palm Digital Studio | palm-contact@ufuq.test | Approved second contact with no initial assignments. Use for optional access and handover tests. |
| Eng. Fatima · Palm Digital Studio | eng-fatima@ufuq.test | Applicants → Ali for a shortlisted applicant and private note, Mariam for a new applicant, Noor for an outstanding offer. Test applicant CVs, the last vacancy, posting filters, organisation edits and shared files. |
| Hamed Sayed · Pearl Systems | hamed@ufuq.test | Edit the Traffic analysis toolkit draft. Review Ali’s Data visualisation application. Open the Network monitoring dashboard workspace, shared brief, direct chat with Zainab and confirmed handover meeting. |

### Students by journey stage

Use **Home → Open journey** for the planets and stage details. Open the corresponding project workspace for submissions, feedback, files, meetings and discussions. Reflection 1 requires supervisor and partner approval of the current proposal. Later stages depend on submission of the preceding stage.

| Student | Email | Stage and test |
| --- | --- | --- |
| Dana Redha | dana@ufuq.test | **1 · Launch** — Campus wayfinding app. Proposal awaiting Leena’s review, open workplace blocker, meeting request awaiting a response and a cancelled meeting. Check CLP version 2. |
| Zainab Mohamed | zainab@ufuq.test | **2 · Orbit** — Network monitoring dashboard. Approved proposal, Reflection 1 in progress. Check resolved blocker, Teams meeting, attendance evidence, unread mention, edited and deleted messages, direct and group chats. Her CV includes Python, SQL and Power BI. |
| Fatima Parker | fatima@ufuq.test | **3 · First Contact** — Accessibility audit. Overdue Reflection 2, high-urgency escalation with a PDF and private coordinator conversation. Respond to Leena’s invitation or propose a different time. |
| Jude Ali | jude@ufuq.test | **4 · Checkpoint** — Network monitoring dashboard. Reflection 3 needs revision. Check Reflection 2’s two versions, team conflict, past absence, pending group invitation and proposed reschedule. His submissions are separate from Zainab’s. |
| Sarah Ahmed | sarah@ufuq.test | **5 · Alignment** — Community services portal. Reflection 4 version 2 awaits review after a revision request. Check the declined meeting and past meeting awaiting attendance. |
| Hiba Hassan | hiba@ufuq.test | **6 · Final Orbit** — Air quality dashboard. Open Thesis & ES Reflection, check the required PDF and verify Landing is locked. |
| Omar Salem | omar@ufuq.test | **7 · Landing** — Library seat finder. Demo and Viva Voce is open. Check the approved thesis, the exempt Reflection 3 and its justification. |
| Maryam Ali | maryam@ufuq.test | **Completed** — Clinic waiting time analytics. Seven approvals, all eight skill categories with review evidence and all five automatic awards. |
| Yusuf Jamal | yusuf@ufuq.test | **Completed teammate** — Check his own seven approvals and awards. Compare the shared project with Maryam’s individual submission and feedback history. |
| Ahmed Hassan | ahmed@ufuq.test | **First launch after acceptance** — Bus journey planner. Complete placement onboarding and check the first open stages. Confirm Dr. Leena Abbas is both the academic supervisor and the project reviewer. Reset to repeat onboarding. |

### Students before placement

| Student | Email | Starting point and checks |
| --- | --- | --- |
| Noor Ahmed | noor@ufuq.test | My applications → offered checkout redesign, retail market research under review, rejected API application and declined financial reporting offer. Compare read and unread notifications. |
| Ali Khalid | ali@ufuq.test | No project. Chat privately with Noora. Check submitted Data visualisation, shortlisted iOS and withdrawn Solar applications. Explore → Saved opportunities, CV preview and applying to a new listing. |
| Mariam Yusuf | mariam@ufuq.test | Business placement has no eligible supervisor. Check the unassigned state, submitted retail research application, editable Sales forecasting draft and recommendations with consent off. Add a supervisor to Business to test assignment. |
| Reema Saleh | reema@ufuq.test | Creative Media → Semester 2. Review Figma and Illustrator CV content, shortlisted Museum brand identity, submitted Heritage documentary and design recommendations. |

### Accounts that need an action first

These have local Auth credentials but do not all start with workspace access. Test their initial state before granting access.

| Name | Email | What to test as Ghassan |
| --- | --- | --- |
| Laila Kareem | new-student@ufuq.test | Students → Bulk student onboarding → ICT → Semester 1. Paste her email twice, review duplicate handling, onboard and sign in as Laila. |
| Dr. Ahmed Anwar | new-supervisor@ufuq.test | Academic supervisors → Bulk supervisor onboarding. Select Business placement to introduce its first eligible supervisor, then refresh Cohort and check Mariam. |
| Amal Hasan | inactive-student@ufuq.test | Students → Inactive → Restore cohort access. Verify Semester 1 membership after refresh. |
| Dr. Rana Isa | inactive-supervisor@ufuq.test | Academic supervisors → Inactive. Restore cohort access and check eligibility for assignment. |
| Nasser Ali | inactive-partner@ufuq.test | Industry partners → Inactive. Restore Tide Consulting’s suspended account and retry sign-in. |
| Aisha Adel | pending-partner@ufuq.test | Industry partners → registration requests. Review the verified Reef Design request. Approve and sign in, or reject with a reason. Reset to test both outcomes. |

## Coverage limits

- **Feature 10** — Student and partner matching both need device verification. Without Apple Intelligence, expect profile-only results. Use a supported device with reachable, readable CVs to verify extracted listing requirements and quoted evidence.

- **Explore** has 15 published opportunities, 9 closed listings and Hamed’s draft. The exact eligibility values are **ICT**, **Engineering**, **Business**, **Logistics** and **Creative Media**. Each has three published listings. Try the programme filter alone, then combine it with location, deadline or search. All programmes clears the area filter.
- **CLP structure** has two published versions in Semester 1. Compare the original proposal with the added risk register in version 2. Existing projects retain their version. Engineering and Logistics start without templates. Previous semester is inactive.
- **Local files** include selectable-text CVs, submission PDFs, encrypted shared briefs and encrypted blocker evidence. Local Auth, Firestore and Storage use ports 9099, 8080 and 9199. A loopback server on port 9376 serves only generated demo assets. Use the updated Debug build on the same Mac. Sample GitHub and LinkedIn links are illustrative.
- **AI** runs on a supported device with Apple Intelligence available. The simulator can show profile-based recommendations even when AI evidence is unavailable. The seed does not precompute AI results or provide remote access to the Mac’s file server.
- **External services** remain external. Newly uploaded files or photos can reach Cloudinary and survive resets. Use synthetic files only. The Teams demo has no live call link. No real password emails are delivered by the Auth emulator.
- **Partner approvals** — As Leena, approve Dana’s proposal. Check that Dana’s Reflection 1 stays locked until Eng. Fatima approves that same proposal. For final sign-off, submit Omar’s Demo PDF and check that Eng. Fatima cannot sign until Leena approves it. Verify the project stays active until Eng. Fatima signs, then refresh and check completion. Maryam and Yusuf already have both decisions.

## Troubleshooting

- **Client offline** — Check that the terminal still shows **Local demo ready** and the emulator argument was enabled at launch.
- **Busy port** — Stop the previous demo before restarting. Do not run two copies against the same ports.
- **Old data** — Sign out, stop the app and relaunch from Xcode after reset. Reinstall only on a dedicated test simulator if needed.
- **Missing PDF** — Keep the terminal open, use the updated app and check port 9376. The synthetic files disappear when the demo stops.

The [seed script](../tools/local-demo.mjs) checks the local emulator addresses, rejects populated Auth or Firestore instances and uses create-only writes. Startup verifies the 28 Auth sign-ins, expected allowed and denied reads, stage links, document downloads and filter coverage. These checks do not exercise every screen or button.
