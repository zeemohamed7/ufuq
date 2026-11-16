# Ufuq

Shared data models for the Bahrain Polytechnic opportunity and CLP app.

## Start here

Read [the data contract](docs/DATA_MODEL.md) before building a feature. The models live in `Sources/UfuqModels`, grouped into identity/media, opportunities/applications, projects/progress, and engagement.

This repository currently contains a standalone Swift package, not an Xcode app. Add this folder as a local package dependency of the eventual app, select the UfuqModels library, and use `import UfuqModels`. The package supports iOS 17+ for portability; set the app deployment target to iOS 26+ as required by the supplied brief.

Run `swift test` from this folder to validate the package. No Firebase or Cloudinary credentials are needed to compile it.

## Team workflow

Create focused branches from the latest main, for example `feature/student-profile`, `feature/opportunity-posting`, or `feature/applications`. Keep screens and services in their feature folders when the app is added. Shared model changes should be reviewed and merged early so other branches can adopt them.

Firebase configuration, Firestore adapters/security rules, Cloudinary upload service, navigation and app UI are still to be implemented. Keep secrets out of Git; distribute local configuration separately.
