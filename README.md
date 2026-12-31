<p align="center">
  <img src="docs/images/ufuq-logo.png" alt="Ufuq logo" width="96">
</p>

<h1 align="center">Ufuq · أفق</h1>

<p align="center">
  From your first opportunity to your next horizon.<br>
  An opportunity and Cooperative Learning Project (CLP) app for Bahrain Polytechnic.
</p>

<p align="center">
  <strong>SwiftUI</strong> · Swift 6 · iOS 26+ · Firebase · MVVM
</p>

Ufuq brings students, academic supervisors, industry partners and programme coordinators together around one placement journey. Discover opportunities, manage applications, collaborate on a project and turn verified evidence into earned skills.

## A look inside

<table>
  <tr>
    <th>Programme oversight</th>
    <th>A journey worth celebrating</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/coordinator-dashboard.png" alt="Coordinator dashboard in dark mode with programme totals, an action queue and role-based navigation" width="280"></td>
    <td align="center"><img src="docs/images/clp-completion.png" alt="CLP completion screen with a planetary journey, approved milestones and a journey complete stamp" width="280"></td>
  </tr>
</table>

Screens show synthetic demonstration data. The completion image is a design reference from an earlier app build; details may differ from the current version.

## One app, four perspectives

| Role | What you can do |
| --- | --- |
| **Student** | Discover and apply for opportunities, manage a CV, respond to offers, submit stage evidence and track earned Horizon skills and awards. |
| **Academic supervisor** | Follow student progress, review submissions, request revisions, record attendance and verify demonstrated skills. |
| **Industry partner** | Publish opportunities, review applicants, make offers and complete partner project approvals. |
| **Programme coordinator** | Manage students, supervisors, cohorts and CLP structures within an assigned programme, and oversee escalations. |

The shared project workspace brings together discussion, files, meetings and stage progress. Individual submissions and private blockers retain their own access rules.

### The placement journey

**Discover → Apply → Accept an offer → Launch your project → Submit and review → Complete → Grow your Horizon**

Planet-based stage navigation, a placement boarding pass and completion celebrations give the journey its character. Academic verification and partner approvals are recorded separately, with permissions enforced by backend rules and services.

## Get started

### Requirements

- **Xcode 26.6 or later** and an **iOS 26+** simulator or device.
- The project's Firebase configuration. Follow [Firebase setup](docs/FIREBASE_SETUP.md); local configuration files are ignored by Git.
- For the local demo: **Node.js 22 or 24** and **Java 21**.

### Run in Xcode

1. Open **`Ufuq.xcodeproj`**, select the **Ufuq** scheme and choose an available iOS simulator.
2. Complete the configuration in [Firebase setup](docs/FIREBASE_SETUP.md). For CV/PDF uploads, also follow [Cloudinary setup](docs/CLOUDINARY_CV_SETUP.md).
3. Run and sign in with a provisioned account, or use the local demo below.

For a physical device, select your own development team in Signing & Capabilities and adjust the bundle identifier if needed. Do not commit signing files or credentials.

### Try the local demo

From the repository root:

```sh
npm ci
npm ci --prefix Tests/FirebaseRules
npm run demo
```

Keep the terminal running. In Xcode, duplicate the Ufuq scheme as an **unshared** local scheme and enable this launch argument under **Run → Arguments**:

```text
--use-firebase-emulators
```

Run that scheme on each simulator you want to use. Both must use the emulator argument to share the same local backend. Launching from the Home Screen may use the hosted backend instead.

The [demo guide](docs/SEEDING.md) contains synthetic accounts for all four roles, passwords, feature walkthroughs and reset instructions. The running app uses database records; there is no in-app role picker or fabricated success mode.

## Architecture

Ufuq uses SwiftUI with feature-focused views and view models, Firebase services and a local **UfuqModels** Swift package. The separation keeps presentation, persistence and shared business rules understandable and testable.

| Layer | Responsibility | Location |
| --- | --- | --- |
| **Views** | Render state, collect input and present navigation. | `Ufuq/Features` |
| **View models** | Coordinate feature state, loading and user actions. | Beside their feature views |
| **Services** | Read and write backend records, upload files and integrate with Firebase. | `Ufuq/Services` and feature-specific services |
| **Models** | Define shared records, lifecycle states and progress calculations. | `Sources/UfuqModels` |
| **App & shared UI** | Manage sessions and role-based tabs; provide `UfuqTheme` and reusable components. | `Ufuq/App`, `Ufuq/Shared` |
| **Backend rules** | Enforce access and permitted state transitions. | `firestore.rules`, `storage.rules` |

Views bind to presentation state; view models call services; services exchange shared models with the backend. Backend permissions remain authoritative for roles, academic approvals and achievements.

```text
Ufuq/
├── App/                    App entry, session and role-based navigation
├── Features/               Screens, view models and feature services
├── Services/               Firebase and external integrations
├── Shared/                 Theme and reusable UI
└── Assets.xcassets/        App artwork and visual assets
Sources/UfuqModels/         Shared Swift package
Tests/                     Model and Firebase rules tests
docs/                      Setup, contracts and testing guides
functions/                 Backend functions and account-import tooling
tools/                     Demo seeding and maintenance utilities
```

The Xcode app references the local package directly. Do not copy its sources into the app target. The app targets iOS 26; the models package also supports iOS 17+ and macOS 14+ for host-side testing.

## Validation

Run shared model tests and check patch formatting:

```sh
swift test
git diff --check
```

Find an available simulator, then build the app:

```sh
xcodebuild -project Ufuq.xcodeproj -scheme Ufuq -showdestinations
xcodebuild -project Ufuq.xcodeproj -scheme Ufuq -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/ufuq-derived CODE_SIGNING_ALLOWED=NO build
```

Use the [testing plan](docs/TESTING.md) for feature acceptance, appearance, accessibility and keyboard checks. Backend emulator checks and deployment requirements are documented in [Backend permissions](docs/BACKEND_PERMISSIONS.md). Emulator success does not confirm hosted index readiness or deployed permissions.

## Documentation

| Guide | Start here for… |
| --- | --- |
| [Demo & seeding](docs/SEEDING.md) | Local setup, test accounts and walkthroughs |
| [Firebase setup](docs/FIREBASE_SETUP.md) | Authentication and backend configuration |
| [Cloudinary setup](docs/CLOUDINARY_CV_SETUP.md) | CV/PDF upload configuration |
| [University account import](docs/UNIVERSITY_ACCOUNT_IMPORT.md) | Trusted roster imports and cohort onboarding |
| [Data model](docs/DATA_MODEL.md) | Records, relationships and lifecycle contracts |
| [Project workspace](docs/ACTIVE_PROJECT_WORKSPACE.md) | Shared collaboration and individual progress |
| [Application submissions](docs/APPLICATION_SUBMISSIONS.md) | Drafts, submission and review |
| [Partner onboarding](docs/IP_ONBOARDING.md) | Registration and coordinator review |
| [Backend permissions](docs/BACKEND_PERMISSIONS.md) | Access rules, checks and deployment notes |
| [Operating notes](docs/OPERATING_NOTES.md) | Password recovery, chat limits and loading behaviour |
| [Design principles](docs/DESIGN_PRINCIPLES.md) | Layout, typography, motion and accessibility |
| [Contributing](docs/CONTRIBUTING.md) | Ownership, branches and review workflow |
| [Testing](docs/TESTING.md) | Acceptance cases and the team's test log |

Work on a focused `feature/...` branch, preserve unrelated changes and validate the affected flows before requesting review. Keep credentials, local configuration, rosters and real student data out of Git. Deployments require a review of the target project's current live permissions.
