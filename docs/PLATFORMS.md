# Platform notes

[English](PLATFORMS.md) · [Русский](PLATFORMS.ru.md)

## Android

Already configured in `android/`: notification and biometric permissions, notification receivers, core library desugaring, `minSdk` 23, `FlutterFragmentActivity` (needed by `local_auth`).

Scheduled reminders use inexact alarms (they can be late by a few minutes in battery saving). Exact alarms would need the `SCHEDULE_EXACT_ALARM` permission and a user-facing switch; not done yet.

## iOS and macOS (folders are not in the repository yet)

After `flutter create --platforms=ios,macos .`:

- `ios/Runner/Info.plist`: add `NSFaceIDUsageDescription` with a short reason ("To open protected notes").
- iOS keeps at most 64 pending local notifications; the app schedules the 60 nearest and re-plans on every start.
- `flutter_secure_storage` needs the Keychain sharing capability on macOS.

## Windows and Linux

No scheduled notifications (the plugin does not support them): use the "Soon" screen. Biometrics: Windows Hello works through `local_auth`; on Linux protected notes cannot be opened (no `local_auth` support), so avoid protected classes there for now.

For tests and for running on Linux install `libsqlite3-dev`.
