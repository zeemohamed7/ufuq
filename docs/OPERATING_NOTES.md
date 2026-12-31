# Operating notes

[← Back to README](../README.md)

These notes cover authentication, chat behaviour, closure alerts and loading constraints. For deployed permissions and release requirements, see [Backend permissions](BACKEND_PERMISSIONS.md).


### University sign-in and password recovery

All four roles use Firebase Authentication for email and password sign-in. Students, supervisors and coordinators use their university email addresses, but their Ufuq passwords are managed separately. Changing a university password does not change the Ufuq password.

Users in any role can select **Forgot password?** on the sign-in screen to request a reset link at their registered email address. The link resets only the Ufuq password. University single sign-on (SSO) is planned as a future enhancement for academic users.

### Opportunity closure notifications

When an industry partner closes an opportunity, the notification feature alerts **up to 16 eligible applicants**. It prioritises applications in this order — offered, shortlisted, under review, then submitted. Within each status, the most recent applications come first. Any remaining applicants receive no closure alert. Their application status stays unchanged.

Ufuq closes the opportunity and creates the alerts in one transaction. [Firestore allows 20 document access calls](https://firebase.google.com/docs/firestore/manage-data/transactions#security_rules_limits) when security rules evaluate the whole transaction. Ufuq caps alerts at 16 to leave room for permission and opportunity checks. The current rules require alerts to be created at closure, so a later batch cannot reach the remaining applicants.

### Group chats

A new project group chat can have **3–20 participants, including the creator**. The creator selects 2–19 people from one active project. The creator is the first admin. Tap the group header to rename the group or add eligible project members. Use the menu beside a participant to remove them or transfer admin. Transfer admin before leaving an active group with other participants.

**Before placement**, a student with an assigned supervisor can create an academic support group with that supervisor and their cohort coordinator. Its three roles are fixed. The student can rename it. It has its own history, separate from the private supervisor chat.

**History is shared in project groups.** People you add can read earlier messages. Removal revokes access to the group and leaves project access unchanged. Direct chats and the main project discussion have no group admin controls.

Deploy the matching Firestore rules before creating groups with the updated app. Existing named groups without an `adminID` keep their previous behaviour. An authorised operator can set that field to a verified current participant's UID after confirming ownership. The app never infers ownership from the order of names.

Ufuq sets the 20-person cap in the app and enforces it in Firestore security rules. The rules check invitees against the project's member list, so the group size is independent of Firestore's transaction access limit.

## Loading and Firestore lookups

Student Home queries the signed-in student's offers and fetches listing titles for offers still open. Explore and Saved load the catalogue for search and filtering. Shared Files displays ten PDFs per page and fetches one extra record to decide whether to show **Load more files**. Pull to refresh to return to the newest files.

Avatars and opportunity covers share an in-memory image cache with a 32 MiB cost target and an 80-image count target. Switching accounts or signing out clears the decoded images. Private PDFs and access checks bypass this cache.

The [Firestore index configuration](../firestore.indexes.json) covers enrolments, milestones, submissions, team meetings, reviewer notes and offers. For a hosted release, review the index differences for the target project, deploy the indexes and wait for them to finish building. Local emulator tests verify query results and permissions. They cannot confirm hosted index readiness or speed.
