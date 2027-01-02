# Roadmap

[English](ROADMAP.md) · [Русский](ROADMAP.ru.md)

Legend: `[x] ~~struck through~~` done (the code is written; nothing is verified on a device yet, bugs found reopen the item) · `[~]` partly done · `[ ]` to do · *(proposed)* a suggestion not yet confirmed by the author. Items without "proposed" were asked for by the author.

## Part 0. Foundation and open-source hygiene
- [x] Flutter project skeleton
- [x] ~~Rebrand to Nexus~~ (package `nexus`, Android `applicationId`/namespace `dev.nexus.app`, platform names, custom icons and splash screens, README and docs)
- [~] Bilingual docs (EN/RU) and a dated changelog
- [ ] **Choose a license** (decision needed: MIT, Apache-2.0 or GPL-3.0)
- [x] ~~CONTRIBUTING, CODE_OF_CONDUCT, issue and PR templates (written, not verified)~~ (written)
- [~] CI: format, analyze, tests (analyze and tests in `.github/workflows/ci.yml`; formatting is reported only)
- [ ] Keep personal data out of the repo, demo data only

## Part 1. Data core
- [x] SQLite schema: classes (several parents), notes, note-class links, reminders, FTS5 index
- [x] Class graph with cycle protection
- [x] Inherited encryption flag (the stricter rule wins)
- [~] **Note types ("marks") for every kind of thought.** Each type has its own icon, shape on the map, fields, behavior and text template.
  - [x] ~~Catalog of 34 types: event, task, meeting, habit, goal, project, schedule, journal, note, idea, question, decision, term, quote, draft, reference, person, organization, place, conversation, gift idea, link, document, book, movie, course, code snippet, list, recipe, access, trip, expense or income, health, flashcard~~ (`lib/domain/note_kinds.dart`)
  - [x] ~~Fields, behavior (date, status, repeat) and a text template for every type~~
  - [x] ~~An icon for every type and a type picker in the editor, grouped~~
  - [x] ~~A class sets the default type for its notes~~
  - [x] ~~Changing the type without losing data (extra fields are kept)~~
  - [ ] Node shape on the map by type (comes with the new graph, Part 2)
- [ ] Builder for custom types: name, icon, fields, behavior; import and export of types
- [ ] Inherited fields and behavior per class
- [ ] Computed fields and formulas based on class properties (for example age from a birth date) *(proposed)*
- [~] **Links between notes**: the base for the graph in Part 2
  - [x] ~~`[[title]]` links in the text with backlinks (shown on the note card)~~
  - [x] ~~Typed links in the database: references, related, depends on, part of, source, continuation~~
  - [ ] An interface for typed links and suggestions while typing `[[`
  - [ ] A task linked to its project and people
- [~] **Task and event lifecycle** (what to do with done and past items)
  - [x] ~~Statuses: open, in progress, waiting, done, cancelled; completion time is stored; "snooze" moves the date~~
  - [x] ~~"Done" in one tap in the class list, on the "Soon" screen, on the map card and in the notification (Android)~~
  - [~] A rule for what happens to done items: for now one rule (done items dim on the map and go to the archive after 7 days); per class and type settings later
  - [x] ~~Repeating tasks: completing one closes the current occurrence and moves the date to the next, the history of completions is kept~~
  - [x] ~~Past one-off events, meetings, conversations and trips go to the archive by themselves after 30 days~~
  - [x] ~~Overdue: highlight and "move to tomorrow" in one tap~~
  - [x] ~~"Done and archive" screen: recently done, the archive, back to work~~
  - [x] ~~Diagrams: "Done per week", habit streak~~ (see diagrams in Part 2)
  - [ ] An evening review of what is overdue
- [x] ~~Class lifecycle: rename, move, add or remove a parent, delete with note migration (written with the "Classes" screen, not verified)~~ (written with the "Classes" screen)
- [ ] Suggest a new subclass when many notes pile up in one class
- [x] ~~Quick capture (Inbox): create a note in seconds without choosing a class, sort it later~~ (the "+" button on the map: one line, the system picks type, class and date; without a fitting class the note goes to "Входящие" (Inbox))
- [~] **Smart editing**
  - [x] ~~Links to other notes with `[[title]]`~~
  - [x] ~~Changing a note type without losing data~~
  - [ ] Undo and redo, autosave and drafts
  - [ ] Suggestions of related notes
  - [~] Batch operations: status, class, archive and delete for several notes (long-press in the class list); changing type and date is not there yet
  - [ ] Merging duplicates and splitting a note
  - [ ] A command palette for quick actions
- [ ] Trash and soft delete to restore notes and classes *(proposed)*
- [ ] Local version history of a note (diffs) and rollback *(proposed)*
- [~] Markdown file mirror, database as an index *(proposed)* (export and import of a folder are written; no automatic sync)
- [x] ~~Repository tests (written, not run)~~ (written, not run)

## Part 2. The map (visualization of the brain)
- [~] **Full redesign: a practical graph instead of pretty clouds.** The main requirement: the map is useful first and beautiful second. The "Link graph" button in the top bar switches the cluster map to the graph (`lib/ui/graph/`).
  - [x] ~~Nodes: classes, subclasses and notes; shape by type (circle, square for tasks and other notes with a status, diamond for events), color by class, size by number of notes and links; done items dim, overdue ones get a red ring~~
  - [x] ~~Edges with different meanings: class → subclass, extra parent, note in its class, in an extra class, link between notes (`[[…]]`, depends, part, source); different styles and a hint in the filter sheet~~
  - [~] Layout: force-directed (stable, nodes do not jump when a note is added) is done; hierarchical and collapsing crowded places into meta-nodes are next
  - [x] ~~Modes: structure, links, time (notes by date on class lanes), statuses (columns: open, in progress, waiting, done, cancelled); nodes glide to new places when the mode changes~~
  - [x] ~~Filters: type, class, status, date, protection and "hide done"~~
  - [x] ~~Tracing links: tap a node to light up its neighbours, long-press another node to see the shortest path; the node card shows links and backlinks~~
  - [~] Levels of detail: labels appear by zoom; class meta-nodes from afar come later
  - [ ] Editing on the graph: create a link by dragging, move a note to another class, merge
  - [~] Search results are highlighted on the graph (the path of links to them comes later)
  - [~] Thousands of nodes at 60+ fps: repulsion uses a grid, but speed has not been measured
  - [~] Fate of the cluster view: both views stay for now, with a switch in the top bar *(author's decision)*
- [~] **Diagrams for fitting note types** as a way to view a class: a "List / Diagrams" switch
  - [x] ~~A "List / Diagrams" switch on the class screen (class menu, class card on the map)~~
  - [x] ~~Tasks, goals, projects: statuses as a ring and "Done per week"~~
  - [x] ~~Expenses: by month and by category for the month~~
  - [x] ~~Health and journal: a line of values and mood~~
  - [x] ~~Habits: a calendar by day and the streak of days in a row~~
  - [x] ~~Books and movies: distribution of ratings~~
  - [x] ~~For any class: split by subclass and type, new notes per week~~
  - [ ] Diagrams for a single note (for example list progress)
  - [ ] User choice of diagrams, pinning to the map, export as an image
- [x] First view in Flutter, data from the database (native CustomPainter, no webview): vault in the middle, a coloured cluster per root class, nodes and thin lines on zoom (will be replaced by the graph above)
- [x] Dynamic growth: the more notes, the more room each one gets, the opening view stays readable, far zoom-out shows class clouds as glow
- [x] Smooth growth animation: old points drift to their new places, new notes fade in, camera stays
- [x] Test button "+500" (one transaction) to try growth
- [~] Tune growth on real data and on a phone (spacing, how far the opening view zooms out)
- [ ] Build the layout off the UI thread (isolate) for tens of thousands of notes
- [x] Web prototype v1 (colored) and v2 (monochrome rings and beads, after the reference)
- [ ] Check the prototype on the target phone: 60+ fps, tune
- [ ] Spike: Godot embedded in Flutter on Android, iOS, Windows (go or no-go)
- [~] Port to Godot (first draft in `godot/`, not run yet): rings, beads (MultiMesh), dust belts, haze, bloom
- [ ] Flutter and Godot bridge: data in, selection and taps out
- [ ] Navigation: zoom levels, fly-to, breadcrumbs
- [ ] Focus mode: isolate the selected cluster and hide the rest *(proposed)*
- [ ] Semantic links: translucent "gravity" threads between notes with similar meaning *(proposed)*
- [ ] Search highlight, pulse for upcoming events
- [ ] Timeline / time slider to browse the growth history of the base and future events *(proposed)*
- [ ] Create and edit notes and classes on the map
- [ ] Export a part of the map or the whole map in high resolution *(proposed)*
- [ ] List view fallback for accessibility and weak devices
- [ ] Performance budget: 60+ fps with thousands of notes and power saving when idle

## Part 3. Reminders and background work
- [x] ~~Reminder rules engine in pure Dart (repeat, lead times)~~ (written)
- [x] ~~Scheduler: system local notifications planned ahead and re-planned on launch and on changes (written for Android, iOS, macOS, not verified)~~ (Android, iOS, macOS)
- [~] Platform limits: Android exact alarms and battery restrictions, iOS limit of 64 pending notifications (the 60 soonest are scheduled, so the iOS limit is respected; Android uses inexact alarms, no exact-alarm permission)
- [x] ~~Class-driven defaults (a birthday: a week before, a day before, morning) (per-class lead times, editable on the "Classes" screen)~~ (on the "Classes" screen)
- [x] ~~In-app "today and soon" screen ("Soon" screen, written)~~ ("Soon" screen with overdue items)
- [~] Actions right in the notification (Android): "Done" and "Snooze for an hour" are done; "until tomorrow" and "until the weekend" are not
- [ ] System Share Sheet (share text, a link or an image into the base from other apps) *(proposed)*
- [ ] Home screen widgets (Android/iOS) for a quick note and the list of nearest events *(proposed)*
- [ ] Global hotkeys on desktop for quick capture *(proposed)*
- [ ] Reminders to review stale notes *(proposed)*
- [ ] Place-aware reminders *(proposed)*

## Part 4. Smart search and smart add
- [x] Keyword search with FTS5: prefix match, diacritics
- [x] ~~Morphology and typo tolerance for Russian and Polish (light stemmer plus edit distance, written)~~ (light stemmer and edit distance)
- [x] **Smart search** that understands a query in plain language, with filters
  - [x] ~~Phrases like "tasks this week", "what I wrote about the intercom last month", "overdue", "unfinished tasks", "birthdays in March"; the bar shows how the query was read~~
  - [x] ~~Explicit operators: `тип:`, `класс:`, `статус:`, `до:`, `после:`, `с:` (person); quotes switch parsing off~~
  - [x] ~~Instant results while typing; words match with their forms and typos~~
  - [x] ~~Results are highlighted on the map and on the graph~~
  - [x] Grouping results by class and type, saved searches, query history
  - [x] Ranking by keywords, meaning, class, type and freshness (local semantic search after model download)
  - [x] Link paths to search results on the map
- [x] **Smart add.** The user writes the text, the system does the rest
  - [x] ~~Determines the type and class itself (from the words of existing notes and the class default type); 1 to 3 options, accept in one tap, manual choice stays~~ (rules and statistics, no model)
  - [x] If there is no fitting subclass, offers to create one
  - [x] ~~Pulls the date, time and repeat from the text: "tomorrow at 9", "on Friday at 18:30", "in 2 weeks", "every year on March 12"~~
  - [x] Pulls people, places and links from the text
  - [x] Suggests related notes, warns about duplicates
  - [x] Learns locally from corrections: saved note types and classes feed suggestion statistics
  - [x] ~~Quick symbols: `#class`, `@person`, `!due`~~
  - [x] A local multilingual embedding model augments rules and suggestion statistics with similar notes
- [x] On-device multilingual embeddings for semantic search (E5-small, opt-in, downloaded when enabled; local inference verified on Windows)
- [ ] OCR (text recognition in screenshots and photos) for FTS5 indexing *(proposed)*
- [ ] Local Q&A (RAG): answers about your own base with links to notes *(proposed)*

## Part 5. Security
- [x] ~~Encrypt notes of protected classes, keys in the OS keystore (AES-256-GCM, key in the keystore, written; see SECURITY.md)~~ (AES-256-GCM)
- [x] ~~Biometric unlock (device lock via local_auth, 2 minute window, written)~~ (local_auth)
- [ ] Auto-lock of protected classes by a timer and hiding the preview in the recent-apps list *(proposed)*
- [ ] "Decoy" mode / emergency hiding of protected classes with a spare PIN *(proposed)*
- [ ] Encrypted backups

## Part 6. Platforms and sync
- [~] Builds for Windows, macOS, Linux, Android, iOS (native runners and release-mode CI checks; still needs native runner verification and production signing)
- [~] Sync between PC and phone: Syncthing or Git first, own server later *(proposed)* (folder export/import for Syncthing or a cloud folder, written)
- [ ] Caching and moving embeddings with sync so weak devices do not recompute them *(proposed)*
- [x] ~~Automatic local snapshots of the database before migrations and bulk imports~~ *(proposed)* (a `nexus.db.before-v4.bak` copy before a migration, dated copies before a folder or .ics import, the last three are kept)
- [~] Conflict resolution (for now the newer copy wins; deletions are not synced)

## Part 7. Import and export *(proposed)*
- [x] ~~Google Calendar import: events become notes with reminders (.ics file import, written)~~ (.ics file)
- [ ] Import device contacts into a "Person" class with birthdays *(proposed)*
- [ ] Obsidian vault import
- [ ] Export the whole base to open formats (JSON / ZIP with Markdown) for data portability *(proposed)*

## Part 8. Design and release
- [x] Design system v1: dark minimalism, tokens, buttons, chips, motion, page transitions (see `docs/DESIGN.md`)
- [~] **Animation redesign**: every user interaction with the app is accompanied by a smooth animation
  - [x] ~~Press and hover on buttons, chips and icons (shrink with a spring back, highlight), a light vibration on tap~~
  - [x] ~~Mode switches (the "List / Diagrams" view, graph modes): the pill glides to the new place~~
  - [x] ~~Opening and closing screens, bottom sheets and the type picker; corner buttons slide in and out~~
  - [x] ~~Staggered appearance of lists, chips and hints; diagrams draw themselves in~~
  - [x] ~~One set of durations and curves (`Motion` in `lib/ui/theme.dart`)~~
  - [x] ~~Respect the system "reduce motion" setting (taps, appearing, screen transitions)~~
  - [x] ~~Graph: nodes glide to new places when the mode or filter changes, the map grows smoothly~~
  - [x] ~~Gestures with inertia on the graph (frame-rate independent; respects reduce motion)~~
  - [~] Shared-element transition from a selected note card to its editor (direct transition from the canvas node remains)
  - [x] ~~Animation of inserting, removing and reordering search results in the list view~~
  - [ ] Check 60 and 120 fps on a real phone
- [x] ~~Design system v2 onboarding~~ (first-run flow in Russian, English and Polish; completion is saved locally)
- [~] Localization: Russian, English, Polish (system language and Flutter widgets plus onboarding are localized; most app copy is still Russian)
- [~] Public repository (public), release builds (CI compile checks; Android signing needs owner setup), documentation site (Pages workflow added; Pages must be enabled)

## Part 9. Connecting an external AI
The idea: this is **not a built-in AI with an API key** that does things inside the app. It is a "door" for your own AI (for example Claude or any client that speaks the MCP protocol): on your request it connects to Nexus, searches the base, reads, adds, edits and writes notes.
- [~] Local Nexus MCP server over the database: stdio plus authenticated, loopback-only Streamable HTTP; Tailscale Serve HTTPS guide is available (no app-to-app sync yet)
- [x] ~~Tools: search, read a note, list classes and types, create a note (type, class, fields, dates), edit, mark done, create and move a class, link notes, nearest events~~ (10 tools, see `docs/AI.md`)
- [x] ~~Permissions and safety: read-only default, propose/write modes, class allowlist (`--classes`), protected classes never expose bodies or accept writes; HTTP requires a bearer token, validates Origin and limits request size~~ (`test/ai_tools_test.dart`, `test/mcp_http_transport_test.dart`)
- [x] ~~A log of the AI's actions (what it searched, what it changed, which client), an "edited by AI" mark on a note, and rollback (relies on the version history from Part 1)~~ (a log, an "edited by AI" mark on the card, undo of create, edit, done and link)
- [x] ~~Proposals instead of writes: the AI puts edits into a "pending approval" inbox, you accept them in one tap~~ (propose mode, "Settings → AI" screen)
- [~] Connecting from the phone: compatible remote MCP clients can reach the desktop database over Tailscale HTTPS; automatic sync with the phone app's separate database is still needed (Part 6)
- [x] ~~A guide to connect (Claude Desktop and other clients) and example requests~~ (`docs/AI.md`)
- [x] ~~Stable tool contract: version 1.0.0 is advertised; compatibility tests preserve existing tool names, properties and required arguments~~

## Part 10. Optimization and performance
- [ ] Profiling and budgets: cold start, opening screens, frames, memory, battery; reference bases of 1,000, 10,000 and 50,000 notes
- [ ] The map updates in parts instead of being rebuilt entirely after every edit; layout off the UI thread
- [~] Database
  - [x] ~~Indexes for the common queries (schema v3), batch writes in one transaction, WAL mode~~
  - [x] ~~Class counters, dated notes and links are read with their own queries instead of reading every note~~
  - [ ] Paged and lazy loading instead of reading all notes for the map and the graph
  - [ ] Caches and maintenance of the database file
- [ ] Rendering: levels of detail, culling what is not visible, batched drawing, text cache, fewer allocations per frame, power saving when idle
- [ ] Search: incremental index, heavy work in the background, a limit on typo search
- [ ] Size and startup: fonts, dependencies, APK size
- [ ] Performance tests in CI to catch regressions
