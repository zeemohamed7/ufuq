# Active Project Workspace

Owner: Zainab. Branch: `feature/active-project-workspace`.

## Database-only app — 2 December 2026

The app requires sign-in. There is no demo entry or role bypass. Projects are queried from Firestore by the signed-in UID in the selected role’s participant array. Milestones are queried by project ID and, for students, student ID. Reads use the server and validate document IDs against model IDs. Empty results, loading, malformed records and permission failures are shown explicitly; no sample fallback is used.

The workspace retains the user’s screenshot direction: planetary artwork, milestone card and action grid. Artwork is decorative, not a progress indicator. Titles, milestone instructions, dates, status, evidence requirements and Moodle URLs come from database records. No invented team names, feedback, activity or approval counts are shown.

The current stage appears beneath the project header when an assigned milestone is available. The full stage card shows its status, due date, instructions and required evidence, with an action to open the existing stage details.

## Project discussion

Students open **Journey → Quick Actions → Project discussion**, supervisors open the discussion from a project or student progress, and assigned industry partners open **Overview → Project workspaces → project → Quick Actions → Project discussion**. All three roles share the same conversation, including messages sent before a partner joined. The screen identifies the audience; private blocker reports remain separate. Only current, active assigned participants can read history; completed or cancelled projects are read-only. Partner messages are labelled “Industry partner”. Publish the matching Firestore rules before hosted testing.

To check, send messages in both directions using assigned student, supervisor and partner accounts, including an earlier message. Confirm an unrelated or suspended partner cannot access the discussion, then check that a completed project allows reading but not sending.

## Project blockers

Students open **Journey → Report blocker** to select a category and urgency, describe a problem and see their own reports. Reports are separate from the shared discussion. If a project is awaiting assignment, the next assigned supervisor can see the report when they join.

Supervisors open **Home → Reviews & follow-ups → Reported blockers** to review reports across their assigned projects, **Students → Student progress → Project blockers** for one student, or **Blockers** in a project workspace for the whole project. Open reports appear in urgency order (high, medium, low, unspecified), then by newest date. Older reports without a classification show “Not specified”; resolved reports follow open reports. They open a report and can add an optional note before confirming **Mark resolved**. The student can open the resolved report to read the note. The supervisor's message shortcut opens the shared project discussion and never copies the report or note into chat. Pull to refresh for changes. Publish the matching Firestore rules before hosted testing.

## Project meetings

Students open **Journey → Next meeting** or **Home → View meetings**; supervisors open **Home → Project management → Meetings** or **Home → Check-ins**; industry partners open **Overview → Meetings** or a project's Meetings screen. Select **Request a meeting**, choose up to 10 assigned participants, and enter a future time, location and agenda. A single available project is shown without a selector; when multiple projects are available, choose one.

Each invitee accepts or declines, including when a supervisor invites one student; these new requests are not automatically scheduled. The organiser can cancel the meeting and can propose another future time once all invitees have accepted. Everyone must reconfirm before the new time takes effect; a decline keeps the original time. The organiser is prompted to include an existing Teams link when requesting the meeting or add one later; accepted invitees can also add it. Ufuq does not generate links, send calendar invitations or reserve time slots.

Meeting invitations, responses, cancellation, rescheduling and Teams-link changes create in-app notifications. Open a notification to return to the project's Meetings screen; the **Meetings** notification preference controls visibility. Pull to refresh. The Journey row and supervisor Check-ins count include team meetings as well as existing student–supervisor meetings.

Previously created student–supervisor requests and directly scheduled meetings remain available with their existing response, cancellation and rescheduling behaviour. Existing and new meetings are grouped by response needed, waiting for responses, upcoming and history. Cards identify whether an invitation or proposed new time needs attention. History includes passed or expired meetings, cancellations, declined invitations, meetings where all invitees declined, and inactive projects; future confirmed meetings remain under Upcoming. Older team meetings with more than 10 invitees remain viewable and answerable, but cancellation, Teams-link updates and rescheduling are blocked so the app never silently skips notifications. Publish the matching Firestore rules before hosted testing. Check both existing and new meetings, single and multiple invitees, the 10-invitee boundary, independent responses, notification routing/preferences, rescheduling, Teams links, cancellation and denial after removing an assignment.

## Blocker escalation

Students can escalate their own open report; assigned supervisors can escalate any open report. Choose **Escalate to coordinator** in its details and confirm. The report remains open, and its escalation time and actor are recorded. Under **Home → Management → Escalated blockers**, authorised coordinators see individual reports across their cohorts and open a report directly. Reports from closed projects are read-only. Coordinators can resolve an escalated report on an active project with an optional note. The student and assigned supervisors continue to see the report and resolution. A coordinator cannot browse non-escalated reports or projects outside their cohort access. Refresh the queue to see new escalations; escalation does not send a separate notification.

From an escalated report, a coordinator can start a private conversation with its student. The student opens **Private messages** from the report or its notification and can reply. Only that student and the coordinator who started the conversation can read its messages; each new message produces an in-app notification controlled by the supervisor-feedback preference. Active account, assignment and cohort access are rechecked. Publish the matching Firestore rules before hosted use.

Report details use a shared student identity and status card for all three roles. Open escalations show Escalated as their primary status; resolved reports show Resolved. The optional resolution note and role-appropriate escalation, resolution and message actions remain available.

To check, escalate one report as a student and another as a supervisor. Verify each appears with the student name in the authorised coordinator's queue, including reports on closed projects, and that an out-of-scope coordinator cannot read or resolve them. Exchange messages in both directions and open their notifications; confirm another coordinator, the supervisor and other students cannot read the conversation. Check revoked access, closed-project read-only behaviour, and that resolving as coordinator is visible to the student. Confirm the assigned supervisor can still resolve an open report directly.

## Coordinator Home

**Management → Cohorts** provides an authorized cohort directory, creation and scoped details. Coordinators can edit names and academic years or confirm activation and deactivation; the programme cannot be changed and records are retained. The details link to cohort-scoped onboarding, progress and CLP structure. The existing Cohort tab remains the monitoring view. Onboarding requires an active cohort and programme. The directory's pagination limits displayed rows, not Firestore reads. Existing datasets require the [reservation backfill](FIREBASE_SETUP.md#backfill-cohort-name-reservations) before cohort creation or editing.

The Students and Supervisors cards count distinct active directory accounts with active cohort membership across the coordinator's authorized cohorts. Both cards and Management open the same directories, initially scoped to all programmes and cohorts; the cards select Active and the management links select All. The status filter can be changed in either case. An account is active if its account projection and cohort membership are active in at least one selected cohort. A person appears once, with access controls for every matching cohort in their details. Projects counts active projects in the same authorized scope and opens the active projects list.

The Partners KPI and **Management → Industry partners** open the same screen. The KPI selects Active; management selects All. Use the status menu to switch between All, Active and Inactive. The directory includes inactive accounts and existing accounts without registration records. Account details link to approved registration details when available. Pending requests and Rejected use the existing registration review flow; partners add themselves through registration and coordinator approval. The Industry partners management row shows the pending request count when available. Registration notifications open the same screen with Pending requests selected. Search covers each complete loaded list.

From partner details, an active coordinator can revoke or restore account access for partner-only accounts. This suspends or restores the entire account, not one cohort, and preserves projects, postings and history. Restoring access can reactivate existing assignments and postings. Multi-role and pending accounts cannot be changed through this control. Each change writes an immutable audit record. Publish the matching rules before using this feature; verify access changes in live multi-account testing.

The action queue shows open escalated blockers and active projects without an academic supervisor, with filters for each. Blocker summaries show the project, reporter, escalator if different, and date; details open in the existing report screen. Assignment summaries show students and project creation date, with the existing supervisor assignment action. Escalated blockers are also available under Management, with a nonzero count when available.

Onboarding, supervisor assignment and cohort access changes made in the app refresh Home. Pull to refresh for changes made elsewhere. If a count cannot be verified, it is shown as unavailable rather than a partial total.

The assignment sheet shows the project, its students and cohort name, followed by eligible supervisors and their existing observed active-project workloads. The cohort name is read independently; if unavailable, assignment eligibility can still load and the missing name is indicated.

## Supervisor Home

The Assigned, Review, Follow-up and Check-ins KPI cards open Students, the filtered review queue, the filtered follow-up queue and meetings respectively. Project management links to existing project workspaces and meetings. Reviews & follow-ups opens submission reviews, reported blockers across assigned projects, and overdue checkpoints. The overdue filter uses the existing queue classification: past-due in-progress or upcoming checkpoints, excluding checkpoints already awaiting review or revision. Badges show pending meetings (including those waiting for others), submissions awaiting review, open blocker reports, and overdue checkpoints when complete counts are available. Pull to refresh for changes made elsewhere.

## List pagination

Coordinator and supervisor Home show up to three priority actions; **View all** in the queue header opens the complete filtered queue with the same actions. Academic and partner account directories, reviews and meetings initially show five records; meetings share this limit across their existing sections in priority order. Cohort students, supervisor-assignment projects, project workspaces, applicants, partner registrations, assigned students and blocker queues initially show 10. **Show more** reveals the next batch, and changing a search or filter resets the batch.

These lists currently fetch their complete authorized datasets and paginate their display, so searches, merged ordering and dashboard counts still cover all loaded records. Display pagination does not reduce Firestore reads or memory use. Cursor-based loading for these lists needs a compatible global ordering and search/count strategy across cohort or project queries; existing notification and chat pagination is unchanged.

## Shared files

Students open **Journey → Quick Actions → Shared files**. Supervisors open a student under **Students** and select **Shared files**, or open a project workspace. Industry partners open **Overview → Project workspaces → project → Quick Actions → Shared files**.

The screen only displays shared PDFs; it does not display or create a project brief. Pull to refresh.

Use the existing Cloudinary raw upload preset configured by `CloudinaryProposalUploadPreset` in `Ufuq/CVServiceConfig.plist` (default `ufuq_launch_unsigned`). It must allow JSON and client-supplied public IDs under `project-files/` as well as `launch-proposals/`. Publish the matching Firestore rules before testing shared files against hosted Firebase.

### Manual checks

1. As the assigned partner, upload a readable PDF up to 7 MiB. Check its filename, uploader, date and size.
2. As an enrolled student, refresh, preview the PDF and save a copy to Files. Upload a second PDF. Confirm that only your own file has a removal control.
3. As an assigned supervisor, open the same file and add another PDF. Check that each uploader can only remove their own file. Cancel once, then confirm removal and refresh as the student.
4. Check a revoked account, an oversized PDF, an offline upload and an empty project. Academic submissions stay separate.

## Backend prerequisite

Deploy the updated Firestore rules before testing on hosted Firebase. The student filter uses the default single-field index. The active-partner directory also requires the `users` roles/status composite index. No Cloud Functions or data migration are required for these flows. Activity history still needs backend support.

## Validation

Ufuq Debug build passed for iPhone 17 Pro / iOS 26.5. `git diff --check` passed. Simulator interaction checks were not completed in this pass. Live data and deployed-rule behavior require testing against the configured Firebase project; no records are seeded by this feature.
