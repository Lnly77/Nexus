# Contributing

[English](CONTRIBUTING.md) · [Русский](CONTRIBUTING.ru.md)

Thanks for helping. The project is pre-alpha, so the most useful things are bug reports, running the app on different devices, and small focused pull requests.

## Setup

```
flutter pub get
flutter analyze
flutter test
flutter run
```

The data-layer tests open an in-memory SQLite database. On Linux install `libsqlite3-dev`; if the native library is missing the tests that need it are skipped, not failed.

## Rules of the project

- **Documentation in two languages.** Every user-facing doc exists in English and Russian (`name.md` and `name.ru.md`). Change one, update the other.
- **Changelog.** Add an entry to `CHANGELOG.md` and `CHANGELOG.ru.md` for every change a user can notice. Newest first, dated.
- **Roadmap.** Tick or add items in `docs/ROADMAP.md` and `docs/ROADMAP.ru.md`. `[~]` means written but not yet verified on a device.
- **Pure logic stays pure.** Anything that can be computed without Flutter, the clock or the database lives in `lib/domain/` and has unit tests.
- **No personal data.** Use demo data only. Databases, exports and keys are in `.gitignore`; never commit them.
- **Design.** UI follows `docs/DESIGN.md`: use the tokens and widgets from `lib/ui/theme.dart`, animate every appearance and disappearance.

## Pull requests

Keep them small, describe what and why, and tick the checklist in the template. CI runs analysis and tests.

By contributing you agree that your contribution is released under the project license (to be chosen, see the roadmap).
