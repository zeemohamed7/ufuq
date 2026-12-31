# Ufuq shared data contract

This is the shared prototype contract, not a deployed backend. The app uses Cloud Firestore; shared Swift models have no Firebase SDK dependency. Firebase service adapters, authentication, rules and trusted Functions for backend-only actions implement the access boundaries described here. Academic access management uses rules-validated client transactions and does not depend on Functions. No cloud rules or Functions are deployed by this repository.

## Storage conventions

Use the collection names below verbatim. Unless noted otherwise, each record's `id` equals its Firestore document ID; the repository layer must preserve and validate that equality. `universityAccounts` is keyed by normalized email while its `id` remains the Firebase Auth UID. User IDs equal Firebase Auth UIDs. Use auto-generated IDs unless a deterministic key is specified below. Store dates as Firestore timestamps through the Firebase Codable encoder/decoder, not JSON date numbers. Use trusted server timestamps for audit events. Enum raw values are persisted strings: changing them requires a data migration.

| Collection | Swift model | Ownership and relationship |
| --- | --- | --- |
| participantNames | Names-only projection | ID = account UID; only `{displayName}` matching the trusted account name. Active signed-in accounts may direct-get known IDs, never list. Owner mirrors on sign-in; existing accounts require a trusted backfill. Group info uses this projection alongside `profilePhotos`, keeping account and registration records private. |
| profilePhotos | Photo-only projection | ID = account UID; only `{avatar: CloudinaryImage?}`; direct-get for active signed-in accounts, no lists. Owner writes must match the account photo. |
| users | UserAccount | ID = Auth UID; roles assigned through trusted staff or explicitly rules-validated onboarding; partner-only account status changes use an audited coordinator transaction |
| programmes | Programme | Admin-managed catalog; IDs are stable keys |
| cohorts | Cohort | programmeID → programmes; created by a scoped coordinator transaction validated by rules |
| cohortNameReservations | — | Unique programme, normalized cohort name and academic-year key |
| coordinatorAccess | CoordinatorAccess | Protected single `programmeID` assignment plus `cohortIDs` within that programme. Legacy `programmeIDs` use their first entry only; cohort-only grants use the first cohort’s programme. Clients cannot change the programme assignment. |
| universityAccounts | UniversityAccountRegistryEntry | Protected simulated university registry keyed by normalized email; coordinator direct-get only |
| academicAccountManagement | — | Allowlisted per-cohort projection created atomically during onboarding |
| academicDirectory | AcademicDirectoryEntry | Allowlisted account projection scoped to one cohort |
| academicDirectorySync | — | Owner-readable cohort-ID pointer for atomic display-name synchronization |
| academicAccessGrantOperations | — | Immutable atomic marker for one UID/cohort academic access grant |
| cohortCreationRequests | — | Immutable atomic record binding a cohort create request to its authorized scope |
| projectSupervisorAssignmentOperations | — | Immutable record binding a scoped supervisor assignment change to its project |
| industryPartnerRegistrations | IndustryPartnerRegistration | ID = Auth UID; owner submits pending request, rules-validated coordinator transaction decides |
| industryPartnerProfiles | Partner organisation metadata | ID = approved partner UID; provisioned by atomic coordinator approval |
| industryPartnerRegistrationReviews | Registration review audit | ID = registration UID; immutable rules-validated review record |
| partnerAccountAccessOperations | Partner account access audit | Auto ID; immutable, atomically linked to a partner-only account status change |
| studentProfiles | StudentProfile | ID = student UID; private editable profile |
| studentEnrollments | StudentEnrollment | ID = `{studentUID}_{cohortID}`; CLP participation, separate from account status |
| supervisorParticipations | SupervisorParticipation | ID = `{supervisorUID}_{cohortID}`; cohort participation, not project assignment |
| opportunities | Opportunity | publisherID → users; supervisorID optional |
| applications | Application | studentID → users; opportunityID → opportunities |
| applicationReviews | ApplicationReview | Private reviewer notes; applicationID → applications |
| applicationEvents | ApplicationEvent | Append-only student-visible status history |
| projects | Project | opportunityID → opportunities; explicit participant IDs; optional `industryPartnerOrganizationName` is a display-only snapshot validated against the linked opportunity and readable through existing project access |
| projects/{projectID}/meetingRequests | MeetingRequest | Private requests between a student and one assigned supervisor |
| projects/{projectID}/teamMeetings | ProjectMeeting | Project team invitations, including coordinator-organised meetings, with individual responses |
| projects/{projectID}/blockers | ProjectBlocker | Student reports and evidence visible to the author, assigned supervisors and, after escalation, scoped coordinators |
| projects/{projectID}/blockers/{blockerID}/conversations/{coordinatorID} | Blocker conversation | Private conversation between the report's student and one coordinator |
| projects/{projectID}/blockers/{blockerID}/conversations/{coordinatorID}/messages | ProjectMessage | Immutable private messages with an atomic recipient notification |
| projects/{projectID}/messages | ProjectMessage | Shared project discussion for assigned students, supervisors and industry partners |
| projects/{projectID}/rooms/{roomID} | ProjectRoom | Project-scoped direct or named group chat. When a student admin invites the project coordinator to an existing group, the same transaction sets `coordinatorID` and `coordinatorName`, appends the member, increments `membershipRevision` and writes the activity message. |
| users/{uid}/chatPreferences/{key} | Inbox preference | Owner-only archive state and optional room deletion cutoff |
| projects/{projectID}/rooms/{roomID}/messages | ProjectMessage | Visible only to room members who retain project access; optional `membershipEvent: {kind: added/removed, subjectID}` is an immutable system entry bound atomically to the room's incrementing `membershipRevision` and ID `membership_{revision}` |
| offerSeatCounts | — | Occupied seats per opportunity, including open reservations and accepted offers |
| activePlacements | Student placement lookup | ID = student UID. Contains only projectID. Created or replaced atomically during acceptance. |
| projectMemberships | ProjectMembership | ID = applicationID; links accepted application to project/student |
| journeyTemplates | JourneyTemplate | Versioned, ordered stage definitions by cohort. Each stage has a stable string key in `stage` and an optional editable `title`. Older templates use built-in titles. Optional `submissionRequirements` stores ordered `{title, type, isRequired?}` requirements (`text` or `pdf`); `requiredEvidence` retains the same labels for older clients. |
| milestones | Milestone | projectID + studentID + stage identifies one stage instance |
| progressSubmissions | ProgressSubmission | milestoneID → milestones; immutable submitted revisions |
| submissionReviews | SubmissionReview | submissionID → progressSubmissions; assigned reviewer only |
| partnerProjectDecisions | PartnerProjectDecision | ID = submissionID; immutable partner proposal approval or final sign-off for one student and revision |
| users/{uid}/placementOnboarding | — | ID = projectID; immutable student-owned acknowledgement of one active assigned placement |
| users/{uid}/savedOpportunities | SavedOpportunity | ID = opportunityID; studentID must equal uid |
| users/{uid}/notifications | AppNotification | recipientID must equal uid; recordID interpreted by destination. Meeting notifications use `destination: meeting`, `recordID: projectID`, and open that project's Meetings screen. |
| users/{uid}/achievements | EarnedAchievement | Server-awarded recognition with review evidence |
| users/{uid}/recommendations | OpportunityRecommendation | Private suggestions and reasons; optional consent |

Programme names are read from `programmes`; do not hardcode academic programme values in SwiftUI. Development emulator seeds are clearly marked demonstration data and do not claim to represent the university catalogue. A cohort has a programme ID, academic year and identifiable name. Its Firestore ID is the stable key referenced by profiles, enrollments, projects and coordinator access.

`coordinatorAccess/{uid}.cohortIDs` remains the authoritative cohort scope. A coordinator may create a cohort only for an explicitly granted `programmeIDs` entry or a programme represented by one of their already authorized cohorts. The Firestore transaction creates a cohort, its immutable creation request and an append-only addition to that coordinator's `cohortIDs` atomically. Rules reject arbitrary access-record edits. Where a coordinator has no cohort for a programme, an administrator must grant that programme ID first.

Student numbers are optional in `StudentProfile`. A missing `UserAccount.displayName` is decoded as the account email for the signed-in user's temporary display fallback; the email is not copied into the supervisor-only `studentDisplay` projection. Account names and emails are read-only in self-service profiles. Opportunity organizationName is display text, not an organization permission boundary.

## Partner registration

An Auth identity alone grants no workspace access. Applicants create their own
pending registration without assigning roles. While pending, owners can correct
contact/company details, with identity, email, creation timestamp, verification and
review metadata locked. Completed reviews cannot be edited. A verified, matching email Auth token
can record the one-time emailVerifiedAt proof. The user authorized a scoped exception
to the no-client-role-grants rule for IP onboarding only: an active coordinator may
approve a verified pending request through an atomic, rules-validated transaction.
Approval creates the account with exactly the industryPartner role, matching partner
profile, reviewed request and immutable audit together. Rejection updates only the
request and audit. Other client role grants remain denied except for the separately
documented academic provisioning flow.
The coordinator's partner directory queries `users` for `roles` containing
`industryPartner`, including inactive and multi-role accounts, and exposes their complete
account documents to active coordinators. Broader user lists and unrelated direct account
reads remain denied. The KPI separately queries active partners and requires the `users`
roles/status composite index. Partners need no registration record to appear.

An active coordinator can suspend or restore a partner-only account, but cannot change
roles or manage multi-role accounts. Each active/suspended transition atomically writes
an immutable `partnerAccountAccessOperations` audit record and updates only the account
status, update time and audit reference. The account-level change affects all roles and
assignments; only partner-only accounts qualify. Pending accounts cannot be restored by
this flow. Restoration may re-enable existing assignments and postings. Firestore rules
enforce these constraints and validate both sides of the transaction.
See [Industry partner onboarding](IP_ONBOARDING.md) for fields, recovery and deployment.

## Lifecycle rules

- All opportunities are placements/internships; there is no opportunity `type` field.
- Opportunities: draft → published → closed. Drafts can have missing dates/capacity. Publishing requires nonempty title/description/eligibility/location, positive capacity, valid start/end/deadline ordering and an authorized publisher.
- Applications: draft → submitted → reviewing → shortlisted → offered → accepted or declined. Review and shortlist are optional: publishers may offer or reject submitted, reviewing or shortlisted applications. Students may withdraw submitted, reviewing or shortlisted applications. Once an offer is sent, they can accept or decline it before the deadline. Offer acceptance means the student has accepted the provider's offer, not simply that the provider selected them.
- Partners compose and review offer terms privately in the app. Sending atomically writes immutable `offer.terms` (up to 5,000 characters) and `offer.responseDeadline` to the application, sets Offered, and creates the existing event and student notification. Older offers without terms remain visible.
- Sending an offer atomically increments `offerSeatCounts/{opportunityID}.count`, capped at the placement capacity, and marks the application `offerSeatReserved: true`. The applicant can accept or decline before the server deadline. Acceptance keeps the reserved seat and decline releases it. Both responses atomically record an event and send an unread in-app notification to the original offer sender. Firestore checks the recipient against the immutable offer event.
- When loading the applicant inbox and before sending another offer, the publisher app rejects expired unanswered offers and releases their reservations atomically with the rejection event and student notification. Firestore verifies expiry using server time and ties the decrement to clearing that application's reservation flag. Expired offers are ineligible for acceptance even if nobody has reopened the app to run cleanup yet.
- Before deploying this change on an existing dataset, reconcile each opportunity's current counter with actual accepted placements. Add every still-open legacy offer with terms to the count and set its `offerSeatReserved` flag through trusted administration. Resolve outstanding offers above capacity before enabling new sends. Legacy offers without a reservation can still claim a free seat on acceptance.
- The accepted offer shows the partner's terms and the original posting's placement details when available. An active student with an accepted application at the canonical ID can still fetch that closed posting directly.
- Acceptance creates the active placement slot, project, membership and initial stages atomically, using the published cohort template. The slot prevents simultaneous active placements across opportunities. Students can still decline another offer.
- Accepted offers show the onboarding action once trusted provisioning supplies the matching `projectMemberships/{applicationID}` and active project. The client opens the assigned workspace and never grants project membership.
- Student list sections group submitted/reviewing/shortlisted/offered applications under Active, draft applications under Drafts, and accepted/rejected/declined/withdrawn applications under History. Accepted applications have completed their application lifecycle; their project work continues in Journey.
- Withdrawal updates status and server updatedAt together with an immutable applicationEvents record whose ID is `{applicationID}_withdrawn`. Rules enforce the owner, source status, fixed event payload and atomic write. Offered, accepted and terminal applications cannot be withdrawn. Retried withdrawals are idempotent.
- A CV is required for every application. Incomplete drafts may omit it. On submit, require a CV and consent, and snapshot the shared profile and exact CV version. Enforce the CV requirement in the server-side submission rules even for older opportunities whose cvRequired field is false. Submission records eligibilityConfirmed true and consentedAt/submittedAt server timestamps; rules require a current profile/CV snapshot and an atomic submitted event. Older application records may omit eligibilityConfirmed. Current profile/account reads are restricted to industry partners with a rules-validated applicant relationship. New student applications use the deterministic document ID `{studentUID}_{opportunityID}`, enforced by Firestore rules. The app saves through a transaction and rejects stale draft edits. Before enabling these rules on an existing dataset, trusted staff must reconcile duplicates and migrate any older auto-ID applications to the deterministic ID, updating dependent references atomically. The app can read existing IDs during that migration.
- While assigned to an active project, a student can browse listings, review applications, withdraw and decline. New drafts, draft changes, submissions and accepting another offer are blocked. A completed or cancelled project releases the slot. For projects created outside the offer flow, maintain the student lookup alongside assignments. Before rollout, preview existing assignments with `node functions/backfill-active-placements.js --project PROJECT_ID` and review conflicts before adding `--apply`.
- Student acceptance writes the response, event, any legacy seat reservation, project, membership and milestones in one rules-validated transaction. New placements use the project ID `opportunity_{opportunityID}` and a separate membership keyed by application ID. The first acceptance pins the project cohort and Journey template. Later students must have active enrollment in that cohort and join the pinned version. The project starts with no supervisors. The coordinator assigns supervision separately.
- A new project snapshots the linked opportunity's organization name for participant labels. Firestore validates the snapshot against the listing; an active project member may populate or repair only that exact name, and the project record's existing access rules govern who can read it. This projection contains no partner account details or UID-derived display data.
- Acceptance requires the student's active enrollment in their profile cohort and a published Journey template. The app queries that cohort by descending publishedAt with a limit of one. Deploy the journeyTemplates composite index in firestore.indexes.json before enabling the updated rules and app. Existing accepted offers without membership are not automatically migrated.
- Initial milestone IDs are {applicationID}_stage_{stageIndex}. The zero-based stageIndex lets rules check each record against the pinned template, including the next required stage. The template stage key remains the Journey identity. The first stage starts in progress, the rest are upcoming, and reviewerID is empty pending assignment. Each additional stage uses another rules document access, so large templates need testing against Firestore transaction limits.
- Placement onboarding acknowledgements are stored at `users/{studentUID}/placementOnboarding/{projectID}` with `projectID` and a server `completedAt`. Only the student assigned to a currently active project with active cohort enrollment may create the immutable record. The acknowledgement is separate from project assignment, enrollment and academic progress; publishing a new Journey template does not reset it.
- Each `projects/{projectID}/meetingRequests/{id}` record contains `id`, `projectID`, `studentID`, `supervisorID`, `mode` (teams or campus), `agenda`, future `startsAt`, server `createdAt` and `status`. Student requests start as `pending` and omit `scheduledBySupervisor`. A supervisor may directly schedule a meeting with an assigned student by creating an `accepted` record with `scheduledBySupervisor: true`; this immutable flag identifies the original organiser. Otherwise the student who requested the meeting is the organiser. The assigned student and selected supervisor must have active accounts and cohort grants. Only these two participants may query their requests. Student requests require a supervisor decision; students can cancel pending or accepted meetings and a supervisor can cancel a direct meeting they scheduled. Changes require server `updatedAt`, an active project and future start. The organiser or the participating student may propose a different future time for a confirmed meeting. The other participant must accept or decline. The current time remains in effect while the proposal is pending; accepting commits the new time, while declining removes the proposal and preserves the original meeting. Team and legacy meeting operations write fixed-content `meeting` notifications atomically with the record update. Invites, decisions, cancellation, rescheduling and Teams-link addition notify the other participant(s); notifications route to the project's Meetings screen and use the device's Meetings preference. The supervisor may attach one optional immutable `teamsLink` when directly scheduling or accepting an online meeting. It must be an HTTPS invitation on teams.microsoft.com or teams.live.com with a /meet/ or /l/meetup-join/ path, up to 2,048 ASCII characters. Agenda and optional reply each allow 1–1,000 trimmed characters. Past pending requests display as expired without a database write.
- Team invitations use `projects/{projectID}/teamMeetings/{id}` and preserve existing meeting requests separately. An assigned student, supervisor or industry partner organises a meeting with up to 10 other assigned participants. The record contains `id`, `projectID`, `organizerID`, unique `participantIDs`, a `responses` map keyed by invitee UID, `startsAt`, `mode`, `agenda`, server `createdAt`, `cancelled` and an optional `teamsLink`. Each invitee independently changes their own response from `pending` to `accepted` or `declined`. The organiser can cancel. While the project is active and the meeting is in the future, the organiser or an accepted invitee may add one immutable valid Teams link. Cancellation and link updates require a group of at most 10 invitees so notifications and state remain atomic; these operations and new invitations are blocked for older oversized meetings, though their participants can still read and answer them. Once all invitees have accepted, the organiser or a participating student may propose a new future time. Every other participant, including the organiser if a student proposed the change, must reconfirm. The existing time remains in effect while responses are pending. A decline withdraws the proposal and preserves the original time; unanimous acceptance commits the new time. Project members need an invitation, an active account and, for students and supervisors, active cohort grants to read. Clients query with `participantIDs` array-contains their UID. Membership and grants are checked again on every read and update. The link, if supplied, is part of the readable meeting record for invitees. No calendar invitations are sent.
- Coordinators can organise meetings on active projects within their cohort access. They may invite up to 10 assigned students and supervisors with active cohort access. These invitations carry `coordinatorOrganized: true`. Coordinators query by that marker and their own `organizerID`, so cohort access alone does not expose other meetings. Existing invitations need no migration. Publish the updated Firestore rules before using coordinator scheduling on hosted Firebase.
- A student reports a blocker at `projects/{projectID}/blockers/{reportID}`. The document contains `id` matching the document ID, `studentID` matching the signed-in student, trimmed `text` of 1–2,000 characters, server `createdAt` and `status` set to `open`. New reports include `category` (`technicalIssue`, `supervisorRelatedIssue`, `workplaceIssue`, `teamConflict`, `timeManagement`, `other`) and `urgency` (`low`, `medium`, `high`). Existing reports and older clients may omit both; they display as not specified. Students must be assigned and actively enrolled and query only their own reports. An assigned student (on their own report) or assigned supervisor can escalate an open report once, recording `escalated`, `escalatedAt` and `escalatedBy`. An escalated report is visible to coordinators whose access includes the project's cohort. Those coordinators can resolve an escalated report on an active project, recording `resolvedAt` and `resolvedBy`, with an optional trimmed `resolutionNote` of 1–2,000 characters. Assigned supervisors can resolve open reports as before. Other reports remain private to the student and assigned supervisors. The original report, category, urgency and escalation audit stay immutable. No deletes or writes on closed projects are allowed. Open reports sort by urgency (high, medium, low, unspecified) and then newest; resolved reports follow.
- Students may attach up to three evidence files per blocker on creation or append files when escalating. The app converts supported images to PDF and limits each file to 7 MiB. The optional `evidence` array contains `id`, `name`, `byteCount`, `encryptedURL` and a 32-byte `key` for each encrypted Cloudinary asset under `blocker-evidence/`. The app checks report access on the server before opening each file. Supervisor escalation and resolution preserve attachments. These files are separate from team files. Failed writes can leave encrypted uploads without a report reference.
- A coordinator can start a private conversation about an escalated report at `projects/{projectID}/blockers/{reportID}/conversations/{coordinatorID}`. Its immutable document contains `id`, `studentID`, `coordinatorName` and server `createdAt`. Only that coordinator and the report's student can read its messages; access rechecks both accounts, the coordinator's cohort grant, and the student's project assignment and active enrollment. Each immutable message contains `id`, `senderID`, trimmed `text` (1–2,000 characters) and server `createdAt`. It is created atomically with a fixed-content notification to the other participant, with destination `blockerMessage`, project `recordID`, `blockerID` and `coordinatorID`. Only active projects accept messages; authorized participants can read history on closed projects. Students can list conversation headers for their own escalated reports. Notifications use the existing supervisor-feedback preference.
- The whole team uses `projects/{projectID}/messages`. Direct and named group chats use `projects/{projectID}/rooms/{roomID}/messages`. Rooms store a unique `memberIDs` list of 2–20 participants including the creator, a server `createdAt` and a trimmed `title`. Direct rooms use the sorted pair of IDs and an empty title. Group rooms have a 1–60 character title. Only a named group member can leave, removing their own ID. The group retains its original ID, title and history even if two or fewer people remain. Direct chat membership is fixed. Discovery uses an array-contains query for the signed-in user. Project members need current project access. A coordinator can start a room with members of one active project in their cohort. A named group can also invite a project coordinator or, when none is listed, the cohort creator. The room stores `coordinatorID` and either the verified creator name or the generic cohort coordinator label. New named rooms store `adminID`. Only the admin can rename, change membership or transfer ownership. A group with no recorded admin cannot be claimed. The coordinator needs both current cohort access and explicit room membership. This grants no access to whole-team discussions or other rooms. Escalated blocker conversations remain separate.
- Inbox preferences use a stable conversation key independent of the member list. Archiving moves any conversation to Archived while retaining unread alerts. Delete for me hides a direct or named group conversation until a message arrives after the server timestamp in `hiddenAt`. This cutoff excludes previous messages from unread totals without advancing receipts. History is retained. Project-wide discussions and blocker chats only support archiving.
- Project messages store `id`, authenticated `senderID`, trimmed `text` (1–2,000 characters), server `createdAt` and optional `mentionIDs` limited to other members. Only the author on an active project can change the text with a server `editedAt`. Deletion replaces the text with “Message deleted”, clears mentions and sets a terminal `deletedAt`, preserving message ordering and receipt references. No hard deletes. Authorised readers retain history on closed projects.
- Each discussion or room has `messageReadStates/{uid}`. Only the owner advances their position to a real message. Current members can get individual members’ positions for receipts. Listing markers is denied. In-app bell alerts derive from unread messages grouped by conversation and clear when read. Blocker chat read markers remain private.
- Milestones: upcoming → inProgress → pendingReview → approved or changesRequested. Revisions return to pendingReview. Only assigned reviewers approve. Exempt stages require an exemption reason and are excluded from progress.
- Each submitted revision preserves its prior version and feedback. Draft submissions have nil submittedAt. Reviews are separate append-only records. A review approval and milestone update must be atomic and must refer to the current submission.
- Progress counts approved applicable stages only. All-exempt/empty journeys display “No applicable stages”, not 100%. Never derive approval from a checklist or uploaded file.
- Published templates are immutable. Editing creates a new version. Existing projects keep their referenced version unless an explicit migration is approved; their instantiated milestone instructions/deadlines remain stable.
- Achievements require defined criteria and reviewed evidence. Client screens cannot award them. Recommendations never make application decisions.

These rules are requirements for the service layer and backend rules/functions; Codable structs alone do not enforce them.

## Firebase access boundaries

Use Firebase Authentication for identity and Firestore for app records. Enforce permissions with deployed Firestore Security Rules and trusted backend actions; hiding buttons is insufficient.

Students can edit their own profile and drafts and view their own applications/project records. Verified publishers and contacts explicitly assigned to a posting can manage it and review its applications. Supervisors and partners access only assigned projects. Coordinators access only their assigned cohorts; this scope must be represented in trusted claims or a protected access collection before deployment.

Keep applicationReviews separate: a student-readable document must never contain private reviewer notes. Notes are readable/writable only by their industryPartner reviewer while that account owns or manages the listing; other roles/partners gain no access. New IDs are `{applicationID}_{reviewerID}`. Notes have a 5,000-character limit, immutable identity/createdAt, and a server updatedAt (optional for legacy records). A publisher reviews the immutable submitted snapshot. An industry partner may also get the current applicant account/profile through `publisherApplicantAccess/{partnerID}/students/{studentID}`, whose application reference is validated on every read against current ownership, submitted consent and non-draft/non-withdrawn status. Unrelated profiles and collection lists remain denied. Protect role changes, project provisioning, review approvals, template publishing and achievement awards. Publisher status changes atomically create a fixed-content notification and immutable application event, validated by Firestore rules. Allowed publisher transitions are submitted → reviewing, submitted/reviewing → shortlisted, and submitted/reviewing/shortlisted → offered/rejected; the actor must own a published/closed listing and cannot be the applicant. Other notification creation remains trusted-backend work; recipients update readAt only. No rules are deployed by this package.

### Academic account access management

Student and academic-supervisor identities already exist in Firebase Authentication; the iOS app never creates or changes Auth accounts or passwords. The simulated university registry is `universityAccounts/{normalizedEmail}`. Each protected record contains the existing Auth UID in `id`, the normalized email, exactly one permitted academic role (`student` or `supervisor`), an enabled flag and a display name. Coordinators can get only the exact email document they request; registry listing and client writes are denied. There are no per-cohort lookup documents or `eligibleCohortIDs` prerequisite.

The coordinator selects an assigned programme and active cohort, pastes email addresses, reviews the results of direct registry lookups, and confirms onboarding. A rules-validated Firestore transaction rechecks the registry entry and coordinator scope before writing. It creates or updates the minimal Ufuq `users/{uid}` access record, the per-cohort `academicAccountManagement/{cohortID}/accounts/{uid}` projection, `academicDirectory/{cohortID}/accounts/{uid}`, the directory sync pointer and an immutable grant marker. No management or directory projection needs to be pre-created for a new onboarding.

A student transaction also creates a basic private profile only when one does not already exist, plus an active `studentEnrollments/{studentUID}_{cohortID}` record. A supervisor transaction creates an active `supervisorParticipations/{supervisorUID}_{cohortID}` record. Coordinators may read an individual active student’s profile and CV metadata while the student is enrolled in a cohort they manage. They cannot list profiles or edit profile content. During provisioning, existing Ufuq account fields, passwords, Auth sessions and project assignments are preserved. Rules reject a suspended account, incompatible role, mismatched registry role or a coordinator outside the selected cohort. Supervisor participation never assigns a supervisor to a project.

The academic-management projection contains only `id`, `cohortID`, `email`, `displayName`, `accountStatus`, `isProvisioned`, `role` and `updatedAt`. The directory contains only UID, email, display name, academic role, account status, programme ID and cohort ID. Coordinators can list the directory only inside assigned cohorts; they cannot list the registry or read existing student profiles. `academicDirectorySync/{uid}` tracks cohorts with academic projections. Self-service profile edits cannot rename accounts or those projections. The immutable `academicAccessGrantOperations` marker binds each grant to the university registry entry and cohort; retries do not duplicate records.

Account access, CLP enrollment and supervisor participation are distinct: a student can have an active Ufuq role without an active enrollment in every cohort, and a supervisor's cohort participation does not assign that supervisor to a project. A student has one supervisor recorded on the enrolment. The coordinator controls which of the team’s supervisors can access shared project resources through `projects.supervisorIDs`.

The coordinator app assigns academic supervision during student enrolment. It stores `academicSupervisorID`, `academicSupervisorName` and `academicStudentName` together on the enrolment. These names are snapshots. Active supervisors may query their assigned active enrolments in their participating cohorts, including students without placements. An active supervisor can fetch the assigned student’s individual academic directory record, including university email and student number when recorded. Supervisors cannot list the directory. Academic assignment alone grants no project, project chat, file, review or private student profile access.

Private academic messages use `studentEnrollments/{studentUID}_{cohortID}/supervisorChats/{supervisorUID}/messages/{messageID}`. Each participant stores their own position in the sibling `readStates/{uid}` collection. The current academic pair can chat before placement. Both accounts, the enrolment and supervisor participation must be active. Reassigning the student separates the new supervisor’s conversation from the previous history. Existing project direct messages continue to use their project rooms.

The app selects the eligible supervisor with the fewest active academic assignments in the cohort, breaking ties by UID. Concurrent onboarding sessions may choose the same supervisor. If nobody qualifies, the enrolment remains pending for supervision. Coordinator dashboard refresh and membership changes retry missing or invalid assignments in active cohorts. A coordinator can fill a missing assignment in Student Details. Existing eligible assignments stay in place. For legacy records without an assignment, a single eligible supervisor with active project access is retained before balancing the remaining students.

The email-keyed registry is trusted data and must stay synchronized with Firebase Authentication. Firestore rules cannot verify that an Auth UID still exists or that its password/email status has not changed; stale or incorrect records must be corrected by trusted administration. Existing UID-keyed registry and cohort lookup data are migrated once with `functions/migrate-academic-university-registry.js`; the script is dry-run by default, checks the Auth UID/email mapping and converts existing management projections. Routine onboarding uses only client Firestore transactions and rules; no Cloud Functions deployment or Blaze plan is required. The migration script uses the Admin SDK once and does not create Auth accounts.

`createCohort` and `updateCohort` use rules-validated Firestore transactions. Creation checks the coordinator's authorized programme scope and atomically creates the cohort, an immutable request record, a unique name reservation and the addition to only that coordinator's `cohortIDs`. The reservation key is `programmeID|trimmed academicYear|lowercased trimmed cohortName`; rules permit creation but never overwrite an existing reservation, so concurrent duplicate creates cannot both succeed. Updates require existing cohort scope and atomically move the reservation when the name or year changes. The programme relationship cannot be reassigned. Inactive cohorts remain visible to coordinators but are excluded from onboarding.

Before using cohort creation or editing on existing data, backfill reservations for all legacy cohorts using the dry-run-first procedure in [Firebase setup](FIREBASE_SETUP.md#backfill-cohort-name-reservations). Deactivation retains existing enrolments, participation, projects and historical records; it does not delete or publish anything.

Supervisor project assignment changes are also rules-validated transactions. A coordinator may add only an active supervisor with active participation in the project's cohort, or explicitly remove an existing assignment. Deactivating participation does not remove a supervisor from project records; project reads require both an assignment and active participation. Revoking enrolment or participation blocks cohort and project reads immediately without changing the account or deleting project history.

## Cloudinary and documents

Coordinators and supervisors may save an optional `users/{uid}.introduction` description of up to 1,000 characters with server `updatedAt`, without changing their name, email or academic projections. Only that active account owner can edit this field; roles, account status, email and other identity fields remain protected. Older accounts decode a missing description as `nil`. Student descriptions remain in `studentProfiles.introduction`.

Student and coordinator avatars use owner-only updates to `users/{uid}.avatar` and `updatedAt`, with validated JPEG URLs under `avatars/{uid}/...`. Other account fields and roles remain protected. Uploads use the unsigned `ufuq_student_avatar_unsigned` and `ufuq_coordinator_avatar_unsigned` presets in the existing Cloudinary cloud. See [profile-photo setup](PROFILE_PHOTOS.md).

Cloudinary stores pictures; Firestore stores CloudinaryImage metadata (publicID, secureURL, version, dimensions). publicID is needed to replace/delete assets. Perform signed uploads/deletion through a trusted service; never bundle the Cloudinary API secret in the app. A URL is not an access-control mechanism: private evidence pictures require an authenticated delivery strategy before use.

CVs use DocumentReference with a logical cvs/{uid}/{id} path and optional downloadURL. New uploads go directly to Cloudinary raw/upload using an unsigned PDF preset; downloadURL is the returned versioned HTTPS secure_url and is accessible to anyone holding the link. The raw public ID equals storagePath plus .pdf. Older records without downloadURL remain readable through their existing Firebase Storage references. Replacement creates a new immutable ID, preserving exact CV versions used in application snapshots. The app saves profile metadata only after upload acknowledgement; Firestore rules validate link shape/owner and size metadata but cannot verify external asset ownership or contents. Evidence document storage is unchanged.

## Feature boundaries

Sara owns profile/CV; Shahad owns discovery/saved/notifications; Dana owns applications/milestones; Widad owns reviews/coordinator structures; Zainab owns posting/projects/achievements. Sara and Zainab share recommendations. Models remain shared: propose field changes in a small PR and merge before dependent screen work.

The initial structures cover the main feature contracts. Course plans, blocker escalation beyond the supervisor and provider AI-ranking records need their own agreed contracts when those flows are implemented. No live AI service, credentials, network clients or sample personal records are included.

## Supervisor student display access

`projects/{projectID}/studentDisplay/{studentUID}` contains **only** `displayName`.
New placement transactions copy the signed-in student’s trimmed account name when available. Rules require an exact match and reject extra fields. Optional Functions project/user-write triggers maintain it from `users/{uid}` for
currently assigned active student accounts. Transactions reread current assignments
and account data, so delayed events do not restore stale names or memberships.
Supervisors cannot write these projections or read other users' private accounts or
student profiles. A direct get requires an active supervisor whose UID is currently
in that project's `supervisorIDs`, and a target UID currently in `studentIDs`.
Collection listing is denied. The app gets only the student IDs supplied by its
existing authorized project query.

Deploy the updated rules before using the placement flow. Account names and email addresses are read-only in every role’s profile editor. Academic and project display projections remain available for authorized reads; identity corrections made through trusted administration require separate synchronization. Industry partners can edit organisation details without updating their contact name or email.
For existing projects, use admin Application Default Credentials to preview the
one-time backfill, then explicitly apply it. Use `--missing-only` before `--apply` to preserve every existing display record:

```sh
node functions/backfill-student-display.js FIREBASE_PROJECT_ID
node functions/backfill-student-display.js FIREBASE_PROJECT_ID --apply
```

The backfill reads current user records and writes only name projections; it never
changes assignments. Subsequent account name/status/role and project assignment
changes are synchronized by the triggers. No CV, email, student number or profile
fields are copied. Until rules, functions and backfill are deployed/run, missing
names remain identified by UID with a visible warning rather than fabricated names.

The supervisor dashboard publishes project assignments first. Name, milestone and
submission reads cannot remove those rows. A milestone failure marks that project's
progress unavailable; other projects remain usable. A submission failure retains
milestone states while warning that submission details are missing. Missing names
preserve the assignment. Displayed progress/action totals are explicitly marked
potentially incomplete when any ancillary read fails.

## Publisher opportunity management

Manage opportunities queries `opportunities` with `publisherID == authenticated UID`;
it includes that owner's draft, published and closed records. Only active industry partners can manage
postings and review applicants. Supervisors retain their assigned project tools.
There is no opportunity `type`. Students retain the existing published-only query.
Before rollout, review legacy supervisor listings and outstanding applications.
Close any remaining published supervisor listings through trusted administration
to remove them from Explore. New drafts and submissions require an active industry
partner publisher. Existing projects and offer responses remain unchanged.

Draft creation, editing and deletion use the existing owner/active-publisher rules.
Incomplete drafts may omit dates and capacity. The editor never supplies ownership,
status or timestamp fields; the service sets the authenticated publisher ID and
server timestamps. Draft edits use a transaction to reject a changed/published draft.
Published and closed listings are read-only. Closing preserves existing applications.

Opportunity posting works on Firebase Spark without Cloud Functions. The app uses
Firestore transactions for draft → published and published → closed. Rules enforce
active publisher role, ownership, document identity, server timestamps and changes
limited to status/updatedAt. Publication requires non-whitespace text within schema
limits, positive integer capacity, valid arrangement/skills/CV flag, future deadline
strictly before start, and end after start. Existing supervisor assignments must
reference an active supervisor. Published and closed content cannot be edited.
Closed → published/draft is denied; Reopen remains disabled because rules cannot
count accepted applications safely. Duplicate starts a separate draft with no copied
applications. Existing unrelated functions are unchanged.

Deploy the rules and application query index before live use (no Blaze upgrade):

```sh
./Tests/FirebaseRules/node_modules/.bin/firebase deploy --project ufuq-afa76 --only firestore:rules,firestore:indexes
```

The revised native posting form retains the existing schema (no type, free-text
skills, responsibilities, supervision or deliverable fields). Its three completion
segments correspond to opportunity, location/commitment and participation fields.
Skill chips select existing SkillCluster values. Date-only controls store full
Firestore timestamps at local start of day, including the year; duration is a
calendar-day difference divided by seven, calculated only in the UI. Equal deadline
and start dates are rejected for publishing. Incomplete/invalid-date drafts may
still autosave; publishing enforces the full validation policy.

Draft edits debounce for 1.2 seconds and serialize writes; Saved is shown only after
server readback. Lost responses are reconciled against the exact attempted contents,
and changed drafts are rejected rather than overwritten. Close, tab and Home actions
warn about unsaved work. iOS process termination cannot present an exit prompt.

Publisher cards derive tab counts from owned listings and application totals from
`applications` filtered by opportunityID and status != draft. New means submitted
(awaiting review), not unread notifications. A failed applicant read does not hide
listings or imply zero applications. Review applicants opens submitted snapshots
read-only; review decisions remain outside this feature. The applications
opportunityID/status composite index must be deployed for these queries.

Duplicate copies editable fields into a new owned draft, without application records or supervisor assignments. The public cover image reference is retained. Reopen is visibly disabled with guidance to
duplicate instead. Company tiles use organization-name initials because no company-logo
field exists; coverImage is not a company logo.


Opportunity covers now use the existing optional coverImage metadata. Draft owners
may attach only validated public JPEG assets in the configured Cloudinary cover
folder; published/closed images remain immutable. See [Opportunity images](OPPORTUNITY_IMAGES.md)
for the Spark-compatible public preset, limitations and deployment instructions.

## Launch proposal submissions

Launch accepts one PDF per submitted revision, up to 7 MiB. The app validates
that the selected file opens as a PDF and encrypts its contents with a fresh
AES-256-GCM key before uploading a raw JSON envelope to Cloudinary. The private
`launchProposalPDFs/{submissionID}` document holds the delivery URL and key.
Previously stored Firestore PDFs remain readable through the same permissions.

Set up a separate unsigned Cloudinary raw upload preset named
`ufuq_launch_unsigned`, allow JSON files and client-supplied public IDs, and use
standard upload delivery. Keep the public ID prefix supplied by the app
(`launch-proposals/`). An alternate preset name can be configured with
`CloudinaryProposalUploadPreset` in the local CVServiceConfig.plist.
The preset and the delivery URL carry no decryption key. Cloudinary uploads
that succeed before a rejected Firestore transaction can leave encrypted
unreferenced assets for administrative cleanup.

After Cloudinary acknowledges the upload, one Firestore transaction creates both metadata documents and moves the student's Launch
milestone to `pendingReview`. The milestone tracks `currentSubmissionID` and
`currentVersion`, which link each revision to its predecessor. There is no
persisted draft. Existing milestones without these fields start at revision 1. `feedbackRecorded` is an optional persisted boolean tracking actual supervisor feedback, independently of revision count.

An active academic supervisor assigned to the project can read the PDF and
review the current revision. A specific milestone reviewer, when set, further
limits that access. The decision creates an immutable `submissionReviews`
record keyed by submission ID and updates the milestone in the same transaction.
Revision requests require feedback. Approval alone sets `approvedAt` and counts
toward Journey completion. This flow requires the matching Firestore rules and
uses neither Storage nor Cloud Functions.


## Horizon skill verification

On approval the reviewer may select zero or more of the eight Horizon skills
demonstrated in that submission. The review stores unique skill identifiers
in `verifiedSkills`. Revision requests always store an empty array.
Horizon counts one evidence item per selected skill per approved review.
Stage names, approval alone and revision numbers grant no skills. Older approvals
with empty selections still count toward Journey completion. Awards appear independently in the Awards tab and never verify a skill.

## Meeting attendance

Each confirmed student has an optional record at
`projects/{projectID}/{meetingRequests|teamMeetings}/{meetingID}/attendance/{studentID}`.
A missing record means unconfirmed. Once the scheduled start passes, the
participating supervisor can record `attended` or `absent` for each eligible
student on an active project. The record includes `recordedBy`, a server
`recordedAt` timestamp and `verifiedSkills`. Only the original recorder can
correct a record while they retain access. Students can read only their own
record. The supervisor Follow-up queue lists a meeting once while any eligible
student still needs an attendance decision.

A supervisor may explicitly select skills for an attending student. Changing
attendance to absent clears the selections. Neither an invitation, an RSVP,
elapsed time nor attendance alone contributes a skill. For group meetings
without an invited project supervisor, the organising coordinator or a
participating industry partner may record attendance with an empty skills list.
The updated rules must be published before using attendance against live data.

## Biweekly reflections

Orbit, First Contact, Checkpoint and Alignment accept in-app reflection entries
with work completed, individual contribution and next steps. Each answer is
required. First Contact and Checkpoint require a supporting PDF; Orbit and
Alignment accept one optionally. Files use the encrypted Cloudinary workflow
already used by Launch. Students submit directly without persisted drafts.

Every later submission requires supervisor and partner approval of the same current Project Proposal. Reflections
2–4 each store the immediately preceding reflection's ID in
`prerequisiteMilestoneID`. Firestore checks that the stage belongs to the same
student and project and is pending review, approved, returned for changes or
exempt. Students can continue while the supervisor reviews earlier work.
Every new post-proposal submission must include `launchMilestoneID` for the same student and project. Historical submissions keep their original fields.

Each submitted revision and decision uses the existing immutable records and
atomic milestone transitions. Assigned academic supervisors review the current
revision from Reviews. Industry partners cannot read submission or review
records. Deploy the matching Firestore rules before testing this flow live.

## Project files

The optional opportunity fields `objectives` and `deliverables` accept up to 5,000 characters each. The app no longer creates or displays project brief snapshots. Existing `projects/{projectID}/brief/original` records are not deleted; their rules remain for compatibility with older app builds.

Each `projects/{projectID}/files/{fileID}` document stores fileName, byteCount, contentType, uploadedBy, uploaderName, uploadedAt, encryptedURL and key. The key is a 32-byte Firestore blob. The app encrypts the PDF before uploading its JSON envelope to Cloudinary under `project-files/{fileID}.json`. The shared PDF transport keeps the original proposal folder separate. Project files have no milestone or submission side effects.

Assigned students and supervisors with active cohort grants and assigned industry partners can read. The preserved live rules allow uploads by assigned students and supervisors with active cohort grants, and assigned industry partners, while the project is active. The server checks the uploader UID and display name, server timestamp, type, size and matching asset URL. Files are immutable. Only their original uploader with current management rights may remove them. Completed projects are read-only. Listing by upload time uses a single-field index.

Removal deletes the Firestore entry and its decryption key. Previously exported copies remain. Encrypted Cloudinary assets can remain after removal or a failed metadata write. Permanent asset cleanup requires an authorised administrator. No Cloudinary secret is bundled in the app.

## Thesis and demo submissions

Final Orbit accepts a single PDF containing the thesis and employability skills
reflection. Landing accepts a single PDF containing the exported presentation
slides, poster, and viva readiness checklist. Both use the existing encrypted
Cloudinary workflow and 7 MiB PDF limit.

Submitting Alignment opens Final Orbit. Submitting Final Orbit opens Landing. An exemption also clears the corresponding prerequisite. The
submission records the prerequisite milestone ID. Firestore checks the stage,
student, project and submission status before creating the immutable submission.
Assigned supervisors review the current revision through the existing in-app
review workflow. Updated rules must be deployed before live testing.


## Shared placement migration

Run `node functions/migrate-shared-placement-projects.js --project=PROJECT --opportunity=OPPORTUNITY`
to preview one opportunity using authorized Admin SDK credentials. After reviewing
the counts, add `--apply`. Coordinate the release of the updated app and rules
with migration so older clients do not create additional per-application projects.

The migration moves memberships, milestones, and progress submissions to the
shared project in one transaction while retaining their document IDs. Reviews and
encrypted files keep their original submission references. It preserves onboarding
acknowledgements and updates active placement pointers. It stops on divergent
cohorts, template versions, staff assignments, or inconsistent records so they
can be reconciled without expanding access or changing academic history.
Migration also stops if a source project contains shared files, messages,
meeting requests, team meetings, blockers or a legacy brief; these records need an authorized
migration plan before the project can be consolidated.

### Withdrawals after acceptance

After an offer is accepted, the student app withdraws the student's other open
applications that existed at acceptance. Each withdrawal records an event and
releases a pending offer's reserved seat in the same transaction. Firestore
checks that the referenced accepted offer belongs to the same student.


## Partner proposal approval and final sign-off

Assigned active industry partners open Project workspace → Partner approvals.
They can get the current submitted Launch and Landing revisions and their encrypted
PDFs for current project students with active enrollment. This grants neither
reflection/Thesis PDF access nor access to private academic `submissionReviews`.
The student submission screen identifies the partner sharing of these two PDFs.
Partner submission queries/listing remain denied; the UI uses milestone pointers
and individual document gets.

`partnerProjectDecisions/{submissionID}` stores `id`, `submissionID`, `milestoneID`,
`projectID`, `studentID`, `partnerID`, the partner's account `partnerName`, `kind`
(`proposalApproval` or `finalSignOff`), `feedback` (up to 2,000 characters),
`proposalMilestoneID` and server `createdAt`. Records cannot be edited or deleted.
A current partner other than the student may approve a submitted Launch revision
on an active or completed project. Either reviewer can approve first. Both approvals must refer to the current revision before the student can progress.

Final sign-off requires supervisor approval of the current Landing revision and both approvals of the current Launch revision for the same student and project. It may be recorded on active or completed projects. A new
revision requires its own decision; an earlier proposal approval cannot authorize
sign-off after the proposal is replaced. Transactions recheck the current revision,
project assignment and prerequisites before creating the decision.

The student, assigned supervisors, assigned partners and scoped coordinators can
get decision receipts while their relevant project/cohort access remains valid.
Other students in the shared project cannot read another student's receipt. The app records progress in `projects/{projectID}/completionProofs/{studentID}`. Firestore rules verify up to four stages per write. A transaction adds the student to `signedStudentIDs` after both proposal approvals, all applicable stage approvals and partner sign-off on the supervisor-approved final revision. The project completes when every student qualifies. Reopening partner approvals retries interrupted completion checks.

Supervisors see the current partner decision in the submission review and under
Launch/Landing in Student progress → Milestones. Pending partner decisions are
shown separately from academic approval, with signer/date/note on recorded
receipts. The student stage header labels academic approval “Approved by
supervisor”; the separate partner card identifies partner approval or sign-off.


### Configured stage fields and student editing

Coordinator stage editors can mark each text/PDF field optional. Newly edited definitions store an explicit `isRequired` boolean; absent flags retain the legacy stage-specific form policy. The published template pinned to the project, indexed by the milestone's immutable `stageIndex`, determines the required fields. Existing placements keep their pinned version.

Configured submissions store ordered `fieldResponses: [{title, type, text}]`, matching the pinned definition exactly (1–8 fields, text up to 5,000 characters). Optional text can be empty. PDF slots have empty text; all PDF requirements use the stage's single encrypted PDF attachment. Required PDF slots require that attachment, while an all-optional PDF set may be omitted. Labels and types are preserved with each revision for history and review. Legacy summary text fields remain present for compatibility.

Students may edit a current submitted stage before approval, including while awaiting review or after changes are requested. Saving creates a new immutable revision linked by `previousSubmissionID`; earlier revisions and feedback remain visible. Either supervisor approval or an industry-partner approval of the current revision locks further editing unless the supervisor requests changes. A replacement proposal needs both approvals again. Submission transactions recheck the milestone and partner receipt, so an edit open during approval cannot save afterward. Review and partner decisions must still target the current revision.

### Shared profile photos

All four active roles can add, replace or remove their own photo through the
shared camera picker in Edit profile; name and email remain read-only. Role-specific
unsigned Cloudinary presets are `ufuq_student_avatar_unsigned`,
`ufuq_coordinator_avatar_unsigned`, `ufuq_supervisor_avatar_unsigned` and
`ufuq_partner_avatar_unsigned`.

Person avatars use the current account photo for the signed-in user and
`profilePhotos/{uid}` for other people. This projection contains photo metadata
only: it does not expose account email, roles or private student profile fields.
Active accounts may directly fetch a known UID's photo; collection listing is denied.
Replacement/removal writes the account and projection atomically. Owners of older
photos mirror their current metadata at the next successful sign-in. A missing photo,
failed image download or unavailable projection displays initials instead. Group and
organisation icons remain group/organisation identities.

### Horizon awards

On open or refresh, Awards combines owner-only achievement records with a read-only view of server-loaded projects and the student's own journey. No student writes an award. Derived awards depend on continued access to the records. The earliest known date wins per kind. Missing dates stay blank.

- Team collaborator requires an approved milestone on a multi-student project.
- Research contributor requires approval of Final Orbit (thesis and reflection).
- Milestone master requires a complete published journey with at least one applicable stage and all applicable stages approved.
- First project completed requires a complete published journey with both partner decisions.
- Industry experience uses the same completion check and requires an industry partner.

Cancelled projects are excluded. Awards never contribute skill evidence.


### Pre-placement support groups

`academicGroups/{groupID}` stores a title, creation time, cohort ID and a fixed three-person roster in student, supervisor and coordinator order. The student creates and names the group before placement. The cohort creator must still have coordinator scope. The original members can discover group metadata by membership. Reading the conversation requires current enrolment, assignment, supervisor participation and coordinator access. Messages and each participant’s own read position live in `messages` and `readStates` under that group. These groups never grant project access.

### Application cleanup without Cloud Functions

The publisher app reconciles applications when loading/refreshing its applicant
inbox and before sending another offer. It rejects submitted, reviewing and
shortlisted candidates once the actual accepted application count reaches the
placement capacity. Unanswered reservations do not count as accepted placements.
Unexpired offers remain valid until their own response deadline.

An unanswered expired offer is changed to Rejected by its owning active industry
partner only. Firestore validates expiry against server time, preserves immutable
application/offer fields, and requires the normal rejection event and unread
student notification in the same transaction. Any remaining reserved seat must be
released exactly once in that transaction. Legacy offers whose reservation was
already released do not decrement the counter again. Concurrent acceptance,
withdrawal and repeated cleanup cannot overwrite terminal states.

This uses no Cloud Functions or scheduler and requires no Blaze plan. It runs only
while the owning publisher opens/refreshes Applications or sends another offer;
it cannot update records while all clients are offline. Existing server deadline
checks still prevent late acceptance immediately. The expiry rejection rule change
must be deployed before the app can persist that transition.

## Industry partner contacts

Coordinators manage individual partner accounts in Industry partners → Partner Details. Each person registers separately and keeps their own identity. Confirm the contact’s work email and organisation before granting access. Eligibility uses the exact organisation name on the approved registration, independent of the editable partner profile. Accounts with multiple roles require administrator review.

- **Add contact** links another approved employee to the primary partner. Confirming the link also moves any existing postings and linked projects from that employee to the primary account. Matching names alone never grant access. An employee can belong to one managed team at a time.
- **Remove access** removes that employee from all organisation postings and projects, including completed workspaces. The account stays registered. The organisation keeps its work.
- **Transfer ownership** replaces the primary contact, retains other contacts and suspends the previous owner in the same transaction. Restoring the old account does not undo the transfer.
- **Deactivate account** suspends the account while preserving assignments for restoration.

The coordinator app writes a private `partnerMemberships/{uid}` record for each team member with the same `ownerID` and `contactIDs`. A single independent partner needs no record. Every posting stores the primary account as `publisherID` and additional employees as `contactIDs`. Newly accepted placements copy that team into `industryPartnerIDs`. Firestore checks both lists at creation and restricts team changes to coordinators. Organisation access includes drafts, applicants, CVs, offers, project workspaces and partner decisions. Private reviewer notes and private chats retain their individual permissions. Past decisions retain their original authors.

Publish the Firestore rules with the updated app. Contact management and project completion require no Cloud Functions. The coordinator writes an immutable `partnerOrganisationChanges/{changeID}` record, memberships, posting teams and project teams in one batch. Firestore checks the registrations, membership and permitted field changes. Coordinators can query postings by publisher, including drafts. Only projects in the coordinator’s authorised cohorts are included, so use a coordinator with access to all affected cohorts. The changes must fit in one batch. Earlier per-item grants require an explicit Add contact to join the organisation.

For existing accounts, preview `node tools/backfill-participant-identities.mjs --firebase-cli`.
After publishing the additive `participantNames` rules, apply with
`--apply --confirm=ufuq-afa76`. This copies only trusted display names and existing
photo metadata, including null for removed photos. It does not modify accounts,
roles, memberships or passwords. Rebuild the app and reopen group info afterward.
