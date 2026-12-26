# Accepted placement provisioning

The backend function `provisionAcceptedApplication` observes an application moving from Offered to Accepted. It verifies the accepted record, active student enrollment, cohort, posting and publisher, then creates `projects/{applicationID}` and `projectMemberships/{applicationID}` together. The project references the active cohort’s highest published Journey template version. A listing’s academic supervisor is included only if their account and cohort participation are active. Coordinators retain their existing cohort access.

Capacity is enforced by the offer workflow before acceptance. Provisioning can be retried, preserves existing assignments, and never creates a second membership. The student app listens for the membership and opens the assigned Journey once it exists. Stage definitions come from the published template. Individual milestones and their review assignments are managed separately.

If enrollment or a published template is missing, review the function log and correct the source record before retrying. Audit existing accepted applications with the command below. Add `--application=ID` to select one, or `--apply` to provision missing projects as an administrator after reviewing the audit. The default mode only checks whether membership documents exist.

```sh
node functions/backfill-accepted-placements.js --project=YOUR_PROJECT_ID
```

The trigger uses the project's existing Firebase Functions codebase and requires a Functions-enabled project. Deploy it separately from Firestore rules. No client write permission is needed for projects or memberships.
