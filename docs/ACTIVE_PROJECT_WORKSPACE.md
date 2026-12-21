# Active Project Workspace

Owner: Zainab. Branch: `feature/active-project-workspace`.

## Database-only app — 2 December 2026

The app requires sign-in. There is no demo entry or role bypass. Projects are queried from Firestore by the signed-in UID in the selected role’s participant array. Milestones are queried by project ID and, for students, student ID. Reads use the server and validate document IDs against model IDs. Empty results, loading, malformed records and permission failures are shown explicitly; no sample fallback is used.

The workspace retains the user’s screenshot direction: planetary artwork, milestone card and action grid. Artwork is decorative, not a progress indicator. Titles, milestone instructions, dates, status, evidence requirements and Moodle URLs come from database records. No invented team names, feedback, activity or approval counts are shown.

The current stage appears beneath the project header when an assigned milestone is available. The full stage card shows its status, due date, instructions and required evidence, with an action to open the existing stage details.

## Project discussion

Students open **Journey → Project discussion**, supervisors open the discussion from a project or student progress, and assigned industry partners open **Overview → Project workspaces → project → Quick Actions → Project discussion**. All three roles share the same conversation, including messages sent before a partner joined. The screen identifies the audience; private blocker reports remain separate. Only current, active assigned participants can read history; completed or cancelled projects are read-only. Partner messages are labelled “Industry partner”. Publish the matching Firestore rules before hosted testing.

To check, send messages in both directions using assigned student, supervisor and partner accounts, including an earlier message. Confirm an unrelated or suspended partner cannot access the discussion, then check that a completed project allows reading but not sending.

## Project blockers

Students open **Journey → Report blocker** to select a category and urgency, describe a problem and see their own reports. Reports are separate from the shared discussion. If a project is awaiting assignment, the next assigned supervisor can see the report when they join.

Supervisors open **Students → Student progress → Project blockers** to review one student’s reports, or open **Blockers** in the project workspace for the whole project. Open reports appear in urgency order (high, medium, low, unspecified), then by newest date. Older reports without a classification show “Not specified”; resolved reports follow open reports. They open a report and can add an optional note before confirming **Mark resolved**. The student can open the resolved report to read the note. The message shortcut opens the shared project discussion and never copies the report or note into chat. Pull to refresh for changes. This flow sends no notifications. Publish the matching Firestore rules before using classification with hosted Firebase.

## Supervisor meetings

Students open **Journey → Next meeting** for one project or **Home → View meetings** for all projects. Select **Request a meeting**, choose an assigned supervisor, propose a future date and time, choose Teams or on campus, and enter an agenda.

Supervisors can open **Overview → Check-ins → Schedule a meeting**, choose an active project and an assigned student, then enter a future time, format and agenda. The meeting appears as **Scheduled** under **Upcoming** for both participants. Either participant can cancel it before it starts.

For student requests, supervisors open **Overview → Meetings → Pending** and tap the request to accept or decline. A reply can include room details or a proposed alternative. Students can cancel a future pending or accepted meeting. Pull to refresh both accounts. The Journey row and supervisor Check-ins count include both accepted requests and directly scheduled meetings.

When scheduling or accepting a Teams meeting, the supervisor can paste an existing invitation link. Both participants can open the confirmed meeting and tap **Join on Teams**. Pending requests and confirmed meetings without links show a disabled button. Campus meetings omit it. Ufuq does not generate links, send calendar invitations, reserve time slots or send notifications.

## Shared files

Students open **Journey → Shared files**. Supervisors open a student under **Students** and select **Shared files**, or open a project workspace. Industry partners open **Overview → Project workspaces → project → Quick Actions → Shared files**.

The screen only displays shared PDFs; it does not display or create a project brief. Pull to refresh.

Use the existing Cloudinary raw upload preset configured by `CloudinaryProposalUploadPreset` in `Ufuq/CVServiceConfig.plist` (default `ufuq_launch_unsigned`). It must allow JSON and client-supplied public IDs under `project-files/` as well as `launch-proposals/`. Publish the matching Firestore rules before testing shared files against hosted Firebase.

### Manual checks

1. As the assigned partner, upload a readable PDF up to 7 MiB. Check its filename, uploader, date and size.
2. As an enrolled student, refresh, preview the PDF and save a copy to Files. No upload or removal control should appear.
3. As an assigned supervisor, open the same file and add another PDF. Check that each uploader can only remove their own file. Cancel once, then confirm removal and refresh as the student.
4. Check a revoked account, an oversized PDF, an offline upload and an empty project. Academic submissions stay separate.

## Backend prerequisite

Deploy the updated Firestore rules before testing on hosted Firebase. The student filter uses the default single-field index. No Cloud Functions, new composite indexes or data migration are required. Activity history still needs backend support.

## Validation

Ufuq Debug build passed for iPhone 17 Pro / iOS 26.5. `git diff --check` passed. Simulator interaction checks were not completed in this pass. Live data and deployed-rule behavior require testing against the configured Firebase project; no records are seeded by this feature.
