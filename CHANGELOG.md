# Changelog

[English](CHANGELOG.md) · [Русский](CHANGELOG.ru.md)

The history of how the project evolved, newest first. Dates are the day the work happened.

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
