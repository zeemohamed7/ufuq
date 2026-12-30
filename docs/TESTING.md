# Ufuq team testing plan

Section 05 · Group 01 · Use with the [seed setup and demo routes](SEEDING.md#start-or-reset).

**Start here.** Find your name, run your assigned cases, then complete your integration checks. These are proposed test responsibilities for rehearsal. The developer and tester assignments follow the final feature list. A box means **to test**. Only tick it after checking the result.

All logins below use `@ufuq.test` and the local password `123456`. For example, `noora` means `noora@ufuq.test`. Use **Ufuq Local** in Debug. Use synthetic files. Run each person's cases from a fresh seed when possible. Two simulators on one Mac share changes.

## Who tests what

| Tester | Feature cases | Appearance and device | Integration focus |
| --- | --- | --- | --- |
| Sara Alsobah | 02a, 04 | Light · compact iPhone | Form validation for applications and offers, discovery, keyboard |
| Zainab Mohamed | 02b, 06, 08 | Light · standard iPhone | Form validation for submissions and CLP, notifications, role boundaries |
| Dana Alajmi | 05, 09, 11 | Light · large iPhone with larger text | Navigation, onboarding permissions, workspace and Horizon |
| Shahad Mohammed | 03, 07 | Dark · compact iPhone | Small-screen layout, publishing and supervision |
| Widad Mohammed | 01, 10 | Dark · standard iPhone and supported AI device if available | Profile and AI evidence, settings and accessibility |

**Sign-off rule** — Demonstrate the expected result and a failure or blocked path. A working seed record alone is insufficient. If a device, service or build is missing, record **Blocked** with the reason. Save before/after screenshots and the build commit for any failure.

## Feature tests

### Sara · Light

- [ ] **[02a Discovery](SEEDING.md#f02)** — As Ali, check 15 published listings before edits. Each of the five programme areas returns three. Combine ICT with a title search, then a conflicting location. Clear filters to recover the results. Verify closed listings and Hamed's draft stay out of Explore.
- [ ] **[04 Applications](SEEDING.md#f04)** — Resume Mariam's Sales forecasting draft. Leave required fields or consent blank. Submission must stay blocked. Correct them and submit once. Reopen as Eng. Fatima and verify a single matching applicant. Check the submitted CV and private note visibility with Ali.
- [ ] **04 Decisions** — As Eng. Fatima, try an invalid offer deadline, then offer Ali the single iOS seat. As Ali, check the terms and accept. Confirm placement access. As Noor, decline the checkout offer and confirm no new placement. Verify another partner cannot see Palm's applicant notes.
- [ ] **Keyboard** — With the software keyboard open, edit the last application field and offer terms. Scroll to the error, dismiss, correct and submit. Check saved draft text after returning.

### Zainab · Light

- [ ] **[02b Bookmarks and alerts](SEEDING.md#f02)** — As Ali, add and remove a bookmark and check Saved after relaunch. Open Noor's unread offer from the bell, verify the correct record and badge change. Check a read alert stays read. Repeat deep links with Leena, Ghassan and Hamed. Test notification preferences.
- [ ] **[06 Deliverables](SEEDING.md#f06)** — Start with Reflection 2 locked for Zainab. Try missing evidence where required and an unsupported file. Submit a valid Reflection 1. Confirm the next stage unlocks and the supervisor sees one submission. Check Jude's version history and Omar's exemption. Track proposal approval, acceptance form and final partner sign-off separately if the build provides them.
- [ ] **[08 Monitoring and CLP](SEEDING.md#f08)** — Filter overdue students. Inspect Fatima's attachment, reply privately, resolve and verify both accounts. In a fresh CLP draft try blank titles and invalid dates where applicable. Edit, reorder, remove and preview allowed stages. Publish, reopen and confirm existing project versions stay unchanged.
- [ ] **Keyboard** — Edit the final stage instructions and a long private reply. Confirm the cursor, error and save/send controls remain reachable. Cancel and reopen to check unsaved changes.

### Dana · Light

- [ ] **[05 Workspace](SEEDING.md#f05)** — Compare Zainab and Jude on the same team. Confirm shared files and discussion, different progress and private blocker visibility. Open every quick action and return to the same project. Check Hamed cannot approve academic evidence.
- [ ] **[09 Horizon](SEEDING.md#f09)** — Check Maryam's eight verified skills, five awards and evidence links. Record Sarah's attendance as Leena. With demonstrated skills off, check no skill is verified by attendance alone. Reset and repeat with one selected skill. Check evidence appears under the correct student only.
- [ ] **[11 Accounts and cohorts](SEEDING.md#f11)** — Test a duplicate email, an unknown address, a successful grant, automatic assignment and the unassigned Business case. Revoke and restore a test account. Confirm access after signing back in. Confirm Leena can open Ahmed’s Bus journey planner and its milestones, Sami cannot, and no supervisor assignment is pending.
- [ ] **Keyboard** — Paste multiple addresses into onboarding with larger text enabled. Scroll to the last address, edit it, dismiss and review. Confirm the counts and button remain readable.

#### Dana · completed automated checks (30 December 2026)

Validated merged commit [07e52ee](https://github.com/zeemohamed7/ufuq/commit/07e52ee): **242 backend tests**, **137 model tests** (12 XCTest + 125 Swift Testing), **110 contrast checks** and the **Ufuq iPhone 17 Pro Max / iOS 26.5 simulator build** passed. `git diff --check` passed. Backend tests used disposable emulators on ports 8189/9198, without resetting the running demo data. Rules were tested locally, not deployed.

Reproduce: `swift test`; `python3 tools/check-appearance-contrast.py`; run every `Tests/FirebaseRules/*.test.mjs` with `node --test --test-concurrency=1` inside Firestore/Storage `emulators:exec`; build the Ufuq scheme for an available iOS simulator. See the bottom table for the distinction between passing automated checks and outstanding manual acceptance.

- [x] **05 Workspace — automated permissions and model regression:** shared project messaging/files access, student-private blockers, assignment revocation and academic review restrictions. Simulator navigation and cross-device refresh acceptance remain in the unchecked case above.
- [x] **09 Horizon — automated evidence regression:** attendance alone verifies no skills; only explicitly selected skills recorded by an authorised supervisor count. Submission verification and revision rules also passed. Maryam’s seeded totals/evidence navigation and Sarah’s complete two-account attendance flow remain in the unchecked case above.

### Shahad · Dark

- [x] **[03 Posting](SEEDING.md#f03)** — Preview Hamed's draft. Verify an invalid capacity or deadline cannot publish. Publish and edit with valid data, confirm Explore updates, then close. Check a supervisor cannot publish. To check closure alerts use Data visualisation internship and Ali on a fresh seed.
- [x] **[07 Supervision](SEEDING.md#f07)** — Check overdue and revision states. Attempt a revision without feedback, add feedback and send. Confirm Sarah can see it and resubmit. Test Dana's blocker escalation. Confirm an unrelated supervisor cannot open the case.
- [ ] **Keyboard** — Edit long posting requirements and revision feedback on the smallest available simulator. Keep the keyboard open while scrolling to the last line and switching fields. Check submit, cancel and back remain reachable.

### Widad · Dark

- [x] **[01 Profile and CV](SEEDING.md#f01)** — Check Reema's saved profile, portfolio links and CV preview. Test a malformed link, a cancelled edit and a valid change. Check persistence after sign-in. Replace the CV only after testing recommendations.
- [ ] **[10 AI recommendations](SEEDING.md#f10)** — Compare Reema's consent-on matches with Mariam's consent-off state. Check fallback messaging when AI is unavailable. On a supported device compare quoted evidence word for word with a reachable synthetic CV. Record partner ranking as a separate check. Do not pass either AI check using profile scores alone. *(Partially tested on 30 Dec 2026; failed and blocked scenarios remain.)*
- [x] **Keyboard** — Edit a multiline bio and a URL. Move focus between fields, dismiss and reopen the keyboard, then save. Check long URLs and validation feedback at larger text sizes. *(Tested on 30 Dec 2026, with dismissal failure recorded.)*

## Extra workflows and shared access

These pairings cover integration. They do not change the feature-list assignments.

| Done | Lead and partner | Handoff and expected result |
| --- | --- | --- |
| [x] | Dana + Widad · Shared access | Try a wrong password, retry correctly, request a reset and check the local Auth output. Switch between all four roles. Previous data and restricted actions must disappear. |
| [ ] | Shahad + Sara · [A1 Messaging](SEEDING.md#a1) | As Zainab, confirm the Admin label under Traffic analysis. Test a mention, read receipt, edit and delete. Add Hamed, remove him, then transfer to Noora. Verify Hamed loses access and only Noora has admin controls. |
| [ ] | Shahad + Sara · A1 Admin by role | Use the [five seeded groups](SEEDING.md#a1). Compare Zainab’s permissions in Traffic analysis and Reflection clinic. Check Noora, Hamed and Ghassan each control their own project group. In Placement advice, only Ali can rename and nobody can change the roster. |
| [ ] | Shahad + Sara · A1 Scope | Before accepting a placement, Ali should see Noora and the cohort coordinator only. Create that group and exchange messages with both. Verify Ali's private Noora chat stays separate. As Zainab, verify Jude, Noora, Pearl Systems and the coordinator are eligible and Dana is absent. Switching projects must clear selections. |
| [ ] | Widad + Dana · [A2 Meetings](SEEDING.md#a2) | Check Leena's response badge, accept Dana's request and compare both calendars. Have Noora respond to Jude's proposed time. Verify individual replies and separately displayed cards. Test date and time pickers, participant search and the agenda with the keyboard open. |
| [ ] | Zainab + Shahad · [A3 Partner registration](SEEDING.md#a3) | As Aisha, verify pending status blocks posting. As Ghassan, approve and confirm posting access. Reset and reject with a reason. Check Aisha still cannot post. |

## Integration board checklist

| Task | Owner | Evidence to collect |
| --- | --- | --- |
| Test all user role permissions | Dana + Zainab | Student, supervisor, partner and coordinator each perform an allowed action and fail to access a restricted one. Include the account switch. |
| Test all navigation flows | Dana coordinates, everyone runs their routes | Open every assigned route from Home or a tab, then try the related alert where available. Check Back, Done, Cancel, sheet dismissal and return to the original tab. |
| Test form validation | Sara + Zainab | Capture invalid and corrected states, retained input, disabled duplicate submission and success after retry. |
| Test mobile responsiveness | Shahad + Dana | Compare compact and large screens with long names, large text, safe areas, sheets, scrolling and visible controls. |
| Test end-to-end user workflows | All five | Run the handoffs below and capture both sides of each change. |
| Check app in light mode | Sara, Zainab and Dana | Check glass cards, borders, placeholders, selected filters, badges, disabled buttons, errors and success feedback on each assigned route. |
| Keyboard testing | All five | Complete the keyboard case under your name with the on-screen keyboard visible. In Simulator use **I/O → Keyboard → Toggle Software Keyboard** if needed. Repeat with hardware input where available. |
| README | Widad, cross-checked by Sara | Follow [README](../README.md) and [local setup](SEEDING.md#start-or-reset) from a clean checkout. Check commands, plist location, links, current limitations and all four sign-ins. Report any missing step. |

### Rehearse these handoffs

1. **Recruitment** — Hamed publishes → Ali finds and applies → Hamed reviews and offers → Ali accepts → check the workspace. Use the existing iOS shortlist with Eng. Fatima if time is short.
2. **Evidence** — Student submits → assigned supervisor requests changes → student resubmits → supervisor approves with a selected skill → student checks feedback and Horizon.
3. **Support** — Dana reports → Leena escalates → Ghassan replies and resolves → Dana checks the private outcome. Use Fatima's existing escalation to start halfway.
4. **Access** — Ghassan enrols Laila → Laila checks supervision → Ghassan revokes access → Laila retries → Ghassan restores and Laila signs back in.

### Copy one row per result

| Case | Tester | Commit, device, iOS, mode | Accounts and steps | Expected | Actual | Pass / Fail / Blocked | Screenshot or issue | Retest |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
|03 Posting|Shahad Mohammed|6894c83, iPhone 17e, iOS 27.0, Dark|`hamed`, `ali`, `leena`: preview draft, past deadline check, draft privacy, publish/close, closure alert, Leena tabs.|Invalid blocked; draft hidden; published in Explore; close alerts Ali & keeps `Submitted`; Leena blocked.|Worked as expected (note: published `Edit` disabled; closed card shows `Opportunity unavailable`).|Pass|UX note (`Opportunity unavailable` / `Edit` disabled)| |
|07 Supervision|Shahad Mohammed|6894c83, iPhone 17e, iOS 27.0, Dark|`leena`, `coordinator`, `sami`, `sarah`: Fatima overdue check, Sarah empty/valid revision & v3 resubmit, Dana escalate, Sami access.|Overdue matches; empty blocked; v3 arrives; Ghassan sees escalation; Sami has no access.|Worked as expected.|Pass|None| |
|Keyboard|Shahad Mohammed|6894c83, iPhone 17e, iOS 27.0, Dark|`hamed`, `leena`: multiline edit, scroll to last line, switch fields with keyboard open on `Eligibility` and `Supervisor feedback`.|Submit, cancel, and back remain reachable.|Feedback passed. Posting kept submit/save visible, but top `✕` (Close) scrolled off-screen.|Fail (Posting `✕`) / Pass (Feedback)|<img width="389" height="753" alt="Screenshot 2026-12-30 at 3 24 48 AM" src="https://github.com/user-attachments/assets/5a6c0bde-5abd-4779-9366-bf13531a51ca" />| |
|01 Profile and CV|Widad Mohammed|6894c83, iPhone 18 Pro & iPhone 18 Pro Max, iOS 27.2, Dark|`reema`: check profile display, portfolio links, invalid URL validation, cancelled edit, valid edits, persistence after sign-in, unsupported `Invalid_CV.txt` filtering, `Reema_Test_CV.pdf` replacement and preview (30 Dec 2026).|Profile and links display; invalid URL rejected; cancelled edit discarded; valid edits persist after re-sign-in; `.txt` filtered out; PDF replaces and previews.|All checks worked as expected.|Pass|Local screenshots `` & ``| |
|01 CV configuration|Widad Mohammed|6894c83, iPhone 18 Pro, iOS 27.2, Dark|`reema`: open seeded CV preview before and after copying `CVServiceConfig.example.plist` to local gitignored `CVServiceConfig.plist` (30 Dec 2026).|Seeded CV previews locally from `127.0.0.1:9376` without Cloudinary error.|Initial preview failed with `CVServiceConfig.plist` error (`FirebaseCVService.download` calls `configuration()` before `DemoAsset.source(for:)`). Passed after adding local `CVServiceConfig.plist` and rebuilding.|Pass after retest|Local screenshots `` & `6.17–6.24 AM.png` (UX/setup note for `FirebaseCVService`)|Pass (30 Dec 2026 after local `CVServiceConfig.plist` setup)|
|10 Profile recommendations and consent|Widad Mohammed|6894c83, iPhone 18 Pro, iOS 27.2, Dark|`reema`, `mariam`: compare Reema's consent-on recommendations and scoring explanations with Mariam's consent-off state (30 Dec 2026).|Consent-on shows ranked matches and scoring breakdown; consent-off shows `"Recommendations are off"` prompt.|Worked as expected.|Pass|Local screenshots ``| |
|10 AI CV evidence|Widad Mohammed|6894c83, iPhone 18 Pro, iOS 27.2, Dark|`reema`: compare quoted CV evidence in Orbit Radar with seeded CV text (30 Dec 2026).|On a supported Apple Intelligence device, quoted CV lines match the reachable synthetic CV word for word.|Matching quotations observed on iPhone 18 Pro simulator, but supported physical-device verification remains outstanding per test plan.|Blocked|Local screenshots `` (physical AI device required)|Pending supported physical device|
|10 AI fallback|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`reema`: open Explore → Orbit Radar on iPhone 18 Pro Max simulator where FoundationModels inference fails (30 Dec 2026).|When AI inference is unavailable, Advisor displays `"Profile-based matches only"` and falls back cleanly to profile-based ranking.|`ModelManagerServices.InferenceError` 2009 (`Simulator is not supported`). Score dropped from 18 to 12 and CV evidence disappeared, but `RecommendationsViewModel.analyseCV` swallowed `try?` errors and still set `aiStatus = .done` (`"Matched using your profile and CV"`).|Fail|Issue in `RecommendationsViewModel.swift` (`try?` swallows extraction failure; simulator log `06:55:13`)|Pending retest|
|10 Partner ranking|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`eng-fatima`: inspect applicant management for partner-side AI applicant ranking scores and explanations (30 Dec 2026).|Partner ranking scores and explanations are visible if present in the build.|Applicant management works, but partner ranking scores and explanations are not implemented in this build.|Blocked|Coverage limit confirmed in `docs/SEEDING.md` (no partner-side ranking in build)|Pending build with partner ranking|
|Keyboard (editing and reopening)|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`reema`: Edit Profile with software keyboard open — edit URL and multiline biography, switch focus between fields, reopen keyboard, and save (30 Dec 2026).|Fields remain editable when switching focus, reopening keyboard, and saving.|Worked as expected.|Pass|Local screenshots ``| |
|Keyboard (dismissal)|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`reema`: Edit Profile — attempt to dismiss the software keyboard normally after editing bio/URL (30 Dec 2026).|Software keyboard can be dismissed normally via scroll/tap or Done action.|Keyboard cannot be dismissed normally on Edit Profile.|Fail|Local screenshots ``|Pending retest|
|Accessibility (larger text)|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`reema`: enable larger Dynamic Type text sizes on Edit Profile — check text wrapping, scrolling, long URL editing, validation messages, and Save button visibility (30 Dec 2026).|Text wraps cleanly, form scrolls, validation feedback and Save button remain visible and reachable.|Worked as expected.|Pass|Local screenshots ``| |
|Shared access|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`reema`: attempt wrong password, retry with `123456`, tap Forgot password?, and check local Auth emulator output (30 Dec 2026).|Wrong password rejected with friendly error; valid retry signs in; reset confirmation shown and local Auth emulator logs reset link.|Worked as expected; local Auth emulator (`127.0.0.1:9099`) generated reset link for `reema@ufuq.test`.|Pass|Local screenshots ``| |
|Shared access (role switching)|Widad Mohammed|6894c83, iPhone 18 Pro Max, iOS 27.2, Dark|`reema` → `leena` → `eng-fatima` → `coordinator` → `reema`: sign out and switch across all four roles (30 Dec 2026).|Each role loads its own dashboard and role-specific navigation with previous user data cleared.|Correct dashboards and role-specific navigation displayed for all four roles. Backend permission enforcement was not independently tested.|Pass|Local screenshots ``| |

|05 Workspace — permission regression|Dana Alajmi|[07e52ee](https://github.com/zeemohamed7/ufuq/commit/07e52ee), isolated Firestore/Storage emulators, 30 Dec 2026; UI mode N/A|Synthetic team accounts: read shared discussion/files, attempt another student's private blockers, revoke membership, attempt academic review as partner.|Shared resources accessible to assigned team; private blockers and academic approval restricted.|Automated rules suite passed; includes project messaging/files, private reports and supervisor review authorisation. These are fixture equivalents, not a manual Zainab/Jude/Hamed run.|Pass (automated)|Tests/FirebaseRules/project-messaging.test.mjs; supervisor-reviews.test.mjs|Passed on merged branch|
|05 Workspace — shared-files refresh fix|Dana Alajmi|[d28f6c3](https://github.com/zeemohamed7/ufuq/commit/d28f6c3), iPhone 17 Pro Max simulator build, iOS 26.5|Earlier two-device session showed a newly uploaded PDF only after dashboard refresh. Added a view-owned server listener and refreshable paging.|Open shared-files view updates without refreshing dashboard.|Implementation fixed and simulator build passed; upload/delete propagation on both rebuilt simulators still needs manual retest.|Pass (build); manual retest pending|ProjectFilesView.swift; FirebaseProjectFileService.swift|Pending two-device UI retest|
|05 Workspace — navigation acceptance|Dana Alajmi|07e52ee; manual simulator run outstanding|Zainab/Jude: compare individual progress; open every quick action and return to original project.|Student-specific progress retained; all routes return to the same project.|Full route-by-route acceptance was not rerun in this logging session.|Blocked (not executed)|No new screenshots collected|Pending manual run|
|09 Horizon — attendance evidence regression|Dana Alajmi|[07e52ee](https://github.com/zeemohamed7/ufuq/commit/07e52ee), Swift model tests and isolated rules emulators, 30 Dec 2026; UI mode N/A|Reset model fixtures between no attendance, attended/no selected skills, absent/selected skills, unauthorised recorder, and attended/explicitly selected skills; check individual and team meetings.|Attendance alone creates no verified skill; only authorised explicit selections count for the matching student.|onlyExplicitMeetingSkillsCountForAnAttendingStudent and onlySupervisorSelectionsVerifySubmissionSkillsEvenAfterRevisions passed with the full model suite; backend permission regression passed.|Pass (automated)|Tests/UfuqModelsTests/CompetencyProgressTests.swift|Passed on merged branch|
|09 Horizon — simulator backend mismatch|Dana Alajmi|iPhone 17 Pro and Pro Max, iOS 26.5; local emulator connection check|Sarah/Leena investigation: supervisor launched without emulator flag while student used local emulator. Relaunched supervisor with --use-firebase-emulators.|Both apps use the same backend before comparing attendance evidence.|Configuration problem fixed: both process arguments and localhost Firestore connections verified. No live records copied; local attendance initially had an empty verifiedSkills array.|Pass (connection check); evidence UI retest pending|Launch arguments and localhost:8080 connection inspection|Repeat Sarah attendance locally, then refresh Horizon|
|09 Horizon — skill-picker crash fix|Dana Alajmi|[1c58ff2](https://github.com/zeemohamed7/ufuq/commit/1c58ff2), iPhone simulator, iOS 26.5|Attendance skill picker: investigate EXC_BREAKPOINT when optional selection changes.|Turning demonstrated skills off safely removes the picker.|Debugger identified BindingOperations.ForceUnwrapping; replaced optional forced binding with a guarded binding. Simulator build passed; interactive retest was blocked by sign-in failure.|Pass (build); runtime retest pending|SupervisorSkillSelection.swift; observed debugger stack|Pending No/Yes toggle retest after sign-in|
|09 Horizon — seeded awards and evidence navigation|Dana Alajmi|07e52ee; manual simulator run outstanding|Maryam: verify eight skills, five awards and evidence links. Sarah/Leena: save with skills off, reset, select Communication, then compare another student's evidence.|Correct totals, working evidence links and evidence under the correct student only.|Seed catalogue documents Maryam's eight skills/five awards; complete seeded UI workflow was not rerun. Automated checks above do not replace this acceptance case.|Blocked (not executed)|docs/SEEDING.md#f09|Pending manual run|
