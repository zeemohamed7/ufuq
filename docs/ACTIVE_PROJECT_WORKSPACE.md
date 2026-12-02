# Active Project Workspace

Owner: Zainab. Tester: Dana. Branch: `feature/active-project-workspace`.

## Design source

Implemented from the live [Ufuq Prototype](https://www.figma.com/design/gCmbVCKTwMnjmdzeZxg5qe/Ufuq-Prototype), inspected on 29 November 2026:

| Screen | Dark frame | Light frame |
| --- | --- | --- |
| Project workspace | 17:1657 | 17:1709 |
| Project discussion | 25:2816 | 25:2726 |
| Report a blocker | 25:2456 | 25:2366 |
| Meet in Teams | 25:2636 | 25:2546 |

The overview now follows Zainab’s subsequent screenshot direction (30 November): standalone planetary artwork, a focused checkpoint/evidence card, a vertical activity timeline and a two-column quick-action grid. The grid becomes one column at accessibility text sizes. Team details use progressive disclosure. The original Figma supplies the artwork and supporting screens. It supersedes the older design-document arrangement. Native navigation, semantic text styles and existing theme components adapt the design to iOS. Background vectors and the 332 × 100 planetary illustration are local Figma exports with light/dark variants; no expiring asset URLs are used at runtime. The illustration is decorative; progress text is real SwiftUI text derived from sample milestones.

## Try the prototype

1. Choose **Explore demo instead**, then Student.
2. Open **Journey → Open project workspace**.
3. For Academic supervisor or Industry partner, open **Overview → Project workspaces → Open project workspace**.
4. Tap the planetary artwork or a milestone activity entry for the read-only milestone/feedback preview.
5. Open team/discussion, enter a message and add it to the local demo conversation.
6. Open Report a blocker. All three descriptions are required. Save a local demo report; the confirmation explicitly states no notification was sent. Saved reports appear under Local demo reports on the workspace.
7. The meeting screen links to Teams and a sample calendar draft. The user must confirm any external calendar action themselves.

Dates are a fixed **19 October 2026 prototype snapshot**, not current deadlines. Three of seven stages are approved; Checkpoint requires changes. Progress uses `JourneyProgress` and never counts a submitted update as approval. Returning to sign-in resets local demo messages and blocker reports.

## Integration boundaries

- Authenticated accounts still use the existing live-data gate. Sample records are never shown as a signed-in user's project.
- Acceptance conversion is not implemented by this UI. The applications feature must call trusted backend logic that creates membership exactly once, checks capacity and assigns the project/stages.
- Dana owns full milestone/submission screens; Widad owns review flows. The workspace provides an explicitly read-only preview until those destinations are connected. Their full Figma screens, planet animations and approval tools are not implemented here.
- Project resources show an explicit unavailable-file state because the Figma prototype names files but supplies no actual documents. No fake PDF is generated.
- Discussion and blockers are local session previews, not Firebase messages or notifications. Their service/data contracts and assigned-participant security rules must be agreed before live persistence.
- Meetings are sample details and external links, not a booking service. Moodle remains the formal submission destination.
- No Cloudinary uploads, backend rules or deployment changes are included.

The branch starts from `52de4e3` to retain the shared design-principles implementation.

## Validation — 30 November 2026

- Ufuq Debug simulator build passed on iPhone 17 Pro / iOS 26.5.
- Simulator checked: overview artwork in light/dark appearance; milestone preview and feedback; blank discussion send disabled and local message added; blocker required fields, local save confirmation and report readback; unavailable resource state; meeting details.
- Background blur is applied in SwiftUI because the asset compiler omits SVG Gaussian filters. Planet artwork uses transparent SVG exports from the source frames.
- External Moodle, Teams and calendar actions were not submitted; live Firebase workspace behavior, staff-role runtime paths and expanded text sizes were not tested in this pass.
- `git diff --check` passed. Shared model contracts were not changed.

## Screenshot-direction revision — 2 December 2026

The revised overview builds successfully for the iPhone 17 Pro simulator, and `git diff --check` passes. Visual and interaction verification of this revised layout remains pending: Simulator UI access timed out on both connection attempts. Earlier simulator checks above refer to the previous layout. The user’s removal of the overview demo footer is preserved; the demo entry and supporting screens still explain the sample data.
