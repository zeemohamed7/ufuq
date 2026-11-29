# Active Project Workspace implementation

Owner: Zainab. Tester: Dana. Branch: `feature/active-project-workspace`.

## Design source and scope

The supplied design document's Project overview specifies Campus companion, approved-stage journey progress, Next · Checkpoint, Project brief & files, Updates & feedback, Team, Next meeting, Open full journey and Report blocker.

Exact Figma screen layout/assets are pending access through a live file/frame link. Do not claim the current placeholder or sample records implement that design. The branch starts from `52de4e3` to retain the shared design-principles implementation.

## Data and integration

`ProjectWorkspaceSample` contains deterministic, read-only demo records using the shared Project, ProjectMembership and Milestone contracts. It is not wired into live screens. Three of seven stages are approved; Checkpoint is in progress. Use `JourneyProgress.fraction(for:)` on one student's milestones for the overview; completion or submission alone must not increase approval progress.

- Student entry: Journey tab. Assigned supervisors/industry partners: Overview → Project workspaces.
- Applications supplies an accepted application. Trusted backend logic creates project membership exactly once and enforces capacity; the workspace must not create a project merely because a client changes status.
- Dana owns milestone/submission workflows; Widad owns review workflows. Pass project/student/milestone identifiers when integrating their destinations. Do not show unrelated records or build duplicate approval flows.
- Team discussion, meetings, blocker reporting and project-file storage need agreed service contracts. Do not show a successful send/upload for an unconnected action.
- Live participants must be verified by backend access rules. Keep sample records separate from authenticated accounts.

## Remaining work

1. Retrieve the Figma overview and its linked destinations, inspect assets and map components.
2. Implement overview and relevant read-only detail navigation with explicit demo/empty/unavailable states.
3. Connect teammates' feature destinations as their contracts become available.
4. Build and inspect the implemented screens in the simulator against the reference, including light/dark appearance and text sizing.
