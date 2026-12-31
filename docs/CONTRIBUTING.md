# Working on Ufuq

This guide is for teammates. Coding agents should also read the repository-root [AGENTS.md](../AGENTS.md); it points here for the shared workflow and ownership rules.

Start each feature branch from the latest working `main`. Keep `main` runnable and merge through reviewed pull requests. Repository branch protection must be configured separately in GitHub.

```sh
git switch main
git pull --ff-only
git switch -c feature/opportunity-posting
```

Before UI work, read [Design principles](DESIGN_PRINCIPLES.md). It combines our approved project conventions with reviewed lessons from six supplied design videos. Source transcripts and visual observations are in [Video notes](DESIGN_VIDEO_NOTES.md).

## Ownership

| Developer | Feature folders / scope |
| --- | --- |
| Sara | Profile; recommendations with Zainab |
| Shahad | Discovery, Saved; notifications |
| Dana | Applications; milestones/deliverables |
| Widad | Supervision, Coordinator |
| Zainab | Publishing, Projects, Achievements; recommendations with Sara |
| Shared | App, Shared, UfuqModels; Home/login |

Create additional feature folders when needed. Keep feature-specific views and view models together. Shared navigation, design tokens and model changes should be small separate PRs merged early. Reuse UfuqTheme and UfuqCard. Use semantic system text styles so Dynamic Type works. Check both light and dark appearance.

## Commit names

Use Conventional Commits with an informative scope and a concrete verb:

- `feat(profile): add CV selection screen`
- `feat(applications): add application review flow`
- `fix(projects): exclude exempt stages from progress`
- `docs(setup): explain Firebase configuration`
- `refactor(shared): extract opportunity card`

Avoid vague messages such as “updates”, “done” or “fix stuff”. Keep unrelated changes in separate commits.

## Before opening a pull request

Build the Ufuq scheme, run model tests if contracts or business rules changed, and exercise your feature in the simulator. Explain the resulting behavior, validation and remaining limitations in the PR. Never commit secrets, personal signing files or real student records. Demo role selection must not be reused as live access control.

## Navigation contract

Keep these tabs in the documented order:

| Role | Tabs |
| --- | --- |
| Student | Home, Explore (Journey after an active placement), Chat, Profile |
| Supervisor | Home, Students, Chat, Profile |
| Industry partner | Home, Postings, Chat, Profile |
| Coordinator | Home, Cohort, Chat, Profile |

The tab bar contains four tabs for each role. Supervisor Reviews, follow-up and meetings are opened from Home; partner Applicants are opened from a posting; coordinator Structure, meetings and management tools are opened from Home. Notifications are available from the workspace header, and student Journey replaces Explore only while an active assigned placement is confirmed. Secondary destinations are navigation flows, not extra tabs.

On a fresh app launch, the adaptive light/dark splash uses the supplied Figma logo and brand text. The splash advances automatically after at least two seconds, once the session check finishes. Signed-out users land on Sign in. The splash respects Reduce Motion.

Keep the four-tab-per-role structure and the current routes implemented in `Ufuq/App/AppTabs.swift`; do not add destinations solely to match older Figma or document mockups. Profile is a bottom tab, with no duplicate header avatar. Notifications remain in the header. Use semantic SF Symbols for each destination.


Student navigation changes its second tab from Explore to Journey when an active assigned placement is confirmed. It opens the placement onboarding/journey entry directly, retains Chat and Profile, and returns to Explore when the placement ends or access is removed. The active-placement pointer and project are observed for updates after offer acceptance.
