# Security

[English](SECURITY.md) · [Русский](SECURITY.ru.md)

## Reporting a vulnerability

Please do not open a public issue. Contact the maintainer privately (contact details will be added to the repository profile before the project goes public). Include steps to reproduce and the affected version.

## What is protected and how

- A class can be marked **protected**. The text (body) of notes in it, and in all classes below it, is encrypted with AES-256-GCM before it is saved.
- The key is random, generated on the device and kept in the system keystore (Android Keystore, iOS Keychain). It is never in the database, in exports or in logs.
- Opening a protected note asks for the device lock (biometrics or PIN). After a successful unlock the notes stay open for two minutes.
- Bodies of protected notes are not put into the search index.

## What is not protected

- **Titles and dates** of protected notes are stored in clear text, they are what the map shows.
- Notes in classes that are not protected are plain text in the database.
- **If you lose the device key** (new phone, reset, reinstall), encrypted bodies cannot be restored. There are no encrypted backups yet; the folder export writes the encrypted text, which is useless without the original key.
- The app does not hide its window in the recent-apps list yet.
