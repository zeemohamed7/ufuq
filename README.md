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

### Current navigation

| Role | Tabs | Secondary access |
| --- | --- | --- |
| Student | Home, Explore (Journey while an active placement is confirmed), Chat, Profile | Applications, saved opportunities, recommendations and notifications open from their relevant screens and header actions. |
| Supervisor | Home, Students, Chat, Profile | Reviews, follow-up and meetings open from Home; assigned project tools are available from the student/project views. |
| Industry Partner | Home, Postings, Chat, Profile | Applicants open from a posting; project approvals and meetings are available from assigned project workflows. |
| Coordinator | Home, Cohort, Chat, Profile | CLP Structure, meetings, directories, partner administration and blocker escalation open from Home; cohort tools are available from Cohort. |

Industry partner self-registration and coordinator review are implemented. See [Partner onboarding](docs/IP_ONBOARDING.md) for required configuration and rule deployment.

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

1. Open **`Ufuq.xcodeproj`** in Xcode 26.6 or later, select the **Ufuq** scheme and choose an available iOS 26+ simulator. Xcode resolves the Firebase Swift packages and the local package at `Sources/UfuqModels`.
2. Configure `Ufuq/GoogleService-Info.plist` for the intended Firebase project as described in [Firebase setup](docs/FIREBASE_SETUP.md). With `--use-firebase-emulators` enabled in the Run action's launch arguments, the app uses local Auth, Firestore and Storage emulators; without it, the app uses the configured hosted Firebase project. Rules and indexes must already be deployed to the hosted project.
3. Sign in with an active provisioned account. CV and encrypted project-PDF uploads additionally require a local `Ufuq/CVServiceConfig.plist` based on the example file; this is not needed to launch the app. See [Cloudinary setup](docs/CLOUDINARY_CV_SETUP.md).

For a physical device, select your own development team in Signing & Capabilities. Hosted Firebase is reachable over the device's network connection. Local emulator testing requires a host reachable from the device and emulator services configured to accept network connections; the checked-in emulator configuration binds to localhost, so use the hosted backend unless you configure a local network-accessible emulator. Do not commit signing files or credentials.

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

### Repository map

- `Ufuq/App`: app entry point, authenticated session and role-based tabs.
- `Ufuq/Shared`: adaptive theme and reusable UI components.
- `Ufuq/Features`: feature views, view models and feature services.
- `Sources/UfuqModels`: shared Codable records, enums and progress calculations.
- `Tests/UfuqModelsTests`: shared-model tests.
- `docs/DATA_MODEL.md`: collection names, relationships, lifecycle and access requirements.
- `docs/CONTRIBUTING.md`: feature ownership and Git workflow.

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

The [Firestore index configuration](firestore.indexes.json) covers enrolments, milestones, submissions, team meetings, reviewer notes and offers. For a hosted release, review the index differences for the target project, deploy the indexes and wait for them to finish building. Local emulator tests verify query results and permissions. They cannot confirm hosted index readiness or speed.

## Backend status

Firebase Authentication restores its persisted session on launch and verifies the account's active status and assigned role before opening the workspace. Cloud Firestore stores the app's operational records and enforces access through the deployed security rules; selected features use Firestore snapshot listeners for live updates. Builds do not deploy rules or indexes. Check [Firebase setup](docs/FIREBASE_SETUP.md) before connecting to hosted data.

Current media flows use Cloudinary for CVs, profile photos, opportunity cover images and encrypted project PDFs. Firebase Storage remains a compatibility path for older private CV files. Cloudinary configuration and upload-preset requirements are documented in [Cloudinary CV setup](docs/CLOUDINARY_CV_SETUP.md), [profile photos](docs/PROFILE_PHOTOS.md) and [opportunity images](docs/OPPORTUNITY_IMAGES.md). Firebase Analytics and Firebase Realtime Database are not integrated.

Work on a focused `feature/...` branch, preserve unrelated changes and validate the affected flows before requesting review. Keep credentials, local configuration, rosters and real student data out of Git. Deployments require a review of the target project's current live permissions.
