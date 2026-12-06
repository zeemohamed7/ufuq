# Ufuq shared data contract

This is the initial prototype contract, not a deployed backend. Cloud Firestore is assumed; confirm this before implementing persistence. The Swift models have no Firebase SDK dependency. They describe records shared by all feature branches. Database adapters, authentication, rules and uploads are separate future work.

## Storage conventions

Use the collection names below verbatim. Each record's `id` equals its Firestore document ID; the repository layer must preserve and validate that equality. User IDs equal Firebase Auth UIDs. Use auto-generated IDs unless a deterministic key is specified below. Store dates as Firestore timestamps through the Firebase Codable encoder/decoder, not JSON date numbers. Use trusted server timestamps for audit events. Enum raw values are persisted strings: changing them requires a data migration.

| Collection | Swift model | Ownership and relationship |
| --- | --- | --- |
| users | UserAccount | ID = Auth UID; roles/status assigned by trusted staff |
| studentProfiles | StudentProfile | ID = student UID; private editable profile |
| opportunities | Opportunity | publisherID → users; supervisorID optional |
| applications | Application | studentID → users; opportunityID → opportunities |
| applicationReviews | ApplicationReview | Private reviewer notes; applicationID → applications |
| applicationEvents | ApplicationEvent | Append-only student-visible status history |
| projects | Project | opportunityID → opportunities; explicit participant IDs |
| projectMemberships | ProjectMembership | ID = applicationID; links accepted application to project/student |
| journeyTemplates | JourneyTemplate | Versioned seven-stage definitions by cohort |
| milestones | Milestone | projectID + studentID + stage identifies one stage instance |
| progressSubmissions | ProgressSubmission | milestoneID → milestones; immutable submitted revisions |
| submissionReviews | SubmissionReview | submissionID → progressSubmissions; assigned reviewer only |
| users/{uid}/savedOpportunities | SavedOpportunity | ID = opportunityID; studentID must equal uid |
| users/{uid}/notifications | AppNotification | recipientID must equal uid; recordID interpreted by destination |
| users/{uid}/achievements | EarnedAchievement | Server-awarded recognition with review evidence |
| users/{uid}/recommendations | OpportunityRecommendation | Private suggestions and reasons; optional consent |

Cohort IDs are stable programme/cohort keys initially configured by the team; no coordinator cohort-management UI is assumed yet. Opportunity organizationName is display text, not an organization permission boundary.

## Lifecycle rules

- All opportunities are placements/internships; there is no opportunity `type` field.
- Opportunities: draft → published → closed. Drafts can have missing dates/capacity. Publishing requires nonempty title/description/eligibility/location, positive capacity, valid start/end/deadline ordering and an authorized publisher.
- Applications: draft → submitted → reviewing → offered → accepted or declined. Submitted/reviewing applications may be rejected; students may withdraw before acceptance. Offer acceptance means the student has accepted the provider's offer, not simply that the provider selected them.
- On submit, require consent and snapshot the shared profile and CV version. Do not expose the whole private profile to publishers. Enforce one application per student/opportunity using a deterministic ID or a transactional uniqueness record; do not rely on a UI check.
- On acceptance, create membership exactly once in a trusted transaction, enforce opportunity capacity, and assign a project plus a seven-stage milestone set. Group members may share a project but have individual milestones and submissions.
- Milestones: upcoming → inProgress → pendingReview → approved or changesRequested. Revisions return to pendingReview. Only assigned reviewers approve. Exempt stages require an exemption reason and are excluded from progress.
- Each submitted revision preserves its prior version and feedback. Draft submissions have nil submittedAt. Reviews are separate append-only records. A review approval and milestone update must be atomic and must refer to the current submission.
- Progress counts approved applicable stages only. All-exempt/empty journeys display “No applicable stages”, not 100%. Never derive approval from a checklist or uploaded file.
- Published templates are immutable. Editing creates a new version. Existing projects keep their referenced version unless an explicit migration is approved; their instantiated milestone instructions/deadlines remain stable.
- Achievements require defined criteria and reviewed evidence. Client screens cannot award them. Recommendations never make application decisions.

These rules are requirements for the service layer and backend rules/functions; Codable structs alone do not enforce them.

## Firebase access boundaries

Use Firebase Authentication for identity and Firestore for app records. Enforce permissions with deployed Firestore Security Rules and trusted backend actions; hiding buttons is insufficient.

Students can edit their own profile and drafts and view their own applications/project records. Verified publishers manage their own opportunities and review applications to those listings. Supervisors and partners access only assigned projects. Coordinators access only their assigned cohorts; this scope must be represented in trusted claims or a protected access collection before deployment.

Keep applicationReviews separate: a student-readable document must never contain private reviewer notes. A publisher reads the submitted snapshot, not arbitrary student profiles. Protect role changes, offer acceptance/capacity, review approvals, template publishing and achievement awards. Notifications are created by trusted event handling; recipients update readAt only. No rules are deployed by this package.

## Cloudinary and documents

Cloudinary stores pictures; Firestore stores CloudinaryImage metadata (publicID, secureURL, version, dimensions). publicID is needed to replace/delete assets. Perform signed uploads/deletion through a trusted service; never bundle the Cloudinary API secret in the app. A URL is not an access-control mechanism: private evidence pictures require an authenticated delivery strategy before use.

CVs and evidence documents use DocumentReference with a private object path. Proposed storage is Firebase Storage, pending team confirmation. Do not upload private CVs into public Cloudinary picture storage. Resolve authorized temporary access in the storage service. Submitted CV/evidence objects must remain immutable while referenced; replacement creates a new object. Validate content type and file size in both client and backend.

## Feature boundaries

Sara owns profile/CV; Shahad owns discovery/saved/notifications; Dana owns applications/milestones; Widad owns reviews/coordinator structures; Zainab owns posting/projects/achievements. Sara and Zainab share recommendations. Models remain shared: propose field changes in a small PR and merge before dependent screen work.

The initial structures cover the main feature contracts. Meetings, discussion messages, course plans, blocker escalation and provider AI-ranking records need their own agreed contracts when those flows are implemented. No live AI service, credentials, network clients or sample personal records are included.

## Assigned supervisor display names

`projects/{id}.supervisorNames` is an optional map from assigned supervisor UID to
`users/{uid}.displayName`. This display-only snapshot is written by trusted admin
provisioning; students still cannot read other users' account documents or write
project records. Legacy projects decode without it. The app only displays entries
whose UID is still in `supervisorIDs`.

Populate this snapshot through trusted admin tooling using Firebase Application
Default Credentials. Validate each assigned user's ID, active status and supervisor
role, and copy only `displayName`. Replace the map when assignments or names change;
this is a snapshot, not an automatic synchronization. Pull to refresh the app afterward.
No security-rule deployment or supervisor assignment change is required.
