# Backend permissions and teammate integration

13 December 2026. These local rules are tested in the Firebase emulators and are not deployed by this change. They cover the current shared models; unfinished screens remain outside scope.

## Access matrix

All feature access requires an active `users/{uid}` record. Roles are read from that protected record, never from a client-selected role or arbitrary role claim. Users can get their own account even when inactive to diagnose sign-in failure.

| Collection | Reads | Client writes |
| --- | --- | --- |
| users | Own account; application-linked industry partner get; active coordinator get/list partner accounts and verify missing academic onboarding candidates | Owner displayName with directory sync; scoped academic role grant; approved partner account creation; audited partner-only account suspension/restoration |
| studentProfiles | Owner, application-linked industry partner get only, coordinator may verify absence | Owner student create/edit, scoped coordinator creation or first-enrolment cohort correction within an atomic grant |
| publisherApplicantAccess/{partnerID}/students | Active owning partner get only | Partner writes an application reference validated against its current ownership, student, status and consent |
| industryPartnerRegistrations | Applicant get own; active coordinator get/list | Auth owner create pending request, correct pending contact/company details, and record one-time verified-email proof; atomic coordinator review only |
| industryPartnerProfiles | Own active partner or coordinator get | Matching atomic coordinator onboarding create only |
| industryPartnerRegistrationReviews | Coordinator get | Matching atomic coordinator onboarding create only |
| partnerAccountAccessOperations | Active coordinator | Immutable create with matching atomic partner-only account status transition |
| coordinatorAccess | Own coordinator grant | Atomic cohort creation may append only the newly created cohort ID |
| universityAccounts | Coordinator direct get by exact normalized email when coordinator access exists; no list | None; trusted university registry administration only |
| academicAccountRegistry, academicAccountLookup | None; legacy migration sources are denied to clients | None |
| academicAccountManagement | Coordinator direct get only in an assigned active cohort; no list | Atomic onboarding create/update and owner displayName sync only |
| academicDirectory | Scoped cohort coordinator; owning academic account | Atomic grant create; owner display-name sync only |
| academicDirectorySync | Owner get only | Atomic academic grant create/update only |
| academicAccessGrantOperations | Coordinator with access to the recorded cohort | Immutable create only with the matching atomic academic access transaction |
| cohortCreationRequests | Creating coordinator get | Immutable create only with the matching cohort/access-scope transaction |
| cohortNameReservations | Coordinator for the reserved cohort | Atomic create/delete only; updates denied to preserve unique keys |
| programmes | Active users | None |
| cohorts | Active users within cohort/student/supervisor scope | Scoped atomic coordinator create/update only; programme and creator remain immutable |
| studentEnrollments | Student owner; coordinator with cohort access | Student grant creates enrolment. Scoped coordinators may revoke or explicitly restore eligible members |
| supervisorParticipations | Supervisor owner; coordinator with cohort access | Supervisor grant creates participation. Scoped coordinators may revoke or explicitly restore eligible members |
| opportunities | Published listings, partner-owned listings and closed listings for offer holders | Active industry partner owners can create, edit, delete and publish drafts and close published listings |
| applications | Owner and owning industry partner after submission | Student draft create/edit/delete and validated submission; owner withdrawal with an atomic event; owned-listing publisher review/shortlist/offer/reject with matching atomic event and notification |
| applicationEvents | Application owner/publisher | Atomic matching submission, withdrawal or publisher decision event only |
| applicationReviews | Note author with industryPartner role and current listing ownership only | Author create/edit note text only; immutable identity/createdAt; server updatedAt; no delete |
| projects | Assigned students, supervisors, partners, coordinators; cohort-scoped coordinators | Cohort coordinator may change only supervisorIDs through a matching atomic assignment operation; an assigned project reader may set only the organization-name display projection to the linked listing's validated value |
| projectSupervisorAssignmentOperations | None | Immutable create only with a matching cohort-scoped project assignment change |
| projectMemberships, milestones, progressSubmissions | Own student records in assigned project; assigned staff | None |
| submissionReviews | Same access as referenced submission | None |
| partnerProjectDecisions | Individual receipt gets by the student, assigned project staff and scoped coordinator; other students denied | Assigned partner creates an immutable decision for the current Launch/Landing revision only; cannot update academic status |
| journeyTemplates | Published templates | None |
| users/{uid}/savedOpportunities | Owner | Owner student create/delete |
| users/{uid}/notifications | Owner | Matching atomic publisher-decision notification create; recipient readAt only |
| users/{uid}/recommendations | Owner | dismissedAt only |
| users/{uid}/achievements | Owner | None |
| Any unmodelled collection | Denied | Denied |

Acceptance/capacity, project and milestone provisioning, opportunity publication validation, milestone submission/review transactions, awards and other notifications require authenticated trusted backend actions. Application submission and publisher decisions use narrowly validated Firestore transactions; publisher decisions must atomically include the immutable event and fixed-content student notification. Admin SDK bypasses rules: those actions must independently validate roles, assignment, allowed transitions, consent, uniqueness and capacity. Do not solve a denied transition by granting generic client writes.

## Sara: profile saves

An active student with an existing trusted `users/{Auth UID}` account can create their own `studentProfiles/{Auth UID}` on first use; no separate staff profile-provisioning flow is required. Create with `setData`, all required StudentProfile fields, and `FieldValue.serverTimestamp()` for updatedAt. The id must equal the Auth UID. Student ID (`studentNumber`), programme and cohortID must be nonempty strings (maximum 120, 200 and 200 characters respectively). These initial values are student-supplied, not staff-verified. Unknown fields are rejected.

After creation, id, studentNumber, programme and cohortID are immutable to the client; display the academic fields read-only in the UI. Profile deletion is denied, so students cannot reset this protection by deleting and recreating. Save later edits via `updateData`, changing only introduction, interests, skills, developmentGoal, cv, recommendationConsent, githubURL, linkedInURL and updatedAt. Contact email is immutable after creation. Use a server timestamp for updatedAt and the SkillCluster enum raw values. Required editable fields and CV metadata are validated on both create and update. Account roles/status are normally developer-managed. The only academic exception is an active coordinator's rules-validated transaction for a UID whose immutable registry entry permits that exact academic role; the transaction also validates cohort scope and matching records.

Coordinators receive trusted `coordinatorAccess/{uid}` documents containing `cohortIDs: [String]` and optional `programmeIDs`. A coordinator role alone gives no global access. New cohort creation appends only the newly created cohort to that coordinator's access record in one transaction. Student enrollment and supervisor participation are distinct records; participation does not assign a supervisor to a project. Publishers see submitted applicant snapshots, not private profiles.

## CV storage setup and upload contract

CVs upload directly to Cloudinary with the configured unsigned PDF preset. No
Render or Firebase Functions backend is involved. See [Cloudinary CV setup](CLOUDINARY_CV_SETUP.md).
The app validates PDF bytes, generates a new immutable path, awaits Cloudinary,
and only then saves profile metadata with a versioned HTTPS downloadURL.

CV links are accessible outside the app to anyone holding them. Owner-only
Firestore permissions protect profile records, not the Cloudinary PDF. The
checked-in rules constrain links to the configured cloud and exact owner/ID path;
they do not prove external file ownership or content. Preset limits must enforce
PDF format and 10 MiB maximum uploads. No API secret is embedded in the app.

If profile save fails, retain the uploaded metadata for retry. Replacements preserve
earlier versions referenced by submitted applications. Legacy private Firebase
Storage reads continue to use existing rules and require the old bucket to exist.

## Required query shapes

Rules are not filters: callers must constrain their queries.

- Projects: `whereField(<role participant array>, arrayContains: uid)`; coordinator cohort lists: `whereField("cohortID", isEqualTo: assignedCohort)`.
- Student milestones/submissions/memberships: projectID == selected project AND studentID == uid. Assigned staff: projectID == assigned project. Do not load another student's milestones as a student.
- Discovery: status == published. Publisher dashboard: publisherID == uid.
- Applications: studentID == uid; publisher: opportunityID == own opportunity AND status in submitted/reviewing/shortlisted/offered/accepted/rejected/declined/withdrawn.
- Profile: direct document get by UID; coordinators filter cohortID to one granted cohort.
- Events/reviews: query by the authorized applicationID/submissionID. Journey templates: query publishedAt != null.
- Own saved/notifications/recommendations/achievements: query the user-scoped subcollection.

Compound queries may require indexes; commit indexes prompted by actual screen queries. Permission denial and missing-index errors must not be displayed as empty results.

## Test and deploy

```sh
cd Tests/FirebaseRules
npm test
```

Runs only the `demo-ufuq` local Firestore and Storage emulators. Emulator tests cover identity escalation, profile protected fields, participant queries, student separation, cohort grants, application confidentiality, server-only workflow writes, CV metadata and immutable private uploads. Ufuq simulator build also passed with FirebaseStorage linked.

After review, run from the repository root with the actual project ID:

```sh
npx --prefix Tests/FirebaseRules firebase deploy --only firestore:rules,storage --project YOUR_FIREBASE_PROJECT_ID
```

This command changes deployed permissions; it has not been run. Keep firebase.json and both rules files together. Existing account/profile/project records must conform to docs/DATA_MODEL.md; no production records are seeded by these tests.

## CV link deployment on 7 December 2026

The CV downloadURL validation was deployed to ufuq-afa76 as a scoped patch to the
then-current live rules. Existing live permissions, including projects/{id}/studentDisplay,
were preserved. The exact candidate passed the local CV permission tests.
The repository also contains application withdrawal and draft-read changes that
were not included in this deployment. Reconcile a full rules deployment with the
current live release before publishing those changes; the supervisor studentDisplay grant has now been reconciled into the local source.

## Application permission deployment on 7 December 2026

The missing-document get needed by first-draft transactions and the owner-only
atomic withdrawal/applicationEvents rules were deployed as an application-only
patch to the current live release. CV link validation and the existing supervisor
studentDisplay read permission were preserved. All 27 rules tests passed against
the exact candidate, including transaction creation, cross-account denial, forbidden
status changes and immutable withdrawal events. Final submission remains a trusted
backend operation; no general client status-update permission was added.

## Rule-enforced application submission

See [Application submissions](APPLICATION_SUBMISSIONS.md). A narrow new-or-draft
to submitted transaction is validated by Firestore rules with a matching immutable
event, current snapshot, CV, eligibility declaration, consent and server deadline.
The submission rules were deployed and verified on 8 December 2026 after all
32 candidate permission tests passed. The publisher inbox index was created separately and verified READY. Existing staff decisions and other protected transitions remain closed
to clients. Publisher Applicants displays only non-draft snapshots for owned listings.

## Current applicant profiles

Industry partners may get the current `studentProfiles/{studentID}` and
`users/{studentID}` documents only through a validated
`publisherApplicantAccess/{partnerID}/students/{studentID}` application reference.
The reference cannot grant authority itself: every read revalidates the partner's
active role, listing ownership, submitted consent, and a non-draft/non-withdrawn
application. Unrelated profiles, collection lists and partner profile/account
writes remain denied. Ownership changes, withdrawal or removing consent revoke
access even if the reference remains. Published and closed listings are supported.

Firestore reads expose whole documents, not selected fields. Linked partners can
therefore read the account/profile fields, including academic identity fields,
although the UI displays only name, programme, introduction, interests, skills,
development goal, contact email and current CV. This is applicant-scoped access,
not a public profile directory. Application snapshots and their submitted CVs
remain immutable and independent of subsequent profile edits.

The applicant profile permissions were deployed to `ufuq-afa76` on 11 December
2026 as an addition to the existing live rules. Opportunity cover-image rules
merged from main were not included in that deployment. The combined local suite
passed 59 rules tests, including five applicant-profile access and revocation tests.

Partner onboarding rules were deployed to `ufuq-afa76` on 12 December 2026; see [IP_ONBOARDING.md](IP_ONBOARDING.md).

Two narrow role-provisioning exceptions are rules-validated and transaction-bound: approved industry-partner registration and developer-registry-backed academic access. All other client role writes remain denied. Academic onboarding and cohort management use Firestore transactions; no Cloud Function is used for these workflows.


## Profile-photo deployment on 25 December 2026

Deployed owner-only student/coordinator avatar updates to `ufuq-afa76` at
00:34 Bahrain time. The baseline was the exact live release from 24 December
17:38 (`e5b17f38-0db2-4fed-832f-d99911819311`). Existing review,
opportunity-closure, account, application and project permissions were retained.
A shared Cloudinary JPEG validator preserves the original cover checks while
avoiding Firebase's compiled rules size limit.

The tested and verified published ruleset is
`28999b67-efe0-4357-87f8-59d2eff8f09b`, SHA-256
`6dd298b3c2fb10566d965b621d7021fd47bb79d0dd7930e4d9364d9368674eca`.
All 14 avatar and opportunity-posting permission tests passed against that exact
candidate. The source fetched after release matched it exactly.

This was a scoped patch to the live baseline, not a whole-branch rules deployment.
Local CLP publication-notification changes were not included. Reconcile the
current live rules again before deploying the full branch rules file.


## Profile deletion and descriptions on 25 December 2026

At 00:47 Bahrain time, deployed owner-only photo deletion and coordinator
`introduction` updates to `ufuq-afa76`. The baseline was the existing live avatar
release `28999b67-efe0-4357-87f8-59d2eff8f09b`. All other live permissions were
preserved. Common image dimension checks and implicit map/string validation
keep the equivalent image policy within Firebase's compiled-size limit.

The published ruleset is `a1d52e82-4f89-448e-9d02-663cbb16151a`, SHA-256
`4d40360ab2e592a4ea9c1ace903d44ba6e4424662f832fe6db7604ee1c38eaef`.
All 16 owner-profile and opportunity-posting permission tests passed against
the exact candidate. The fetched release source matched it after publication.
This remains a scoped live patch; unrelated branch CLP notification changes
were not deployed.


### Partner proposal approval and final sign-off (26 December 2026)

Assigned active industry partners may get only the current submitted Launch and
Landing `progressSubmissions` and corresponding `launchProposalPDFs`. This is a
narrow exception to the older submission access matrix above; submission listing,
private reflections, Thesis evidence and academic `submissionReviews` stay denied.
Target student membership and active enrollment are checked on evidence reads and
decision writes. Decisions preserve the student, exact revision, signer and server
time. Final sign-off additionally checks academic Landing approval and partner
approval of the same student's current Launch revision. Decisions never write
milestones, project completion or achievements. See `DATA_MODEL.md` for the fields.
Local emulator validation does not deploy these rules or change live permissions.


### Stage field validation and editing locks

The immutable-submission create policy resolves configured requirements from the project's pinned template and immutable milestone `stageIndex`. Explicit required/optional flags apply per text/PDF field; clients cannot override them. Submitted labels, types, count and bounded text must match the template; required PDFs retain encrypted-file validation. Older templates without explicit flags retain legacy validation.

Students can create a linked revision while awaiting review or after requested changes. Submitted records cannot be updated or deleted. A supervisor-approved milestone or a partner decision for its current submission blocks a further revision. Client transactions read both approval sources; server rules enforce the same lock. Approval of an obsolete revision is rejected. These rules require deployment before the new form/editing flows work live.

Prerequisite checks use actual supervisor feedback, independently of revision count. A validated `feedbackRecorded` marker persists across new revisions; legacy pending revisions can use the prior submission’s review. Students cannot forge this marker or unlock later stages simply by editing an unreviewed submission.


Exact review reads use the existing record’s `submissionID` for legacy compatibility; when no review exists, `submissionReviews/{submissionID}` is authorised through that immutable submission. This lets an authorised student or assigned academic reviewer check for feedback during revision saves without a null-resource error. Review-list queries retain record-based scope checks; industry partners and unrelated students cannot read academic reviews or use missing-review checks to bypass those boundaries.


## Live baseline reconciliation on 26 December 2026

The local Firestore rules now start from the active `ufuq-afa76` release
`26052e08-f780-45e9-bf12-51b3c0591765`, updated at 19:15:31 Bahrain time.
The fetched baseline SHA-256 is
`c1b1b077966ef1caff7bcdfbf4afd7386fa9e257af02b0c99b2af79d22afb456`.
Partner decisions, configured optional fields, pre-approval revisions and missing-review reads were merged into that baseline. Existing live helpers, nullable-reviewer support, requested-change lists and verified-skill approvals were preserved; all other original top-level rules/functions were checked byte-for-byte against the fetched source.

Firebase's compiler test endpoint accepted the combined source with no issues; this did not create or update a release. The full local permission suite passed 203 of 204 tests. The discussion-listener revocation test timed out both on the merged candidate and, in isolation, on the unchanged live baseline. No permissions were deployed by this reconciliation.

### Profile identity editing

Self-service profile updates cannot change account display names or emails, or a
student profile's contact email. Coordinator descriptions remain editable without
renaming the account or rewriting academic directory projections. Registry-backed
account provisioning remains separate from profile editing.

### Photo-only avatar lookups

`profilePhotos/{uid}` allows direct reads by active signed-in accounts, and denies
collection listing and anonymous/suspended reads. Each document contains only
`avatar` (validated Cloudinary metadata or null). Only its active owner may create
or update it, and the value must equal `users/{uid}.avatar` after the write.
Upload/replacement/removal uses an atomic batch; legacy owners may mirror an
already saved photo without modifying their account. Clients cannot delete the
projection, forge another UID's image, or include names, emails, roles or other
fields. Existing private-account read boundaries remain unchanged. Older photos are mirrored when their owner next signs in.

Profile-photo deployment reconciliation (27 Dec 2026): compared with live release
`84fd26c9-2b76-4685-940f-c969b46c42c0` (15:20 Bahrain). Kept the live project
shared-file permissions and unrelated permission behavior; added the photo
projection and pending profile/submission policies. Equivalent shared lookup
helpers keep the compiled executable under Firebase’s size limit. Expanding
those helpers reproduces the tested pre-compaction rule expressions exactly.

### Preparing a deployable rules copy

The full rules exceed Firebase's 256,000-byte compiled-executable limit when
published with descriptive internal function names. Keep editing the readable
`firestore.rules`. The local preparation tool shortens only function declarations
and calls, preserves quoted strings, map methods and comments, and verifies that
reversing the aliases reproduces the source byte-for-byte. The deployment copy
includes the reversible name map in its header. No access conditions are removed.

After reconciling current live permissions and running the permission tests:

```sh
node functions/prepare-firestore-rules.cjs /tmp/ufuq-firestore-deploy.rules
firebase deploy --only firestore:rules --project ufuq-afa76 --config /tmp/ufuq-firestore-deploy.rules.firebase.json
```

This generated configuration deploys only Firestore rules. It does not deploy
Storage rules, indexes, or Functions. Test the prepared copy using
`UFUQ_FIRESTORE_RULES_PATH=/tmp/ufuq-firestore-deploy.rules` as well as the readable
source. The existing enrolment-revocation message-listener timeout reproduces on
the unchanged live baseline; direct permission-revocation checks remain tested.

Verified deployment: 27 Dec 2026 at 20:13 Bahrain, ruleset
`188e3b29-c5a5-4b96-85ae-da84c898d4dc` in `ufuq-afa76`.
The retrieved deployed source matches the generated deployment copy's SHA-256
`66895c4463c98b3b58b3f05459afcd4fa78bb234f00aac7897fedff7eac05ea8`.

### Single-programme coordinator assignment

A trusted administrator sets `coordinatorAccess/{uid}.programmeID` and the cohort IDs for that programme. Coordinators cannot change this assignment themselves. Academic management, cohort creation/updates, template drafts/publication and cohort-scoped project access must match both the programme assignment and an explicit cohort grant. A stale foreign cohort ID does not grant access.

For existing records, the first legacy `programmeIDs` entry is the assigned programme; cohort-only records resolve the programme of their first granted cohort. A single-cohort legacy grant remains valid for that cohort. Migrate legacy records to an explicit `programmeID` and remove foreign cohort IDs using trusted administration. Reassignment takes effect through backend permission checks. The synthetic coordinator is assigned ICT; other programme records remain available to their own participants.

### Live reconciliation and coordinator deployment · 31 December 2026

Deployed to `ufuq-afa76` at **02:01:01 Bahrain**. Active ruleset: `c9a16f46-6054-4c48-9619-90c4106744fb`. Verified the active release by reading it back and matching its source SHA-256: `9b5578ea1cb2efff24682e7287f6c1d7f6bb1d32f616813fdfd6ccebca93d7d9`.

Baseline was the live ruleset `6d240be3-342b-4dd4-8944-b587e61560ca` (SHA-256 `ad2433d4f51f193fe9e4ab3246353586d43dfa6f27a93c3e855a6482ee7585fe`). Preserved its newer blocker-event and partner-decision notification permissions, approved-proposal prerequisites, revision behavior and completed-project partner approval support. Permission-token comparison confirmed that changes outside the reviewed coordinator programme/access helpers and equivalent group-leave evaluation ordering were absent.

Validation: Firebase compilation accepted the candidate; **87 targeted deployment-source tests passed**, covering programme isolation, grant reassignment, cohort provisioning, membership activity and notifications. The full reconciled-source run passed **243 of 247 tests**. The same four proposal/reflection/sign-off tests also failed against the unchanged live baseline (58/62 in the affected files); those fixtures assume the older submission contract. They were not used to weaken the current live checks.

The first release update exceeded Firebase's 256,000-byte compiled-executable limit. The successful deployment copy retained short function aliases and shortened only collision-checked function parameters/local variables. Normalized permission tokens matched the tested candidate exactly. The readable repository source remains separate from the deployment copy; function-only preparation is insufficient for this larger release. Firestore rules only were published; Storage rules, indexes, Functions and application data were not deployed or reset.

### Chat participant identities · 31 December 2026

At 17:18 Bahrain, added only the `participantNames/{uid}` direct-get projection to
live ruleset `a4507ef5-1107-4997-9b65-16a3b3d8888d`. Removing the new match block
from the deployment candidate reproduces the fetched live source byte-for-byte.
The active release was read back and verified as ruleset
`f987a3d4-880e-408c-b1d7-b29f9cff3703`, SHA-256
`9defd39a5efea0ff761dea3bd7fb8da392cb90d519f423f3434e31fcedd88920`.

The projection contains only the trusted account display name. Active accounts may
get a known participant's name; collection listing, unauthenticated/suspended reads,
impersonation, extra fields, other-user writes and deletion are denied. Existing
photo permissions and all other live permissions were preserved. The exact deployment
source passed all 12 name/photo rules tests; the simulator build and eight seed
validation tests also passed.

Backfilled 25 existing account name/photo projections using
`tools/backfill-participant-identities.mjs`. Only names and existing photo metadata
were copied; missing photos remain null and render name initials. Account records,
roles, passwords, project membership and registrations were not changed. Storage,
indexes and Functions were not deployed. Visual acceptance in the rebuilt app remains
a separate check.

Hosted verification matched all 25 projections to their account records. A real
Maha session successfully read Sara's and Eng. Fatima's name/photo projections;
a read of Sara's private account remained denied. No hosted accounts had uploaded
avatars at verification time, so initials are the expected current presentation.
