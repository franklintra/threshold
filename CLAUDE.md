# Threshold

iPhone and iPad app that counts days per country. Read `docs/design.md` first: it decides how a day is counted and how the app looks.

- The Xcode project is generated: edit `project.yml`, then `python3 Tools/strings.py && xcodegen generate`.
- `ThresholdKit` imports Foundation only and must build on Linux: `swift test --package-path ThresholdKit`.
- On a Mac, `Tools/typecheck.sh App Widgets` checks the types in seconds.
- Every text the user sees has an English key and a French text in `Strings/<area>.json`. `Tools/strings.py --check` finds the missing ones.
- Swift 6 language mode, iOS 26, no third-party package, no network call.
- This repository is public: no personal data, team ID, device ID or real travel history, in code, tests, pictures or commits.
- A preset in `RuleCatalog` needs an official source and the date it was read.
