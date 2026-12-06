# Backend permissions and teammate integration

2 December 2026. These rules are tested locally, not deployed. They cover the current shared models; they do not implement trusted workflow functions or turn unfinished screens into working services.

## Access matrix

All feature access requires an active `users/{uid}` record. Roles are read from that protected record, never from a client-selected role or arbitrary role claim. Users can get their own account even when inactive to diagnose sign-in failure.

| Collection | Reads | Client writes |
| --- | --- | --- |
| users | Own account only | Own displayName and server updatedAt only |
| studentProfiles | Owner; coordinator with trusted cohort grant | Owner student create; editable fields only afterward; no delete |
| coordinatorAccess | Own coordinator grant | None |
| opportunities | Published listings; own listings | Authorized publisher draft create/edit/delete only |
| applications | Owner; opportunity publisher after submission | Student draft create/edit/delete; owner withdrawal with an atomic event only |
| applicationEvents | Application owner/publisher | Atomic owner withdrawal event only |
| applicationReviews | Opportunity publisher only, never student | None |
| projects | Assigned students, supervisors, partners, coordinators; cohort-scoped coordinators | None |
| projectMemberships, milestones, progressSubmissions | Own student records in assigned project; assigned staff | None |
| submissionReviews | Same access as referenced submission | None |
| journeyTemplates | Published templates | None |
| users/{uid}/savedOpportunities | Owner | Owner student create/delete |
| users/{uid}/notifications | Owner | readAt only |
| users/{uid}/recommendations | Owner | dismissedAt only |
| users/{uid}/achievements | Owner | None |
| Any unmodelled collection | Denied | Denied |

Acceptance/capacity, project and milestone provisioning, application submission snapshots, opportunity publication validation, submission/review transactions, awards and notifications require authenticated trusted backend actions. Admin SDK bypasses rules: those actions must independently validate roles, assignment, allowed transitions, consent, uniqueness and capacity. Do not solve a denied transition by granting generic client writes.

## Sara: profile saves

An active student with an existing trusted `users/{Auth UID}` account can create their own `studentProfiles/{Auth UID}` on first use; no separate staff profile-provisioning flow is required. Create with `setData`, all required StudentProfile fields, and `FieldValue.serverTimestamp()` for updatedAt. The id must equal the Auth UID. Student ID (`studentNumber`), programme and cohortID must be nonempty strings (maximum 120, 200 and 200 characters respectively). These initial values are student-supplied, not staff-verified. Unknown fields are rejected.

After creation, id, studentNumber, programme and cohortID are immutable to the client; display the academic fields read-only in the UI. Profile deletion is denied, so students cannot reset this protection by deleting and recreating. Save later edits via `updateData`, changing only contactEmail, introduction, interests, skills, developmentGoal, cv, recommendationConsent and updatedAt. Use a server timestamp for updatedAt and the SkillCluster enum raw values. Required editable fields and CV metadata are validated on both create and update. Account roles/status still require existing trusted provisioning.

Coordinators receive trusted `coordinatorAccess/{uid}` documents containing `cohortIDs: [String]`. A coordinator role alone gives no global access. Publishers see submitted applicant snapshots, not private profiles.

## CV storage setup and upload contract

The new CV service uses the Firebase-authenticated cvFiles HTTP function and private Cloudinary raw assets. Configure its secrets and deployment using [Cloudinary CV setup](CLOUDINARY_CV_SETUP.md). The shared DocumentReference schema remains unchanged; storagePath is a logical identifier resolved by a server-only cvAssets record. This registry is covered by the default deny rule. Legacy Firebase Storage objects remain supported for owner downloads through the backend; their bucket and existing rules are unchanged.

- Upload a new PDF, maximum 10 MiB, to `cvs/{Auth UID}/{new UUID}`. Versions are immutable: no overwrites or client deletes, so a submitted CV cannot change underneath an application.
- Save profile `cv` metadata only after upload succeeds: `id` = UUID, `storagePath` = exact path above, `fileName`, `contentType` = application/pdf, `byteCount`, `uploadedBy` = UID, `uploadedAt` = completed upload timestamp. Then update profile updatedAt with a server timestamp.
- Use authenticated backend reads; the function checks active student ownership and proxies private PDF bytes. Never persist a signed delivery URL, public download URL or phone-local file URL as storagePath.
- If upload fails, keep the old cv metadata and show retry. If metadata save fails after upload, retry that save rather than reporting success or uploading repeatedly. Replacing a CV leaves the old immutable object for existing application references; cleanup needs a trusted reference-aware retention process.
- The owner can read their files. Reviewer delivery still requires a trusted endpoint verifying access to the exact submitted application snapshot, not permission to read every current/private student CV.
- The new backend validates PDF structure and size before uploading; malware scanning is not implemented. Legacy Storage rules check MIME metadata and size only. Firestore rules cannot prove an external asset exists; the backend registers the asset only after Cloudinary acknowledgement.

Sara can own a small `feature/profile-cv-upload` PR for file selection, uploading, retry/error state and metadata save. No local-only upload success and no sample content are needed while that is built.

## Required query shapes

Rules are not filters: callers must constrain their queries.

- Projects: `whereField(<role participant array>, arrayContains: uid)`; coordinator cohort lists: `whereField("cohortID", isEqualTo: assignedCohort)`.
- Student milestones/submissions/memberships: projectID == selected project AND studentID == uid. Assigned staff: projectID == assigned project. Do not load another student's milestones as a student.
- Discovery: status == published. Publisher dashboard: publisherID == uid.
- Applications: studentID == uid; publisher: opportunityID == own opportunity AND status in submitted/reviewing/offered/accepted/rejected/declined/withdrawn.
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
