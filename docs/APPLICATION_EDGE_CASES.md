# Application edge cases

How the application and offer workflow behaves at its edges: eligibility, offer expiry, capacity and listing closure. Each point says how it is known:

- **Tested** — seen in the local emulator during the testing round (`docs/TESTING.md`, 30 Dec 2026).
- **Code** — read from the app code or Firestore rules, not seen on screen. Treat it as intended behaviour, not verified behaviour.

## Eligibility

- A student cannot review or submit an application until they tick the eligibility confirmation and write why they are interested. Review stays disabled and shows a hint for each missing item. **Tested.**
- Submitting also needs the sharing-consent switch on. With it off, Submit stays disabled. **Tested.**
- The eligibility tick is the student's own declaration. It is not checked by staff or against academic records. **Code** (`APPLICATION_SUBMISSIONS.md`).
- A student with an active project cannot apply. **Tested** (seeded students who already had a placement could not apply).
- One application per student per listing: the application ID is `uid_opportunityID`. A withdrawn application still occupies that slot, so the student cannot apply to the same listing again after withdrawing. **Tested.**
- A listing with an application deadline stops accepting submissions once the deadline passes. **Code** (Firestore rules).

## Offer expiry

- The partner must choose a response deadline in the future. Past dates are greyed out in the calendar, and a past time on today's date disables **Review offer** with "Choose a future response deadline." **Tested.** The Firestore rules enforce the same check. **Code.**
- If the student has not answered by the deadline, the offer is shown to them as "Offer expired". **Code.**
- Expiry is applied by the app, not on a timer. When the partner opens a listing's applicants, expired offers are set to rejected and the seat they reserved is released. No Cloud Function checks offer deadlines, so an expired offer stays "offered" in the database until a partner opens the listing. **Code.**
- Accepting or declining an offer before the deadline works. Accepting opens the placement, and declining moves the application to History without opening a placement. **Tested.** Accepting exactly at or after the deadline was **not tested**.

## Capacity

- A listing needs a capacity before an offer can be sent: "Set the placement capacity before sending an offer." **Code.**
- Sending an offer reserves a seat. The reservation happens in one transaction with the offer, so two partners cannot take the last seat at the same time. If no seat is left the offer fails with "All placement seats are taken." **Code.**
- A listing with a single seat accepted the offer to the shortlisted student. **Tested.** The "all seats taken" message was **not tested**.
- When accepted placements reach the capacity, the partner's applicants screen rejects the remaining submitted, reviewing and shortlisted applications. An expired offer releases its reserved seat. **Code.**

## Closure

- A partner can close a published listing. Closed listings cannot be reopened. **Code** (Firestore rules).
- When a listing closes, students who already applied are notified: "Applications for … have closed. Your existing application remains under consideration." Existing applications are not cancelled. **Code.**
- A partner can still open the applicants of a closed listing and make decisions on them. **Code.**
- Submitting an application requires the listing to be published, so a closed listing takes no new applications. **Code.** Closing a listing and the student's view of it were **not tested**.

## Not covered

- Behaviour exactly at a deadline boundary (to the second).
- A background job for expiring offers or closing listings. None exists today, so these updates happen when someone opens the relevant screen.
- Listing closure, the "all seats taken" message and an expired offer have not been exercised on screen.
