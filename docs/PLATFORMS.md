# Platform notes

[English](PLATFORMS.md) · [Русский](PLATFORMS.ru.md)

## Android

Already configured in `android/`: notification and biometric permissions, notification receivers, core library desugaring, `minSdk` 23, `FlutterFragmentActivity` (needed by `local_auth`).

Scheduled reminders use inexact alarms (they can be late by a few minutes in battery saving). Exact alarms would need the `SCHEDULE_EXACT_ALARM` permission and a user-facing switch; not done yet.

## iOS and macOS

- Native runners are checked in. Build with `flutter build ios --no-codesign` or `flutter build macos`.
- iOS declares `NSFaceIDUsageDescription` for unlocking protected notes.
- iOS keeps at most 64 pending local notifications; the app schedules the 60 nearest and re-plans on every start.
- `flutter_secure_storage` needs the Keychain sharing capability on macOS.

## Windows and Linux

Native runners are checked in. No scheduled notifications (the plugin does not support them): use the "Soon" screen. Biometrics: Windows Hello works through `local_auth`; on Linux protected notes cannot be opened (no `local_auth` support), so avoid protected classes there for now.

For tests and Linux builds install `libsqlite3-dev`, `libsecret-1-dev`, `libgtk-3-dev`, `clang`, `cmake`, `ninja-build`, `pkg-config` and `liblzma-dev`.

## Release-mode build checks

The GitHub Actions workflow `.github/workflows/platform-builds.yml` builds release-mode targets for Android, iOS, macOS, Windows and Linux on their native runners. These are compile checks, not published/signed releases. Android release signing still uses the local debug signing config; do not distribute that APK. A production signing key and an owner-configured release process are required before publishing Android packages.
