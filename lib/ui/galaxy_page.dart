import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../domain/note_kinds.dart';
import '../services/reminder_service.dart';
import '../services/semantic_search.dart';
import 'class_data_page.dart';
import 'classes_page.dart';
import 'done_page.dart';
import 'graph/graph_view.dart';
import 'home_page.dart';
import 'note_editor.dart';
import 'note_icon_hero.dart';
import 'note_kind_icons.dart';
import 'quick_add.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'upcoming_page.dart';

part 'galaxy/model.dart';
part 'galaxy/layout.dart';
part 'galaxy/scene.dart';
part 'galaxy/painter.dart';

/// The main screen: a map of clusters. The vault sits in the middle, every root
/// class is a cluster around it, every class is a hub with petals of notes.
/// Drag to rotate, pinch or wheel to zoom, tap a point, hub or cluster to fly to it.
/// Drawn natively with a CustomPainter (no webview), data comes from the
/// repository, so it always shows exactly the notes in the database.
class GalaxyPage extends StatefulWidget {
  const GalaxyPage({super.key, required this.repo});

  final Repository repo;

  @override
  State<GalaxyPage> createState() => _GalaxyPageState();
}

class _GalaxyPageState extends State<GalaxyPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _scene = _Scene();
  final _search = TextEditingController();
  final _fps = ValueNotifier<String>('');
  final _clock = Stopwatch()..start();
  final _semantic = SemanticSearchService.instance;
  late final Ticker _ticker;
  Timer? _semanticDebounce;
  int _semanticGeneration = 0;
  Duration _last = Duration.zero;
  double _fpsTime = 0;
  int _fpsFrames = 0;
  double _startRad = 50;
  int _lastMoveMs = 0;
  List<Note> _results = const [];
  List<Note> _linkPath = const [];
  List<String> _explain = const [];
  bool _searching = false;
  bool _groupByType = false;

  @override
  void initState() {
    super.initState();
    _scene.build(widget.repo);
    _links = widget.repo.allLinks();
    _ticker = createTicker(_onTick)..start();
    ReminderService.instance.changes.addListener(_onExternalChange);
    WidgetsBinding.instance.addObserver(this);
    // Labels are cached; drop the cache once the font has really loaded.
    GoogleFonts.pendingFonts([AppText.mono(), GoogleFonts.onest()]).then((_) {
      if (mounted) _GalaxyPainter._tpCache.clear();
    });
  }

  @override
  void dispose() {
    ReminderService.instance.changes.removeListener(_onExternalChange);
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _semanticDebounce?.cancel();
    _search.dispose();
    _fps.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    final moving = _scene.tick(dt);
    _fpsTime += dt;
    _fpsFrames++;
    if (_fpsTime > 0.5) {
      _fps.value = '${(_fpsFrames / _fpsTime).round()} fps';
      _fpsTime = 0;
      _fpsFrames = 0;
    }
    if (!moving) _ticker.stop();
  }

  void _startTicker() {
    if (_ticker.isActive || _graph) return;
    _last = Duration.zero;
    _ticker.start();
  }

  /// Another program (an AI client, a sync tool) may have changed the database
  /// while the app was in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _reload();
  }

  void _onExternalChange() {
    if (mounted) _reload();
  }

  void _reload() {
    setState(() {
      _shown = null;
      _scene.build(widget.repo, keepCamera: true);
      _links = widget.repo.allLinks();
      _graphVersion++;
      _runSearch(_search.text);
    });
    _startTicker();
    // Notes or dates may have changed: re-plan the system notifications.
    unawaited(ReminderService.instance.sync(widget.repo));
  }

  void _select(_Sel? sel) {
    _startTicker();
    setState(() {
      _scene.setSel(sel);
      _refreshLinkPath();
    });
  }

  void _toggleGraph() {
    setState(() => _graph = !_graph);
    if (_graph) {
      _ticker.stop();
    } else {
      _startTicker();
    }
  }

  void _runSearch(String q) {
    final hasTokens = RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(q);
    _semanticDebounce?.cancel();
    _semanticGeneration++;
    if (!hasTokens) {
      _results = const [];
      _explain = const [];
      _searching = false;
      _scene.matched = null;
      _linkPath = const [];
      return;
    }
    final r = widget.repo.smartSearch(q);
    _results = r.notes;
    _explain = r.explain;
    _searching = true;
    _scene.matched = {for (final n in _results) n.id};
    _refreshLinkPath();
    if (_explain.isEmpty && _semantic.isReady) {
      final generation = _semanticGeneration;
      _semanticDebounce = Timer(const Duration(milliseconds: 350), () {
        unawaited(_runSemanticSearch(q.trim(), generation));
      });
    }
  }

  Future<void> _enableSemanticSearch() async {
    try {
      await _semantic.enable();
      if (mounted) setState(() => _runSearch(_search.text));
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Не удалось включить смысловой поиск: $error'),
          ),
        );
    }
  }

  Future<void> _runSemanticSearch(String query, int generation) async {
    if (!mounted || generation != _semanticGeneration || query.length < 2)
      return;
    try {
      final hits = await _semantic.search(
        query,
        widget.repo.unprotectedNotes(),
        widget.repo,
      );
      if (!mounted ||
          generation != _semanticGeneration ||
          query != _search.text.trim())
        return;
      setState(() {
        final byId = <String, Note>{
          for (final hit in hits) hit.note.id: hit.note,
          for (final note in _results) note.id: note,
        };
        _results = byId.values.toList(growable: false);
        _scene.matched = {for (final note in _results) note.id};
        _refreshLinkPath();
      });
    } on Object catch (error) {
      if (!mounted || generation != _semanticGeneration) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Смысловой поиск завершился с ошибкой: $error'),
          ),
        );
    }
  }

  void _refreshLinkPath() {
    final selected = _scene.sel;
    if (selected == null ||
        selected.kind != _Kind.note ||
        selected.i >= _scene.notes.length ||
        _results.isEmpty) {
      _linkPath = const [];
      return;
    }
    final start = _scene.notes[selected.i].n.id;
    final targets = _results.map((note) => note.id).toSet()..remove(start);
    final neighbors = <String, Set<String>>{};
    for (final link in _links) {
      (neighbors[link.from] ??= {}).add(link.to);
      (neighbors[link.to] ??= {}).add(link.from);
    }
    final parent = <String, String?>{start: null};
    final queue = <String>[start];
    String? found;
    for (var i = 0; i < queue.length && found == null; i++) {
      for (final next in neighbors[queue[i]] ?? const <String>{}) {
        if (parent.containsKey(next)) continue;
        parent[next] = queue[i];
        if (targets.contains(next)) {
          found = next;
          break;
        }
        queue.add(next);
      }
    }
    if (found == null) {
      _linkPath = const [];
      return;
    }
    final ids = <String>[];
    String? current = found;
    while (current != null) {
      ids.add(current);
      current = parent[current];
    }
    final notes = {for (final item in _scene.notes) item.n.id: item.n};
    _linkPath = [
      for (final id in ids.reversed)
        if (notes[id] != null) notes[id]!,
    ];
  }

  Future<void> _openEditor([Note? note, String? classId]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteEditorPage(
          repo: widget.repo,
          note: note,
          initialClassId: classId,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _quickAdd() async {
    final draft = await showQuickAdd(context, widget.repo);
    if (!mounted) return;
    if (draft != null) {
      final existing = draft.openNoteId == null
          ? null
          : widget.repo
                .allNotes(includeArchived: true)
                .where((note) => note.id == draft.openNoteId)
                .firstOrNull;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NoteEditorPage(
            repo: widget.repo,
            note: existing,
            draft: existing == null ? draft : null,
          ),
        ),
      );
    }
    if (mounted) _reload();
  }

  Future<void> _openMenu() async {
    final pick = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassSurface(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        radius: 24,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in const [
                (Icons.event_outlined, 'Скоро', 0),
                (Icons.account_tree_outlined, 'Классы', 1),
                (Icons.inventory_2_outlined, 'Сделано и архив', 3),
                (Icons.tune_rounded, 'Настройки', 2),
              ])
                ListTile(
                  leading: Icon(e.$1, color: AppColors.textDim),
                  title: Text(e.$2),
                  onTap: () => Navigator.pop(ctx, e.$3),
                ),
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    final Widget page = switch (pick) {
      0 => UpcomingPage(repo: widget.repo),
      1 => ClassesPage(repo: widget.repo),
      3 => DonePage(repo: widget.repo),
      _ => SettingsPage(repo: widget.repo),
    };
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _reload();
  }

  Future<void> _openList() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => HomePage(repo: widget.repo)),
    );
    if (mounted) _reload();
  }

  Future<void> _openSearchRecords() async {
    var showSaved = true;
    final query = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final records = widget.repo.searchRecords(
            saved: showSaved,
            limit: 100,
          );
          final size = MediaQuery.of(ctx).size;
          return SizedBox(
            height: size.height * .72,
            child: GlassSurface(
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              radius: 26,
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              showSaved
                                  ? 'Сохранённые запросы'
                                  : 'История поиска',
                              style: Theme.of(ctx).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Закрыть',
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.bookmark_outline_rounded),
                            label: Text('Сохранённые'),
                          ),
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.history_rounded),
                            label: Text('История'),
                          ),
                        ],
                        selected: {showSaved},
                        onSelectionChanged: (selected) =>
                            setSheet(() => showSaved = selected.first),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: records.isEmpty
                          ? Center(
                              child: Text(
                                showSaved
                                    ? 'Сохранённых запросов пока нет'
                                    : 'История пока пуста',
                                style: const TextStyle(
                                  color: AppColors.textDim,
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: records.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (ctx, index) {
                                final record = records[index];
                                return ListTile(
                                  leading: Icon(
                                    record.isSaved
                                        ? Icons.bookmark_rounded
                                        : Icons.history_rounded,
                                    color: AppColors.textDim,
                                  ),
                                  title: Text(
                                    record.query,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () => Navigator.pop(ctx, record.query),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: record.isSaved
                                            ? 'Убрать из сохранённых'
                                            : 'Сохранить запрос',
                                        onPressed: () {
                                          widget.repo.toggleSavedSearch(
                                            record.query,
                                          );
                                          setSheet(() {});
                                        },
                                        icon: Icon(
                                          record.isSaved
                                              ? Icons.bookmark_remove_outlined
                                              : Icons.bookmark_add_outlined,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Удалить запрос',
                                        onPressed: () {
                                          widget.repo.deleteSearchRecord(
                                            record.query,
                                          );
                                          setSheet(() {});
                                        },
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (query == null || !mounted) return;
    _search.text = query;
    widget.repo.recordSearch(query);
    setState(() => _runSearch(query));
  }

  // ------------------------------------------------------------------ input

  void _onScaleStart(ScaleStartDetails d) {
    _startTicker();
    _startRad = _scene.cam.goalRad;
    _scene.cam.vth = 0;
    _scene.cam.vph = 0;
    _scene.dragging = true;
    _lastMoveMs = _clock.elapsedMilliseconds;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final cam = _scene.cam;
    if (d.pointerCount >= 2) {
      cam.goalRad = (_startRad / d.scale).clamp(3.0, _scene.maxRad);
      return;
    }
    final now = _clock.elapsedMilliseconds;
    final dt = math.max((now - _lastMoveMs) / 1000, 0.008);
    _lastMoveMs = now;
    final dx = d.focalPointDelta.dx, dy = d.focalPointDelta.dy;
    cam.th -= dx * 0.006;
    cam.ph = (cam.ph - dy * 0.006).clamp(0.15, 2.99);
    cam.vth = (-dx * 0.006 / dt).clamp(-6.0, 6.0);
    cam.vph = (-dy * 0.006 / dt).clamp(-6.0, 6.0);
  }

  void _onScaleEnd(ScaleEndDetails d) {
    _scene.dragging = false;
    // A finger that rested before lifting must not fling the camera.
    if (_clock.elapsedMilliseconds - _lastMoveMs > 80) {
      _scene.cam.vth = 0;
      _scene.cam.vph = 0;
    }
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      _startTicker();
      _scene.cam.goalRad =
          (_scene.cam.goalRad * math.exp(e.scrollDelta.dy * 0.0012)).clamp(
            3.0,
            _scene.maxRad,
          );
    }
  }

  // --------------------------------------------------------------------- UI

  _Sel? _shown; // last selection, kept while the sheet slides out
  bool _graph = false;
  int _graphVersion = 0;
  List<RawLink> _links = const [];

  String? _selectedKey() {
    final s = _scene.sel;
    if (s == null) return null;
    if (s.kind == _Kind.cls && s.i < _scene.classes.length)
      return 'c:${_scene.classes[s.i].c.id}';
    if (s.kind == _Kind.note && s.i < _scene.notes.length)
      return 'n:${_scene.notes[s.i].n.id}';
    return null;
  }

  void _graphSelect(String? key) {
    if (key == null) {
      _select(null);
      return;
    }
    final id = key.substring(2);
    if (key.startsWith('c:')) {
      final c = _scene.classById[id];
      _select(c == null ? null : _Sel(_Kind.cls, c.index));
    } else {
      final i = _scene.noteIndex[id];
      _select(i == null ? null : _Sel(_Kind.note, i));
    }
  }

  bool _busy = false;

  Future<void> _addTest() async {
    if (_busy) return;
    setState(() => _busy = true);
    // Let the button repaint ("Добавляю…") before the heavy part starts.
    await Future<void>.delayed(const Duration(milliseconds: 90));
    final added = addTestNotes(widget.repo, count: 500);
    if (!mounted) return;
    _reload();
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Добавлено $added заметок · всего ${_scene.notes.length}',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final sel = _scene.sel;
    if (sel != null) _shown = sel;
    final empty = _scene.notes.isEmpty;
    final pad = MediaQuery.of(context).padding;
    return Scaffold(
      backgroundColor: AppColors.space,
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: Motion.slow,
              switchInCurve: Motion.out,
              child: _graph
                  ? KeyedSubtree(
                      key: const ValueKey('graph'),
                      child: GraphView(
                        classes: [for (final c in _scene.classes) c.c],
                        notes: [for (final n in _scene.notes) n.n],
                        links: _links,
                        version: _graphVersion,
                        matched: _scene.matched,
                        selectedKey: _selectedKey(),
                        showControls: sel == null,
                        onSelect: _graphSelect,
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey('map'),
                      child: Listener(
                        onPointerSignal: _onWheel,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onScaleStart: _onScaleStart,
                          onScaleUpdate: _onScaleUpdate,
                          onScaleEnd: _onScaleEnd,
                          onTapUp: (d) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            _select(_scene.pick(d.localPosition));
                          },
                          child: CustomPaint(
                            painter: _GalaxyPainter(_scene),
                            size: Size.infinite,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !empty,
              child: AnimatedOpacity(
                opacity: empty ? 1 : 0,
                duration: Motion.slow,
                curve: Motion.out,
                child: _emptyState(),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _topBar(),
                AnimatedSize(
                  duration: Motion.base,
                  curve: Motion.out,
                  alignment: Alignment.topCenter,
                  child: _searching
                      ? _resultChips()
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          Positioned(
            right: 18,
            top: pad.top + 66,
            child: ValueListenableBuilder<String>(
              valueListenable: _fps,
              builder: (_, v, __) => Text(
                v,
                style: AppText.mono(size: 10, color: AppColors.textFaint),
              ),
            ),
          ),
          _corner(
            left: true,
            visible: sel == null,
            bottom: pad.bottom,
            child: AppButton(
              label: _busy ? 'Добавляю…' : '+500',
              icon: Icons.scatter_plot_outlined,
              onTap: _busy ? null : _addTest,
            ),
          ),
          _corner(
            left: false,
            visible: sel == null,
            bottom: pad.bottom,
            child: Pressable(
              onTap: _quickAdd,
              scale: .9,
              child: Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accent,
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: AppColors.space,
                  size: 28,
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _sheetFrame(sel != null),
          ),
        ],
      ),
    );
  }

  /// A control pinned to a bottom corner that slides away while a sheet is open.
  Widget _corner({
    required bool left,
    required bool visible,
    required double bottom,
    required Widget child,
  }) {
    return Positioned(
      left: left ? 16 : null,
      right: left ? null : 16,
      bottom: 16 + bottom,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, .7),
          duration: Motion.base,
          curve: Motion.out,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: Motion.base,
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'ПУСТО',
              style: AppText.mono(
                size: 11,
                ls: 2.4,
                color: AppColors.textFaint,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Здесь появится\nтвоя карта мыслей',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Каждая заметка станет точкой.\nЧем больше заметок, тем больше скопления.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textDim, height: 1.5),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                AppButton(
                  label: 'Добавить заметку',
                  icon: Icons.add_rounded,
                  style: AppButtonStyle.filled,
                  onTap: () => _openEditor(),
                ),
                AppButton(
                  label: 'Демо-заметки',
                  onTap: () {
                    seedDemoData(widget.repo);
                    _reload();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Reveal(
        dy: -8,
        child: Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: TextField(
                    controller: _search,
                    onChanged: (q) => setState(() => _runSearch(q)),
                    onSubmitted: widget.repo.recordSearch,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Найти заметку',
                      fillColor: AppColors.glass,
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: AppColors.textDim,
                      ),
                      suffixIcon: AnimatedSwitcher(
                        duration: Motion.fast,
                        child: _search.text.isEmpty
                            ? IconButton(
                                key: const ValueKey('history'),
                                tooltip: 'История и сохранённые запросы',
                                icon: const Icon(
                                  Icons.history_rounded,
                                  size: 18,
                                  color: AppColors.textDim,
                                ),
                                onPressed: _openSearchRecords,
                              )
                            : IconButton(
                                key: const ValueKey('clear'),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: AppColors.textDim,
                                ),
                                onPressed: () {
                                  _search.clear();
                                  setState(() => _runSearch(''));
                                },
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AppIconButton(
              icon: Icons.hub_outlined,
              tooltip: _graph ? 'Вернуться к карте' : 'Граф связей',
              active: _graph,
              onTap: _toggleGraph,
            ),
            if (!_graph) ...[
              const SizedBox(width: 8),
              AppIconButton(
                icon: Icons.center_focus_strong_outlined,
                tooltip: 'К ядру',
                onTap: () => _select(null),
              ),
            ],
            const SizedBox(width: 8),
            AppIconButton(
              icon: Icons.view_list_rounded,
              tooltip: 'Список заметок',
              onTap: _openList,
            ),
            const SizedBox(width: 8),
            AppIconButton(
              icon: Icons.more_horiz_rounded,
              tooltip: 'Меню',
              onTap: _openMenu,
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultChips() {
    final grouped = <String, List<Note>>{};
    final classNames = {for (final c in widget.repo.classes()) c.id: c.name};
    for (final note in _results) {
      final label = _groupByType
          ? NoteKinds.byId(note.kind).name
          : classNames[note.primaryClassId] ?? 'Без класса';
      (grouped[label] ??= []).add(note);
    }
    final query = _search.text.trim();
    final isSaved = widget.repo.isSearchSaved(query);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _results.isEmpty
                      ? 'НИЧЕГО НЕ НАЙДЕНО'
                      : 'НАЙДЕНО · ${_results.length}',
                  style: AppText.mono(
                    size: 10.5,
                    ls: 1.2,
                    color: AppColors.textFaint,
                  ),
                ),
              ),
              if (query.isNotEmpty)
                IconButton(
                  tooltip: isSaved
                      ? 'Убрать из сохранённых запросов'
                      : 'Сохранить этот запрос',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    widget.repo.toggleSavedSearch(query);
                    widget.repo.recordSearch(query);
                    setState(() {});
                  },
                  icon: Icon(
                    isSaved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_add_outlined,
                    color: isSaved ? AppColors.accent : AppColors.textDim,
                    size: 20,
                  ),
                ),
            ],
          ),
          if (_explain.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final e in _explain)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      color: const Color(0x1AFFFFFF),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      e,
                      style: AppText.mono(
                        size: 10.5,
                        ls: .2,
                        color: AppColors.text,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          _semanticControl(),
          if (_linkPath.length > 1) ...[
            const SizedBox(height: 7),
            Text(
              'ПУТЬ ПО СВЯЗЯМ',
              style: AppText.mono(
                size: 10,
                ls: 1.1,
                color: AppColors.textFaint,
              ),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 0; i < _linkPath.length; i++) ...[
                  if (i > 0)
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 13,
                      color: AppColors.textFaint,
                    ),
                  AppChip(
                    label: _linkPath[i].title,
                    dim: i != _linkPath.length - 1,
                    onTap: () {
                      final index = _scene.noteIndex[_linkPath[i].id];
                      if (index != null) _select(_Sel(_Kind.note, index));
                    },
                  ),
                ],
              ],
            ),
          ],
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('По классу'),
                  selected: !_groupByType,
                  onSelected: (_) => setState(() => _groupByType = false),
                ),
                ChoiceChip(
                  label: const Text('По типу'),
                  selected: _groupByType,
                  onSelected: (_) => setState(() => _groupByType = true),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 190),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final group in grouped.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 7, bottom: 4),
                        child: Text(
                          '${group.key} · ${group.value.length}',
                          style: AppText.mono(
                            size: 10.5,
                            ls: .2,
                            color: AppColors.textDim,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final note in group.value.take(5))
                            AppChip(
                              key: ValueKey('search-${note.id}'),
                              label: note.title,
                              onTap: () {
                                widget.repo.recordSearch(query);
                                final index = _scene.noteIndex[note.id];
                                if (index != null) {
                                  _select(_Sel(_Kind.note, index));
                                }
                              },
                            ),
                          if (group.value.length > 5)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              child: Text(
                                '+${group.value.length - 5}',
                                style: const TextStyle(
                                  color: AppColors.textFaint,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _semanticControl() => ValueListenableBuilder<SemanticProgress>(
    valueListenable: _semantic.progress,
    builder: (context, progress, _) {
      if (progress.phase == SemanticPhase.ready) {
        return const SizedBox.shrink();
      }
      if (progress.phase == SemanticPhase.downloading ||
          progress.phase == SemanticPhase.loading ||
          progress.phase == SemanticPhase.indexing) {
        final label = switch (progress.phase) {
          SemanticPhase.downloading =>
            'Загрузка модели · ${(progress.fraction * 100).round()}%',
          SemanticPhase.loading => 'Запуск модели…',
          SemanticPhase.indexing =>
            'Индексация заметок · ${progress.indexed}/${progress.total}',
          _ => '',
        };
        return Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.textDim,
                    fontSize: 12,
                  ),
                ),
              ),
              SizedBox(
                width: 52,
                child: LinearProgressIndicator(
                  value: progress.phase == SemanticPhase.downloading
                      ? progress.fraction
                      : progress.phase == SemanticPhase.indexing &&
                            progress.total > 0
                      ? progress.indexed / progress.total
                      : null,
                  minHeight: 3,
                ),
              ),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        child: AppButton(
          label: progress.phase == SemanticPhase.failed
              ? 'Повторить загрузку модели · 135 МБ'
              : 'Включить поиск по смыслу · 135 МБ',
          icon: Icons.auto_awesome_outlined,
          style: AppButtonStyle.ghost,
          onTap: _enableSemanticSearch,
        ),
      );
    },
  );

  Widget _chip(String label, _Sel target) =>
      AppChip(label: label, onTap: () => _select(target));

  /// Bottom sheet: slides up when something is selected, keeps its content
  /// while sliding out, and cross-fades when the selection changes.
  Widget _sheetFrame(bool open) {
    final maxH = MediaQuery.of(context).size.height * 0.46;
    final shown = _shown;
    return IgnorePointer(
      ignoring: !open,
      child: AnimatedSlide(
        offset: open ? Offset.zero : const Offset(0, 1.02),
        duration: Motion.slow,
        curve: Motion.emphasized,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0xF0141619),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: AppColors.line, width: .8)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.line,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      AnimatedSize(
                        duration: Motion.base,
                        curve: Motion.out,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: Motion.base,
                          switchInCurve: Motion.out,
                          transitionBuilder: (c, a) => FadeTransition(
                            opacity: a,
                            child: SlideTransition(
                              position: Tween(
                                begin: const Offset(0, .04),
                                end: Offset.zero,
                              ).animate(a),
                              child: c,
                            ),
                          ),
                          child: KeyedSubtree(
                            key: ValueKey(shown),
                            child: shown == null
                                ? const SizedBox(width: double.infinity)
                                : _sheetContent(shown),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheetContent(_Sel sel) {
    final sc = _scene;
    if (sel.kind == _Kind.core) {
      return _sheetBody(
        'Ядро',
        '${sc.classes.length} классов, ${sc.notes.length} заметок. '
            'Коснись скопления, класса или точки, чтобы подлететь.',
        [
          for (var i = 0; i < sc.classes.length; i++)
            if (sc.classes[i].c.isRoot)
              _chip(sc.classes[i].c.name, _Sel(_Kind.cls, i)),
        ],
      );
    }
    if (sel.kind == _Kind.cls) {
      if (sel.i >= sc.classes.length)
        return const SizedBox(width: double.infinity);
      final c = sc.classes[sel.i];
      final ids = sc.noteIdxInClass(sel.i);
      final parents = [
        for (final p in c.c.parentIds) sc.classById[p],
      ].whereType<_Cls>();
      final subs = [
        for (var i = 0; i < sc.classes.length; i++)
          if (sc.classes[i].c.parentIds.contains(c.c.id)) i,
      ];
      return _sheetBody(
        c.c.name,
        '${c.c.isRoot ? 'Корневой класс' : 'Входит в: ${parents.map((p) => p.c.name).join(', ')}'}'
        ' · заметок: ${ids.length}${c.c.encrypted ? ' · защищённый класс' : ''}',
        [
          for (final p in parents)
            _chip('↑ ${p.c.name}', _Sel(_Kind.cls, p.index)),
          for (final i in subs) _chip(sc.classes[i].c.name, _Sel(_Kind.cls, i)),
          for (final i in ids.take(12))
            _chip(sc.notes[i].n.title, _Sel(_Kind.note, i)),
        ],
        action: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            AppButton(
              label: 'Добавить заметку',
              icon: Icons.add_rounded,
              onTap: () => _openEditor(null, c.c.id),
            ),
            AppButton(
              label: 'Список и диаграммы',
              icon: Icons.insights_rounded,
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ClassDataPage(repo: widget.repo, classId: c.c.id),
                  ),
                );
                if (mounted) _reload();
              },
            ),
          ],
        ),
      );
    }
    if (sel.i >= sc.notes.length) return const SizedBox(width: double.infinity);
    final nt = sc.notes[sel.i];
    final n = nt.n;
    final kind = NoteKinds.byId(n.kind);
    final locked = widget.repo.isNoteEncrypted(n.id);
    final days = nt.days;
    final head = [
      kind.name,
      if (kind.hasStatus) NoteStatus.label(n.status),
      if (widget.repo.changedByAi(n.id)) 'изменено нейросетью',
    ].join(' · ');
    final date = n.eventAt == null
        ? ''
        : '${days! < 0
                  ? 'Дата прошла'
                  : days == 0
                  ? 'Сегодня'
                  : 'Через $days дн.'}'
              ' · ${_fmt(n.eventAt!)}\n';
    final facts = [
      for (final f in kind.fields)
        if (n.fields[f.key] != null && n.fields[f.key] != '')
          '${f.label}: ${f.type == FieldType.rating ? '★' : ''}${n.fields[f.key]}${f.unit == null ? '' : ' ${f.unit}'}',
    ].join('\n');
    final links = widget.repo.linksOf(n.id);
    final finishable =
        kind.hasStatus || n.repeat != 'none' || n.kind == 'habit';
    final done = n.status == NoteStatus.done;
    return _sheetBody(
      n.title,
      '$head\n$date${facts.isEmpty ? '' : '$facts\n'}'
              '${locked ? '🔒 Защищённая заметка. Открой её, чтобы прочитать.' : n.body}'
          .trim(),
      [
        for (final id in n.classIds)
          if (sc.classById[id] != null)
            _chip(
              sc.classById[id]!.c.name,
              _Sel(_Kind.cls, sc.classById[id]!.index),
            ),
        for (final l in links)
          if (sc.noteIndex[l.other.id] != null)
            _chip(
              '${l.outgoing ? '→' : '←'} ${l.other.title}',
              _Sel(_Kind.note, sc.noteIndex[l.other.id]!),
            ),
      ],
      leading: NoteIconHero(noteId: n.id, icon: NoteKindIcons.of(n.kind)),
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (finishable)
            AppButton(
              label: done ? 'Вернуть в работу' : 'Выполнено',
              icon: done ? Icons.undo_rounded : Icons.check_rounded,
              style: AppButtonStyle.filled,
              onTap: () {
                done
                    ? widget.repo.reopenNote(n.id)
                    : widget.repo.completeNote(n.id);
                _reload();
              },
            ),
          AppButton(
            label: 'Открыть',
            icon: Icons.edit_outlined,
            style: finishable ? AppButtonStyle.tonal : AppButtonStyle.filled,
            onTap: () => _openEditor(n),
          ),
        ],
      ),
    );
  }

  Widget _sheetBody(
    String title,
    String text,
    List<Widget> chips, {
    Widget? action,
    Widget? leading,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null) ...[
              Padding(padding: const EdgeInsets.only(top: 2), child: leading),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(
                Icons.close_rounded,
                size: 20,
                color: AppColors.textDim,
              ),
              onPressed: () => _select(null),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(
            text,
            style: const TextStyle(
              color: AppColors.textDim,
              height: 1.5,
              fontSize: 14,
            ),
          ),
        ),
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < chips.length; i++)
                Reveal(
                  delay: Duration(milliseconds: math.min(i, 8) * 30),
                  dy: 6,
                  child: chips[i],
                ),
            ],
          ),
        ],
        if (action != null) ...[
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerLeft, child: action),
        ],
      ],
    );
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}
