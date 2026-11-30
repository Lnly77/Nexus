# Roadmap

[English](ROADMAP.md) · [Русский](ROADMAP.ru.md)

Legend: `[x]` done · `[~]` in progress · `[ ]` to do · *(proposed)* a suggestion not yet confirmed by the author.

## Part 0. Foundation and open-source hygiene
- [x] Flutter project skeleton
- [~] Bilingual docs (EN/RU) and a dated changelog
- [ ] **Choose a license** (decision needed: MIT, Apache-2.0 or GPL-3.0)
- [ ] CONTRIBUTING, CODE_OF_CONDUCT, issue and PR templates
- [ ] CI: format, analyze, tests
- [ ] Keep personal data out of the repo, demo data only

## Part 1. Data core
- [x] SQLite schema: classes (several parents), notes, note-class links, reminders, FTS5 index
- [x] Class graph with cycle protection
- [x] Inherited encryption flag (the stricter rule wins)
- [ ] Inherited fields and behavior per class
- [ ] Class lifecycle: rename, move, add or remove a parent, delete with note migration
- [ ] Suggest a new subclass when many notes pile up in one class
- [ ] Markdown file mirror, database as an index *(proposed)*
- [ ] Repository tests

## Part 2. Galaxy view
- [x] Main screen in Flutter, fed from the database (native CustomPainter, no webview): vault in the middle, a coloured cluster per root class, hubs and thin lines on zoom
- [x] Dynamic growth: the more notes, the more room each one gets, arms stretch, the opening view stays readable, far zoom-out shows class clouds as glow
- [x] Smooth growth animation: old stars drift to their new places, new notes fade in, camera stays
- [x] Test button "+500" (one transaction) to try growth
- [~] Tune growth on real data and on a phone (spacing, how far the opening view zooms out)
- [ ] Build the layout off the UI thread (isolate) for tens of thousands of notes
- [x] Web prototype v1 (colored) and v2 (monochrome rings and beads, after the reference)
- [ ] Check the prototype on the target phone: 60+ fps, tune
- [ ] Spike: Godot embedded in Flutter on Android, iOS, Windows (go or no-go)
- [~] Port to Godot (first draft in `godot/`, not run yet): rings, beads (MultiMesh), dust belts, haze, bloom
- [ ] Flutter and Godot bridge: data in, selection and taps out
- [ ] Navigation: zoom levels, fly-to, breadcrumbs
- [ ] Search highlight, pulse for upcoming events
- [ ] Create and edit notes and classes inside the galaxy
- [ ] List view fallback for accessibility and weak devices
- [ ] Performance budget: 60+ fps with thousands of notes

## Part 3. Reminders and background work
- [~] Reminder rules engine in pure Dart (repeat, lead times)
- [ ] Scheduler: system local notifications planned ahead and re-planned on launch and on changes
- [ ] Platform limits: Android exact alarms and battery restrictions, iOS limit of 64 pending notifications
- [ ] Class-driven defaults (a birthday: a week before, a day before, morning)
- [ ] In-app "today and soon" screen
- [ ] Review prompts for stale notes *(proposed)*
- [ ] Place-aware reminders *(proposed)*

## Part 4. Search
- [x] Keyword search with FTS5: prefix match, diacritics
- [ ] Morphology and typo tolerance for Russian and Polish
- [ ] On-device multilingual embeddings for semantic search
- [ ] Ranking that combines keywords, meaning and class
- [ ] Show results in the galaxy

## Part 5. Security
- [ ] Encrypt notes of protected classes, keys in the OS keystore
- [ ] Biometric unlock
- [ ] Encrypted backups

## Part 6. Platforms and sync
- [ ] Builds for Windows, macOS, Linux, Android, iOS
- [ ] Sync between PC and phone: Syncthing or Git first, own server later *(proposed)*
- [ ] Conflict resolution

## Part 7. Import *(proposed)*
- [ ] Google Calendar import: events become notes with reminders
- [ ] Obsidian vault import

## Part 8. Release
- [x] Design system v1: dark minimalism, tokens, buttons, chips, motion, page transitions (see `docs/DESIGN.md`)
- [ ] Design system, icon, onboarding
- [ ] Localization: Russian, English, Polish *(proposed)*
- [ ] Public repository, release builds, documentation site
