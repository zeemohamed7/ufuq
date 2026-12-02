# Active Project Workspace

Owner: Zainab. Branch: `feature/active-project-workspace`.

## Database-only app — 2 December 2026

The app requires sign-in. There is no demo entry or role bypass. Projects are queried from Firestore by the signed-in UID in the selected role’s participant array. Milestones are queried by project ID and, for students, student ID. Reads use the server and validate document IDs against model IDs. Empty results, loading, malformed records and permission failures are shown explicitly; no sample fallback is used.

The workspace retains the user’s screenshot direction: planetary artwork, milestone card and action grid. Artwork is decorative, not a progress indicator. Titles, milestone instructions, dates, status, evidence requirements and Moodle URLs come from database records. No invented team names, feedback, activity or approval counts are shown.

Discussion, blockers, Teams meeting links, project files and activity history need agreed backend contracts. They are explicitly unavailable. No local-only save or pretend notification is offered. Other unfinished tabs show unavailable states rather than their old sample screens. Legacy fixtures in other feature source files are unreachable from runtime navigation; this change does not implement those teammates’ features.

## Backend prerequisite

The repository’s current Firestore rules still deny project and milestone reads. This change does not deploy or weaken those rules. Participant-scoped read rules must be implemented, emulator-tested and deployed before these queries can succeed under that policy. A permission failure must not be presented as an empty project list. Acceptance-to-project conversion and all workspace writes remain unimplemented.

## Validation

Ufuq Debug build passed for iPhone 17 Pro / iOS 26.5. `git diff --check` passed. Simulator interaction checks were not completed in this pass. Live data and deployed-rule behavior require testing against the configured Firebase project; no records are seeded by this feature.
