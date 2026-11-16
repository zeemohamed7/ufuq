# Working on Ufuq

Start each feature branch from the latest working `main`. Keep `main` runnable and merge through reviewed pull requests. Repository branch protection must be configured separately in GitHub.

```sh
git switch main
git pull --ff-only
git switch -c feature/opportunity-posting
```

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
