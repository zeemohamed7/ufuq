# Application submission

Students review their application, confirm eligibility and explicitly consent to
sharing their profile and CV with the opportunity publisher. Submit application
runs a Firestore transaction. No additional hosted function or billing upgrade is
required for this transition.

The transaction reads the application, current opportunity, student profile and
account before writing. It rejects a changed draft or changed reviewed profile/CV.
It snapshots display name, programme, skills and the exact saved CV metadata.
It writes status submitted, eligibilityConfirmed true, consentedAt, submittedAt
and updatedAt, plus an immutable applicationEvents/{applicationID}_submitted event.
Server timestamps are used. Existing draft creation dates are preserved.

Firestore Security Rules independently require an active student, deterministic
owner/listing ID, published opportunity, future deadline when present, a nonempty
motivation of at most 250 words/10000 characters, experience at most 10000
characters, current snapshot fields, required valid CV metadata, eligibility
declaration and consent/submission timestamps. getAfter requires the matching
event and status transition to commit atomically. The only new status transition
is new or draft to submitted. Students cannot grant offers, acceptance, review
decisions, project membership, roles or achievements.

The app acknowledges success after the transaction and server status refresh.
Retries against an already-submitted record do not create another application
or event. Other terminal states cannot be resubmitted through this flow. If the
write is acknowledged but the refresh fails, the app asks the student to retry
or refresh My applications to confirm status.

The industry partner Applicants tab queries submitted/non-draft records only
for listings that account owns. It shows the immutable applicant snapshot,
motivation, experience, submission date and CV preview. Status and opportunity
menu filters plus search narrow the inbox. Publishers can mark submitted records
under review, shortlist submitted/under-review applicants, and offer or reject submitted/under-review/shortlisted applications. The
publisher cannot read student drafts. “View applicant profile” loads the current
account and student profile through an application-scoped, rules-validated reference.
It shows name, programme, bio, interests, skills, development goal, contact email
and current CV. The originally submitted snapshot/CV metadata remains unchanged.
New Cloudinary CV links are publicly retrievable by link holders as previously
agreed. Legacy Firebase CV objects remain owner-only until a separate authorized
delivery mechanism is provided.

## Rollout and checks

The scoped submission rules were deployed and verified on 8 December 2026,
preserving live supervisor and CV permissions. The applications opportunityID/status
index was created and verified READY for the publisher inbox. Rebuild/run the latest app before live submission so it sends the
required eligibility declaration and atomic submission event.

Model tests cover required fields, word count and deadline validation. Emulator
tests cover new and draft submissions, consent/eligibility, required CV, forged
snapshots, deadlines, atomic events, duplicate attempts, ownership, immutable
records and publisher visibility. Build the Ufuq scheme for an available simulator.

Firestore rules cannot fetch Cloudinary to prove the PDF exists or inspect its
contents. They validate that the submitted CV equals the saved profile metadata
and satisfies the metadata contract. Eligibility confirmation is a student
declaration, not staff approval or independently verified academic eligibility.
Capacity enforcement belongs to offer acceptance rather than application submission.

The submitted snapshot copies the CV map directly from the profile document read
in the transaction. Re-encoding its decoded Swift model can change timestamp
precision and fail the rules' exact comparison with the saved profile CV.

## Publisher decisions and student notifications

The client re-reads application status, update timestamp and opportunity ownership
inside a Firestore transaction. The publisher must own a published or closed
listing, cannot review their own application, and cannot alter the submitted
snapshot, statement or identity. Offers require a valid submitted CV. Offered and
final applications cannot receive another publisher decision through this flow.

A decision updates only status/updatedAt and creates an immutable audit event and
student notification together. Both use `{applicationID}_{newStatus}` as their ID;
all timestamps are server timestamps. Firestore rules independently enforce the
transition, actor, fixed message and matching atomic records. Retrying an already
saved decision verifies the matching event and does not notify twice.

Students see an unread badge on the bell and a paginated notification list. Opening
an application notification loads the saved application status and marks the
notification read; refresh retrieves the latest list. These are in-app
notifications, not operating-system push notifications. Recipients may change only
readAt. Offer acceptance and capacity/project provisioning remain separate work.

The publisher-decision and notification rules were deployed to `ufuq-afa76` on
11 December 2026, preserving live opportunity publication rules and restoring
validated application submission permissions. The combined rules passed all 44
emulator tests. Rebuild the app before testing the new screens against the live
database. Emulator fixtures never create running-app demonstration records.

## Shortlisting

`shortlisted` is an active, withdrawable application status. Publishers can shortlist
submitted or reviewing applications, then offer or reject them. Shortlisting saves
status, an immutable event and a student notification atomically. The applicant
filter includes Shortlisted. The shortlist permissions were deployed to
`ufuq-afa76` on 12 December 2026, with all 60 rules tests passing. Existing live
permissions were preserved; unrelated cover-image changes were not deployed.
Clients must support the new status before reading shortlisted applications.

## Private reviewer notes

The review screen saves an editable private note in `applicationReviews`, separate
from student-readable application snapshots, events and notifications. Only the
industry partner author with current listing ownership can read or write it.
Student applicants, unrelated partners and staff roles alone cannot read it.
Draft/self applications and draft listings are excluded; closed listings and
application history remain supported. Changing ownership or revoking the author's
role immediately denies subsequent access. No student notification is sent.

New note IDs are `{applicationID}_{reviewerID}`. Text is limited to 5,000 characters
and can be cleared; deletion and identity/creation-date changes are denied. Saves
use server updatedAt timestamps and acknowledge success only after the server
responds. Existing-note transactions detect competing edits. A single legacy note
with the same author/application can be updated while retaining its original ID
and createdAt. Duplicate legacy notes require reconciliation; records lacking a
reviewerID require a trusted author backfill and are not exposed by the new rules.

Private-note rules were deployed to `ufuq-afa76` on 12 December 2026 and verified
against the active release. All 77 combined rules tests passed, including the live
onboarding/edit tests from the other branch. Existing live permissions were
preserved. Future scoped deployments must continue preserving the IP-onboarding
and pending-registration editing rules, which are on a separate feature branch.
