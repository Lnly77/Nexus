# Changelog

[English](CHANGELOG.md) · [Русский](CHANGELOG.ru.md)

The history of how the project evolved, newest first. Dates are the day the work happened.

## 2026-12-26. Secure remote MCP transport

- Added stateless Streamable HTTP alongside stdio. The HTTP server binds to loopback, requires a bearer token, validates request origins, supports JSON-RPC batches and limits request bodies.
- Documented private HTTPS access through Tailscale Serve; remote clients access the desktop database, not an automatically synchronized phone database.

## 2026-12-26. Shared note transition

- The selected note's kind icon flies from its map detail card into the editor; the shared-element animation is disabled when reduce motion is enabled.

## 2026-12-26. First-run onboarding

- Added a dismissible three-step first-run guide in Russian, English and Polish; completion is persisted locally.
- Material widgets now use the system locale for those languages. Most app-authored copy is still Russian.

## 2026-12-26. Nexus icon and splash

- Replaced the stock Flutter launcher icons across Android, iOS, macOS and Windows with an original orbit-and-node mark matching the dark design system.
- Added matching Android and iOS launch screens; Linux windows use the bundled app icon.

## 2026-12-26. Platform CI dependencies

- Updated the Android Gradle Plugin to the minimum required by current Flutter stable and added Linux `libsecret` build dependencies.

## 2026-12-26. MCP scope and access controls

- Corrected the roadmap to distinguish the implemented stdio server from the unimplemented HTTP transport.
- Marked permission safeguards complete based on existing tests for read/propose/write modes, class scoping and protected notes.

## 2026-12-26. Documentation site

- Added a Jekyll documentation landing page and a GitHub Pages build/deploy workflow. Pages must be enabled in repository settings before deployment can succeed.

## 2026-12-26. Native platform runners

- Added iOS, macOS, Linux and Windows runner projects; declared the iOS Face ID usage description.
- Added native-runner release-mode build checks for all five target platforms. These checks do not publish binaries; production Android signing remains unconfigured.

## 2026-12-26. Animated list changes

- Search results in the list view now animate insertion, removal and reordering.
- Added a widget test for animated search-result updates.

## 2026-12-26. Inertial graph gestures

- Added frame-rate-independent pan inertia to the graph; pinch gestures and system reduce-motion disable the fling.
- Added physics coverage for frame-rate independence and deceleration.

## 2026-12-26. Versioned MCP tool contract

- The MCP initialize response advertises tool contract version `1.0.0`.
- Added a compatibility test for the existing tools and their required inputs; documented the rules for future changes.

## 2026-12-26. Protection filter on the graph

- Filter protected or unprotected classes and notes. Protection is inherited through any parent class.
- This only filters the map; it does not change the app's encryption or unlock rules.
- Added tests for a protected class, an inherited protected subclass and an ordinary class.

## 2026-12-26. Date range filter on the graph

- Choose an inclusive calendar date range; notes are matched by event date, or creation date when no event date is set.
- Added a graph model test for a one-day range.

## 2026-12-26. Status filters on the graph

- The graph filter sheet can show notes by status. Status filters ignore note types that do not have a status.
- Added model tests for a single status and multiple selected statuses.

## 2026-12-05. Smart search, batch operations, snapshots

Not compiled and not run.

- **Smart search.** The bar understands phrases ("tasks this week", "what I wrote about the intercom last month", "overdue", "birthdays in March") and operators (`тип:`, `класс:`, `статус:`, `до:`, `после:`, `с:`). Under the bar it shows how the query was read. If a phrase looks like a type but finds nothing, it is searched as plain text. Works on the map, in the list and for the AI. Rules in `docs/NOTE_TYPES.md`.
- **Batch operations.** A long-press on a note in the class list starts selection: status, move to a class, archive, delete for several at once. Protected notes are skipped.
- **Database snapshots.** A copy before a schema migration and dated copies before a folder or .ics import (the last three are kept).
- Tests: `test/search_query_test.dart`, smart search and batch queries in `test/repository_test.dart`.

## 2026-12-04. Animations and performance

- The system "reduce motion" setting is respected: no movement on taps, appearing elements and screen transitions, only a gentle fade stays.
- A light vibration when tapping buttons and chips.
- Faster database use: class counters and dated notes (reminders, "Soon", AI) are read with their own queries instead of reading all notes; `synchronous = NORMAL` together with WAL speeds up writes.
- Tests for the new queries.

## 2026-12-04. Connecting an AI (MCP)

Not compiled and not run. Details in `docs/AI.md`.

- `bin/nexus_mcp.dart`: an MCP server over stdio. Your AI (Claude and other MCP clients) connects to the Nexus database on a computer, searches, reads, creates and edits notes. Ten tools: search, read, classes, types, upcoming, create and edit a note, done, create a class, link.
- Modes: `read` (default), `propose` (changes wait for your decision in "Settings → AI"), `write` (at once, logged). Limiting by classes; protected classes are closed.
- A log with the state before and undo; an "edited by AI" mark on the note card.
- The database layer is now pure Dart (no Flutter plugins) and runs in WAL mode with a lock wait, so the app and the server can work at once; schema v4. The app re-reads the database when you return to it.
- Tests: `test/ai_tools_test.dart`.

## 2026-12-03. The link graph

Not compiled and not run. Finished items are struck through in `docs/ROADMAP.md`.

- The "Link graph" button in the top bar switches the cluster map to a graph: classes, subclasses and notes as nodes, links as edges. Node shape by type (circle, square for tasks, diamond for events), color by class, done items dim, overdue ones get a red ring.
- Four modes: structure, links (only linked notes), time (notes by date on class lanes), statuses (columns by status). Nodes glide when the mode changes.
- Tap a node: its neighbours light up and its card opens. Long-press another node: the shortest path between the two.
- Filters by class and type, "hide done", a hint about edges. Search highlights matches on the graph too.
- A stable force layout: old nodes stay put when notes are added. Repulsion uses a grid.
- `allLinks()` in the database layer; model and layout tests (`test/graph_test.dart`).

## 2026-12-02. Note types, smart add, task lifecycle, diagrams

All of it was written without Flutter at hand: **not compiled and not run**. Finished items are struck through in `docs/ROADMAP.md`.

**Note types.** A catalog of 34 types (event, task, meeting, habit, goal, idea, person, place, book, expense, health, list, recipe and more) with fields, icons, templates and behavior. The type is chosen in the editor; a class can set a default type. See `docs/NOTE_TYPES.md`.

**Smart add.** The "+" button on the map opens a one-line quick capture. From the words the system determines the type, the class (from the words of existing notes) and the date ("tomorrow at 9", "on Friday at 18:30", "in 2 weeks", "every year on March 12"); symbols `#class` and `@person`. No fitting class: "Входящие" (Inbox). The editor of a new note shows the same as suggestions.

**Lifecycle.** Statuses (open, in progress, waiting, done, cancelled), "Done" in one tap on the map, in the list, on the "Soon" screen and in the notification, repeating tasks move to the next date, done items dim and go to the archive after 7 days, past one-off events after 30 days. A "Done and archive" screen (map menu). Overdue items on the "Soon" screen with a "move to tomorrow" button. "Done" and "Snooze for an hour" buttons in the notification (Android).

**Links.** `[[title]]` in the text makes a link to that note; the card shows links and backlinks. Typed links exist in the database.

**Diagrams.** The class screen has a "List / Diagrams" switch: statuses and done per week, expenses by month and category, health values and mood, a habit calendar and streak, book and movie ratings, split by subclass and type.

**Data and performance.** Schema v3 (migrates by itself), indexes for the common queries, folder export and import carry types, statuses, fields, the archive and links. Archived notes stay off the map and out of search.

**Not done.** The new graph map (Part 2), custom types builder, smart search in plain language, MCP for an AI, animation redesign, optimization, license.

## 2026-12-01. Rebrand: the app is called Nexus

- The name "Nexus" (no subtitle) in the app, on the Android launcher, in the title, README and docs; the central cluster on the map is called "Nexus".
- Dart package `nexus` (was `second_brain`), Android application id and namespace `dev.nexus.app` (was `com.example.second_brain`), `MainActivity` moved to the new package.
- The database file `second_brain.db` is renamed to `nexus.db` on first launch if it is there.
- The internal name of the encryption key stayed the same (`second_brain_note_key`) on purpose, otherwise protected notes would not open.
- **Important:** because of the new `applicationId` Android installs the app as a new one and the old data does not carry over. To keep notes: Settings, "Export to folder" in the old app, "Import from folder" in the new one. See `RUN.ru.md`.
- The icon and splash are unchanged for now (Part 8 of the plan).

## 2026-12-01. Plan extended

Documentation only, no code changed. `docs/ROADMAP.md` now has the items the author asked for:

- rebrand to Nexus (Part 0);
- note types ("marks") for every kind of thought, a builder for custom types, links between notes, task and event lifecycle (what to do with done items), smart editing (Part 1);
- a full redesign of the map into a practical graph with links between notes, classes and subclasses (Part 2);
- actions in the notification: "Done" and "Snooze" (Part 3);
- smart search in plain language and smart add: the system determines the type, class and subclass itself (Part 4);
- animation redesign (Part 8);
- connecting an external AI through MCP: it searches, reads, adds and edits notes on your request, with permissions, a log and rollback (new Part 9);
- optimization (new Part 10).

The English roadmap is now aligned with the Russian one (it was missing about 15 items).

## 2026-12-01. Reminders, protection, word-form search, import and folder sync

A large pass over the roadmap. Written without Flutter at hand: **not compiled and not run**, tests were not executed.

**Data**
- Schema v2 (the migration rebuilds the search index by itself): notes get a repeat rule, reminder lead times and their own search words; classes get default lead times.
- Class lifecycle: rename, move (several parents, cycles are rejected), protect, delete: subclasses move up a level, notes move to the parent, and without a parent they stay without a class next to the core.
- "Classes" screen (map menu, three dots) for all of it.

**Reminders**
- The planner (`lib/domain/reminder_planner.dart`) picks the 60 nearest notifications (iOS keeps at most 64); `ReminderService` hands them to the system, so they arrive with the app closed. Re-planned on start and after any change.
- Lead times come from the note, else from the nearest class, else "a day before and at the time".
- In the editor: date and time, repeat (year, month, week, day), "remind a week / a day / an hour before / at the time".
- "Soon" screen: next events in groups. Windows and Linux have no scheduled notifications (a plugin limit), the screen covers them.
- Android: permissions, notification receivers, desugaring, minSdk 23, `FlutterFragmentActivity` (configured in `android/`).

**Search**
- Words are reduced to a stem in Russian and Polish (ё, й, diacritics, endings) and the index is built from stems: "домофону" finds "домофон".
- When nothing matches, search tolerates typos (up to two for long words).
- Class names and the note's "other words for search" are indexed; bodies of protected notes are not.

**Security**
- A protected class encrypts the text of its notes and of all subclasses (AES-256-GCM, key in the system keystore). Opening asks for biometrics or PIN, then stays open for two minutes. Details and limits in `SECURITY.md`.

**Between devices and import**
- Folder export and import: `classes.json` and one `notes/<id>.md` per note with a header. Give the folder to Syncthing or a cloud. The newer copy wins, deletions are not carried over yet.
- Google Calendar import: an `.ics` file (Export in calendar settings). An event is added once and never overwrites your edits.
- "Settings" screen (map menu).

**Project**
- CI (analysis and tests), CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, issue and PR templates; tests: word forms, planner, .ics parsing, repository, export and import.
- Removed accidental copies of `lib/` and `docs/` inside `godot/` (they duplicated the root and got in the way of analysis); the real Godot files stay.

**Not done in this pass.** License (needs your decision), semantic search, Godot, trash, version history, widgets.

## 2026-12-01. Map: cluster structure like the reference

**Problem.** Notes lay in a random ball round their hub, so clusters looked like uniform clouds without structure.

**Changed**
- The notes of a class are split into "petals" by the first word of the title (rare words are pooled, a group that is too big is cut into equal parts). A petal is a rosette: a sunflower spiral, dense in the middle and thin in height, with a soft core. Petals of one hub get neighbouring hues, hubs get different ones, so a cluster is multicoloured like the photos.
- Hubs no longer nest into each other (the radius used to double with every level): a class looks for the nearest free spot round the middle of the cluster, in the direction of its parent, so the cluster stays a round disc and is centred on its content. The ring now hugs the content.
- Petals at the edge throw rays outwards.
- Unfiled notes sit on concentric rings round a bright vault centre.
- Clusters take the nearest free spot from the vault, biggest first. Lines: to the nearest cluster placed before (connectivity), to the two nearest neighbours, and spokes from the vault; a line never crosses a third cluster.
- The ring round a cluster is now short radial ticks with gaps. Close up, notes get titles, and lines go to the petal core and from there to the hub.
- The screen code is split into files: `galaxy_page.dart` (screen), `galaxy/model.dart`, `galaxy/layout.dart` (pure geometry), `galaxy/scene.dart`, `galaxy/painter.dart`.

**Current state.** Not compiled or run (no Flutter in the environment). The layout was checked with a Python prototype on the demo data and on 24 roots / 7500 notes; the Dart code was ported from it by hand.

## 2026-11-30. The map: clusters instead of a spiral galaxy

Redesigned after two reference photos (colorful clusters joined by thin lines, and a zoomed view with hubs and linked notes).

**Changed**
- The main screen is no longer a spiral galaxy. The vault is in the middle, every root class is its own cluster: a 3D cloud of coloured points (notes) around bright hubs (the classes below the root), with a dotted ring on the plane and a name above it.
- Clusters are joined by thin lines with beads travelling along them; each cluster links to its nearest earlier neighbour, so chains form like in the reference. Extra parents are stronger lines between hubs.
- Zoom in on a cluster: hubs get names, notes get thin lines to their hubs. Far out you see the clusters only.
- Growth: cluster size follows the number of notes, new clusters take the nearest free spot further out, nothing is ever squeezed together. Growth animation (old points drift, new ones fade in) is kept.
- Tap a point to open the note, a hub to fly to the class, the cloud itself to fly to the cluster.
- Colours: every class has its own hue, background near-black (`#0B0C0F`), surfaces and borders adjusted to match.

**Known state.** Not compiled or run yet. Colours, cluster spacing and the zoom level of the opening view need tuning on a phone.

## 2026-11-30. Growing galaxy, test notes, design system

**Problem.** With 567 notes the stars piled up: the layout kept a constant density and the opening view zoomed out to fit everything, so the more notes, the smaller and closer the stars looked.

**Added**
- Dynamic growth. Space per note grows slowly with the number of notes (`spread = 1 + 0.5 * ln(1 + N / 250)`), classes stretch along their arms, the opening view is capped so stars stay readable, and the camera can zoom out much further. When zoomed far out, class clouds also glow as a whole.
- Growth animation. After adding notes, existing stars drift to their new places, new notes fade in, the dust follows the new scale, the camera stays where it is.
- Test button "+500": adds 500 notes in one transaction, new notes prefer classes that are already big, some belong to a second class.
- Design system v1 (`lib/ui/theme.dart`, `docs/DESIGN.md`): dark minimalism, Manrope and JetBrains Mono fonts, pill buttons with hover and press animation, glass icon buttons, chips, staggered reveal, fade-and-rise page transitions, animated bottom sheet that keeps its content while sliding out, animated empty state and floating controls.

**Changed**
- Repository: transactions can be nested (a batch commits once), `allNotes()` needs two queries instead of one per note.
- Galaxy labels use the mono font; list and editor screens follow the new theme.

**Known state.** Not compiled or run yet. `google_fonts` needs internet on first run (fonts can be bundled later). Growth parameters need tuning on a phone.

## 2026-11-29. Galaxy in Flutter

- The galaxy is now the main screen (`lib/ui/galaxy_page.dart`): native CustomPainter rendering fed from the database. One ring per class, one bead per note, threads for multi-parent classes, dust belts, core with a counter label, search highlighting, fly-to and info panel, fps counter.
- Demo data moved to `lib/data/demo_data.dart` (galaxy menu or the button on the empty screen).
- The list view stays as the fallback (galaxy menu).
- Not compiled or run yet.

## 2026-11-29. Day 0: from the idea to the first prototypes

**Idea.** A personal "second brain" to replace information scattered across a calendar, notes and memory: door codes, class schedules, details of things. It should be useful on its own, not just store data: reminders at the right time, search that works when you forget the title.

**Decisions**
- Stack chosen by quality, not by the author's current skills: Flutter for the interface, Godot 4 for the 3D view, no webviews.
- Local-first data in SQLite; Markdown mirror considered for later.
- Visual concept: a galaxy. Core in the middle, orbits for classes, beads for notes.
- Classes form a graph (broad at the top, narrower below). Narrow classes are created by the user, not predefined. A note can belong to several branches.
- Project documentation is kept in English and Russian, and the project is prepared for open source from the start.

**Added**
- Data base: SQLite schema, class graph with cycle protection, notes, inherited encryption flag, FTS5 search, temporary list UI.
- Web prototype of the galaxy v1: colored, nested orbits (planets with moons), search, fly-to, info panel.
- Reminder rules engine in pure Dart with unit tests.
- Godot 4 port of the galaxy (first draft, `godot/`): beads animated on the GPU in a shader, rings, dust belts, bloom, orbit camera with inertia, pinch and wheel zoom, tap picking, search with highlight, info panel. Not run yet.
- Bilingual README, roadmap and this changelog, `.gitignore`.

**Changed**
- Galaxy prototype v2 after a reference screenshot: monochrome, notes as beads on concentric orbit rings, dust belts, haze, a wireframe core with a counter label, hundreds of demo notes in one draw call.

**Known state.** The Flutter code and the tests have not been compiled or run yet. The web prototype has not been measured for frame rate on a phone.
