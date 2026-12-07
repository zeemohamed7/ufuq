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
motivation, experience, submission date and CV preview. Publisher decisions remain
unimplemented. The publisher cannot read private student profiles or drafts.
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
