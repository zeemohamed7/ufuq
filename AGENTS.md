# Instructions for coding agents

## Read first

- Read `README.md` for setup, `docs/CONTRIBUTING.md` for ownership and workflow, and `docs/DATA_MODEL.md` before changing data contracts.
- This is a SwiftUI iOS 26+ app with a local `UfuqModels` Swift package. Open `Ufuq.xcodeproj`, not just `Package.swift`.

- Before UI work, read `docs/DESIGN_PRINCIPLES.md`. Apply its layout, typography, colour, motion, accessibility and state checks. Source transcripts and visual observations are in `docs/DESIGN_VIDEO_NOTES.md`; follow the guide’s Ufuq-specific adaptations rather than blindly copying web examples or promotional advice.

## Scope and implementation

- Work on a focused `feature/...` branch unless the user explicitly requests another branch. Preserve unrelated local changes.
- Keep screens and view models in their feature folders; coordinate changes to shared models, navigation and theme through small separate commits.
- Reuse `UfuqTheme`, shared components and `UfuqModels`. Do not copy the package sources into the app target.
- Follow the current four-tab-per-role contract in the contribution guide. Newer user-supplied Figma references take precedence over older document mockups.
- Use database records only in the running app. Demo entry was removed at the user’s request; do not add fabricated records or local-only success flows.
- Enforce live permissions in backend rules/services. Never let clients grant roles, approve their own progress or award achievements.
- Do not commit credentials, private keys, local Firebase configuration, signing files or real student data.

## Validation and delivery

- Build the Ufuq scheme for an available iOS simulator after app changes. Use `xcodebuild -showdestinations` to find available devices rather than hardcoding another developer's simulator UUID.
- Run `swift test` when shared models or business rules change. Add meaningful tests for permission/state-transition logic; do not add tests that merely repeat trivial UI code.
- Check `git diff --check`. State precisely which checks passed and any unverified behavior.
- Use Conventional Commits with concrete scopes, such as `feat(auth): add email sign-in` or `fix(navigation): restore profile tab`.
- Do not push, merge or deploy without explicit authorization in the current conversation. A one-time push approval does not authorize future pushes.
