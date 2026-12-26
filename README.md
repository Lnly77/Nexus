# Nexus

[English](README.md) · [Русский](README.ru.md)

**Nexus** is a personal knowledge base with a map of how everything connects. One place for everything that does not fit a calendar: door codes, class schedules, project notes, special details, plus reminders that reach you at the right time.

> **Status: pre-alpha.** Android release-mode builds and automated tests pass; other platforms are being checked in native CI. The app is not yet published or device-verified across targets.

## Idea

- **Galaxy view.** A core in the middle, orbits for note classes, glowing beads for notes. Fully interactive, targeting 60+ fps.
- **Classes that shape behavior.** Classes form a graph: broad at the top, narrower below, and a note can belong to several branches. A class decides fields, reminders and protection for its notes.
- **Useful at the right time.** Reminders in the app and in the background, for example a birthday a week before, a day before and in the morning.
- **Search that forgives.** Find a note by a related word even if you forgot its title.
- **Local first, cross-platform.** Windows, macOS, Linux, Android, iOS. Native rendering, no webviews.

## Stack

Flutter for the interface, Godot 4 for the 3D galaxy (embedded), SQLite with FTS5 for data and search. See [docs/ROADMAP.md](docs/ROADMAP.md) for the plan and [CHANGELOG.md](CHANGELOG.md) for the history.

## Repository layout

| Path | What is there |
| --- | --- |
| `lib/data/` | SQLite schema, models, repository (class graph, notes, search) |
| `lib/domain/` | Pure logic without I/O, for example reminder rules |
| `lib/ui/` | The map screen (`galaxy_page.dart`, its layout, scene and painter in `galaxy/`) and temporary list screens |
| `test/` | Unit tests |
| `godot/` | Godot 4 project: the native galaxy view (first draft). Open `godot/project.godot` in Godot 4.3+ |
| `prototypes/galaxy/` | Single-file web prototype of the galaxy view (Three.js), used to design the look and interaction |
| `docs/` | Roadmap and design notes, in English and Russian |

## Run

Open the folder in Android Studio or VS Code, pick an emulator or a phone and run:

```
flutter pub get
flutter test
flutter run
```

The first launch needs internet (the fonts are downloaded once). The Android application id is `dev.nexus.app`; it changed from `com.example.second_brain` when the app was renamed, so Android installs it as a new app: export your notes first (Settings, Export to folder) and import them into the new one.

## More

- [Roadmap](docs/ROADMAP.md) · [Changelog](CHANGELOG.md) · [Design](docs/DESIGN.md) · [Note types and diagrams](docs/NOTE_TYPES.md) · [Platform notes](docs/PLATFORMS.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md)

## Documentation language

All documentation is kept in English and Russian. Files ending in `.ru.md` are the Russian versions. When you change one, please update the other.

## License

Not chosen yet (see the roadmap, Part 0).
