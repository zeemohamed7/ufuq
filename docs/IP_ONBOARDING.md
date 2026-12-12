# Industry partner onboarding

Branch: `feature/ip-onboarding`. Registration and review permissions were deployed
to `ufuq-afa76` on 12 December 2026. This flow uses Firebase Auth and Firestore;
no Cloud Function or Blaze upgrade is required.

## App flow

Sign in → Sign up as an industry partner → contact name, work email, organisation,
job title, optional phone/HTTPS website, organisation description and password.
Firebase Authentication creates the identity. The app then creates the owner's
`industryPartnerRegistrations/{uid}` request with status `pending` and sends a
verification email. Passwords are never stored in Firestore. A failed Firestore
save can be retried using the same Auth identity; unfinished signup can be resumed
on sign-in or relaunch. Submission success requires server acknowledgement.

Pending and rejected applicants have no `users` record, roles or workspace access.
They can view their own request, verify their email, check status and sign out.
Students and staff still use provisioned accounts. Existing active accounts retain
their assigned roles. Session restoration reads access from the server.

After following the verification email, the applicant taps Check registration
status. Auth reloads and refreshes its token; the app records emailVerifiedAt only
if Firestore validates the token's email_verified claim and matching request email.
The owner cannot forge this proof on signup, modify it afterward or change review
fields. This records verified ownership at that point, not an ongoing mirror of
all future Firebase Auth account changes.

Coordinator Overview → Partner registrations → review contact/company details →
Approve or Reject. Approve is disabled until verification proof is recorded.
Rejection requires a reason. Pending requests come from Firestore; no demo records
are used. The four tabs per role are unchanged.

## Scoped role-management exception

On 12 December 2026 the user explicitly overrode AGENTS.md's prohibition on client
role grants **for IP onboarding only**. This does not authorize client role writes
for other features. Approval uses a Firestore transaction independently validated
by server-side security rules; client-selected roles are not trusted.

The rules require an active coordinator, forbid self-review and require a pending
request. Approval requires email verification proof and atomically creates all of:

- `users/{uid}` with exactly roles `[industryPartner]`, active status, matching name/email and server timestamps;
- `industryPartnerProfiles/{uid}` with matching submitted company/contact metadata;
- the approved request, reviewer and server review timestamp;
- an immutable `industryPartnerRegistrationReviews/{uid}` audit.

A matching atomic rejection updates only the request and audit and does not create
an active account. Partial writes, extra roles, changed signup details and replacing
existing account/profile/audit records are denied. Reviewer role/status is checked
at commit time. The client re-reads the pending request in its transaction and treats
an already matching saved review with a matching audit as an idempotent retry.
Conflicting completed decisions cannot be overwritten. The applicant checks status
or signs in to load their approved account from the server.

Pending applicants can correct contact name, organisation, job title, phone, website
and description through Edit registration. Email/password remain unchanged, as
requested. Edits preserve identity, createdAt, verification proof and review fields.
A transaction rejects stale edits or requests already reviewed. Coordinators refresh
the latest details and cannot approve a version changed after they opened it.
The editing-rule addition was deployed to `ufuq-afa76` on 12 December 2026,
verified against the active release, with all 70 rules tests passing. Existing
live rules were preserved.

Rejected requests are final in this version;
reapplication is separate work. Applicant/account lists remain inaccessible to
unapproved users. Existing role/status writes stay denied outside this exception.

## Deployment and validation

The onboarding-only rule additions were tested (68 passing rules tests), deployed,
and verified against the active Firestore release. No billing changes were made.
Existing submissions, applicant profiles, shortlisting and opportunity permissions
were preserved. For future deployments, merge only the reviewed rule additions
over the current live rules. The local rules
include cover-image changes merged from main that were not part of previous scoped
deployments. Verify Firebase Email/Password authentication and email delivery/templates
before end-to-end signup testing. Local tests do not create real Auth accounts.

The local rules suite includes ownership, email proof, spoofed role/review metadata,
atomic provisioning/rejection, existing-account collisions, and inactive/wrong-role
coordinators. Models validate contact/company data and optional HTTPS websites.
