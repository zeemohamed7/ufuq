# Verify group project membership and shared access

Students join automatically when they accept an offer. Acceptance uses the shared
project ID `opportunity_{opportunityID}`. The first student creates the project;
subsequent students accepted to that opportunity join it, provided their active
cohort matches. Each application gets its own membership record and milestone IDs.
Existing submissions and feedback are not changed by the project overview.

The coordinator can inspect the project's students through Cohort → student →
Progress → Project workspace. The industry partner opens Home → Project workspaces
→ project to see assigned students and supervisors, discussion, meetings and files.
Pull to refresh reloads the current project membership and team names. Missing name
projections show “Name unavailable” rather than inventing a name.

Shared-resource rules check current project assignment and academic cohort access
on each request. Removing project access denies subsequent reads, including reads
inside an existing chat room. Meeting requests remain private to their participants;
team invitations retain their participant restrictions. Downloaded copies cannot be
revoked. Milestone and submission permissions remain student-specific; an industry
partner does not receive academic submission access through the team roster.

Manual student add/remove/reassignment is intentionally outside this verification
scope. It needs a separate audited workflow that reconciles accepted applications,
active placement pointers, membership records, cohort/template compatibility and
existing academic history. Directly editing `studentIDs` is not a supported
coordinator action. Existing supervisor assignment controls remain available.

## Local validation

Relevant emulator tests cover two students joining one project with separate
milestone access; assigned participant name access; meeting access revocation;
shared-file access revocation; and removal from named group chats. These tests
validate the repository rules, not the currently deployed Firebase rules.

For live verification, accept two real offers for one opportunity with two test
students. Confirm both appear in the same workspace and discussion, then verify
each student can open only their own submissions and feedback. No production
memberships or rules are changed by this UI update.
