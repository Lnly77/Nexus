# Second Brain

[English](README.md) · [Русский](README.ru.md)

A personal knowledge base shaped like a galaxy. One place for everything that does not fit a calendar: door codes, class schedules, project notes, special details, plus reminders that reach you at the right time.

> **Status: pre-alpha.** The code has not been compiled or run yet. Expect rough edges.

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

```
flutter create second_brain
cd second_brain
```

Then copy `pubspec.yaml`, `lib/` and `test/` from this repository over the generated project, delete the generated `test/widget_test.dart`, and run:

```
flutter pub get
flutter test
flutter run
```

## Documentation language

All documentation is kept in English and Russian. Files ending in `.ru.md` are the Russian versions. When you change one, please update the other.

## License

Not chosen yet (see the roadmap, Part 0).
