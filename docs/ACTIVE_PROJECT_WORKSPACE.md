# Active Project Workspace

Owner: Zainab. Branch: `feature/active-project-workspace`.

## Database-only app — 2 December 2026

The app requires sign-in. There is no demo entry or role bypass. Projects are queried from Firestore by the signed-in UID in the selected role’s participant array. Milestones are queried by project ID and, for students, student ID. Reads use the server and validate document IDs against model IDs. Empty results, loading, malformed records and permission failures are shown explicitly; no sample fallback is used.

The workspace retains the user’s screenshot direction: planetary artwork, milestone card and action grid. Artwork is decorative, not a progress indicator. Titles, milestone instructions, dates, status, evidence requirements and Moodle URLs come from database records. No invented team names, feedback, activity or approval counts are shown.

## Project blockers

Students open **Journey → Report blocker** to describe a problem and see their own reports. Reports are separate from the shared discussion. If a project is awaiting assignment, the next assigned supervisor can see the report when they join.

Supervisors open **Students → Student progress → Project blockers** to review one student’s reports, or open **Blockers** in the project workspace for the whole project. They open a report and can add an optional note before confirming **Mark resolved**. The student can open the resolved report to read the note. The message shortcut opens the shared project discussion and never copies the report or note into chat. Pull to refresh for changes. This flow sends no notifications.

## Supervisor meetings

Students open **Journey → Next meeting** for one project or **Home → View meetings** for all projects. Select **Request a meeting**, choose an assigned supervisor, propose a future date and time, choose Teams or on campus, and enter an agenda.

Supervisors can open **Overview → Check-ins → Schedule a meeting**, choose an active project and an assigned student, then enter a future time, format and agenda. The meeting appears as **Scheduled** under **Upcoming** for both participants. Either participant can cancel it before it starts.

For student requests, supervisors open **Overview → Meetings → Pending** and tap the request to accept or decline. A reply can include room details or a proposed alternative. Students can cancel a future pending or accepted meeting. Pull to refresh both accounts. The Journey row and supervisor Check-ins count include both accepted requests and directly scheduled meetings.

When scheduling or accepting a Teams meeting, the supervisor can paste an existing invitation link. Both participants can open the confirmed meeting and tap **Join on Teams**. Pending requests and confirmed meetings without links show a disabled button. Campus meetings omit it. Ufuq does not generate links, send calendar invitations, reserve time slots or send notifications.

## Backend prerequisite

Deploy the updated Firestore rules before testing on hosted Firebase. The student filter uses the default single-field index. No Cloud Functions, new composite indexes or data migration are required. Files and activity history still need backend support.

## Validation

Ufuq Debug build passed for iPhone 17 Pro / iOS 26.5. `git diff --check` passed. Simulator interaction checks were not completed in this pass. Live data and deployed-rule behavior require testing against the configured Firebase project; no records are seeded by this feature.
