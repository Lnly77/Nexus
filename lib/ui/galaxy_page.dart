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
import 'home_page.dart';
import 'note_editor.dart';
import 'theme.dart';

/// The main screen: a galaxy. Every root class is a spiral arm, its classes are
/// bodies strung along the arm, every note is a star in the cloud around its
/// class. Drag to rotate, pinch or wheel to zoom, tap a body to fly to it.
/// Drawn natively with a CustomPainter (no webview), data comes from the
/// repository, so it always shows exactly the notes in the database.
class GalaxyPage extends StatefulWidget {
  const GalaxyPage({super.key, required this.repo});

  final Repository repo;

  @override
  State<GalaxyPage> createState() => _GalaxyPageState();
}

class _GalaxyPageState extends State<GalaxyPage>
    with SingleTickerProviderStateMixin {
  final _scene = _Scene();
  final _search = TextEditingController();
  final _fps = ValueNotifier<String>('');
  final _clock = Stopwatch()..start();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _fpsTime = 0;
  int _fpsFrames = 0;
  double _startRad = 50;
  int _lastMoveMs = 0;
  List<Note> _results = const [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _scene.build(widget.repo);
    _ticker = createTicker(_onTick)..start();
    // Labels are cached; drop the cache once the font has really loaded.
    GoogleFonts.pendingFonts([AppText.mono(), GoogleFonts.manrope()]).then((_) {
      if (mounted) _GalaxyPainter._tpCache.clear();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _search.dispose();
    _fps.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _scene.tick(dt);
    _fpsTime += dt;
    _fpsFrames++;
    if (_fpsTime > 0.5) {
      _fps.value = '${(_fpsFrames / _fpsTime).round()} fps';
      _fpsTime = 0;
      _fpsFrames = 0;
    }
  }

  void _reload() {
    setState(() {
      _shown = null;
      _scene.build(widget.repo, keepCamera: true);
      _runSearch(_search.text);
    });
  }

  void _select(_Sel? sel) => setState(() => _scene.setSel(sel));

  void _runSearch(String q) {
    final hasTokens = RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(q);
    if (!hasTokens) {
      _results = const [];
      _searching = false;
      _scene.matched = null;
      return;
    }
    _results = widget.repo.search(q);
    _searching = true;
    _scene.matched = {for (final n in _results) n.id};
  }

  Future<void> _openEditor([Note? note, String? classId]) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NoteEditorPage(repo: widget.repo, note: note, initialClassId: classId),
    ));
    if (mounted) _reload();
  }

  Future<void> _openList() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => HomePage(repo: widget.repo),
    ));
    if (mounted) _reload();
  }

  // ------------------------------------------------------------------ input

  void _onScaleStart(ScaleStartDetails d) {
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
      _scene.cam.goalRad = (_scene.cam.goalRad * math.exp(e.scrollDelta.dy * 0.0012))
          .clamp(3.0, _scene.maxRad);
    }
  }

  // --------------------------------------------------------------------- UI

  _Sel? _shown; // last selection, kept while the sheet slides out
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
      ..showSnackBar(SnackBar(
        content: Text('Добавлено $added заметок · всего ${_scene.notes.length}'),
        duration: const Duration(seconds: 2),
      ));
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
            child: Listener(
              onPointerSignal: _onWheel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                onTapUp: (d) => _select(_scene.pick(d.localPosition)),
                child: CustomPaint(painter: _GalaxyPainter(_scene)),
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
                  child: _searching ? _resultChips() : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          Positioned(
            right: 18,
            top: pad.top + 66,
            child: ValueListenableBuilder<String>(
              valueListenable: _fps,
              builder: (_, v, __) => Text(v, style: AppText.mono(size: 10, color: AppColors.textFaint)),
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
              onTap: () => _openEditor(),
              scale: .9,
              child: Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.accent),
                child: const Icon(Icons.add_rounded, color: AppColors.space, size: 28),
              ),
            ),
          ),
          Align(alignment: Alignment.bottomCenter, child: _sheetFrame(sel != null)),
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
            Text('ПУСТО', style: AppText.mono(size: 11, ls: 2.4, color: AppColors.textFaint)),
            const SizedBox(height: 12),
            const Text(
              'Здесь появится\nтвоя карта мыслей',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, height: 1.2),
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
              child: TextField(
                controller: _search,
                onChanged: (q) => setState(() => _runSearch(q)),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Найти заметку',
                  fillColor: const Color(0xE6141619),
                  prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppColors.textDim),
                  suffixIcon: AnimatedSwitcher(
                    duration: Motion.fast,
                    child: _search.text.isEmpty
                        ? const SizedBox(key: ValueKey('empty'), width: 0, height: 0)
                        : IconButton(
                            key: const ValueKey('clear'),
                            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textDim),
                            onPressed: () {
                              _search.clear();
                              setState(() => _runSearch(''));
                            },
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AppIconButton(
              icon: Icons.center_focus_strong_outlined,
              tooltip: 'К ядру',
              onTap: () => _select(null),
            ),
            const SizedBox(width: 8),
            AppIconButton(
              icon: Icons.view_list_rounded,
              tooltip: 'Список заметок',
              onTap: _openList,
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _results.isEmpty ? 'НИЧЕГО НЕ НАЙДЕНО' : 'НАЙДЕНО · ${_results.length}',
            style: AppText.mono(size: 10.5, ls: 1.2, color: AppColors.textFaint),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < math.min(8, _results.length); i++)
                Reveal(
                  key: ValueKey(_results[i].id),
                  delay: Duration(milliseconds: 35 * i),
                  dy: 6,
                  child: AppChip(
                    label: _results[i].title,
                    onTap: () {
                      final k = _scene.noteIndex[_results[i].id];
                      if (k != null) _select(_Sel(_Kind.note, k));
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, _Sel target) => AppChip(label: label, onTap: () => _select(target));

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
                              position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a),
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
            if (sc.classes[i].c.isRoot) _chip(sc.classes[i].c.name, _Sel(_Kind.cls, i)),
        ],
      );
    }
    if (sel.kind == _Kind.cls) {
      if (sel.i >= sc.classes.length) return const SizedBox(width: double.infinity);
      final c = sc.classes[sel.i];
      final ids = sc.noteIdxInClass(sel.i);
      final parents = [for (final p in c.c.parentIds) sc.classById[p]].whereType<_Cls>();
      final subs = [
        for (var i = 0; i < sc.classes.length; i++)
          if (sc.classes[i].c.parentIds.contains(c.c.id)) i,
      ];
      return _sheetBody(
        c.c.name,
        '${c.c.isRoot ? 'Корневой класс' : 'Входит в: ${parents.map((p) => p.c.name).join(', ')}'}'
            ' · заметок: ${ids.length}${c.c.encrypted ? ' · защищённый класс' : ''}',
        [
          for (final p in parents) _chip('↑ ${p.c.name}', _Sel(_Kind.cls, p.index)),
          for (final i in subs) _chip(sc.classes[i].c.name, _Sel(_Kind.cls, i)),
          for (final i in ids.take(12)) _chip(sc.notes[i].n.title, _Sel(_Kind.note, i)),
        ],
        action: AppButton(
          label: 'Добавить сюда заметку',
          icon: Icons.add_rounded,
          onTap: () => _openEditor(null, c.c.id),
        ),
      );
    }
    if (sel.i >= sc.notes.length) return const SizedBox(width: double.infinity);
    final nt = sc.notes[sel.i];
    final n = nt.n;
    final locked = widget.repo.isNoteEncrypted(n.id);
    final days = nt.days;
    final date = n.eventAt == null
        ? ''
        : '${days! < 0 ? 'Дата прошла' : days == 0 ? 'Сегодня' : 'Через $days дн.'}'
            ' · ${_fmt(n.eventAt!)}\n';
    return _sheetBody(
      n.title,
      locked ? '$date🔒 Защищённая заметка. Открой её, чтобы прочитать.' : '$date${n.body}',
      [
        for (final id in n.classIds)
          if (sc.classById[id] != null)
            _chip(sc.classById[id]!.c.name, _Sel(_Kind.cls, sc.classById[id]!.index)),
      ],
      action: AppButton(
        label: 'Открыть',
        icon: Icons.edit_outlined,
        style: AppButtonStyle.filled,
        onTap: () => _openEditor(n),
      ),
    );
  }

  Widget _sheetBody(String title, String text, List<Widget> chips, {Widget? action}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, height: 1.25),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textDim),
              onPressed: () => _select(null),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(text, style: const TextStyle(color: AppColors.textDim, height: 1.5, fontSize: 14)),
        ),
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < chips.length; i++)
                Reveal(delay: Duration(milliseconds: math.min(i, 8) * 30), dy: 6, child: chips[i]),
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

// ============================================================ scene and data
//
// The picture: a vault in the middle and a cluster for every root class around
// it, strung together by thin lines with beads on them. A cluster is a cloud of
// coloured points (notes) around bright hubs (the classes below the root). A
// dotted ring marks its edge. Zoom in and the hubs get names and thin lines to
// their notes. More notes mean bigger clusters, more classes mean more clusters
// placed further out, so the whole picture only ever grows outwards.

enum _Kind { core, cls, note }

class _Sel {
  const _Sel(this.kind, [this.i = -1]);
  final _Kind kind;
  final int i;

  @override
  bool operator ==(Object other) => other is _Sel && other.kind == kind && other.i == i;

  @override
  int get hashCode => Object.hash(kind, i);
}


Color _w(double a) => Color.fromRGBO(255, 255, 255, a.clamp(0.0, 1.0));

/// Packs hue (0..1), saturation and lightness into 0xFFRRGGBB.
int _hsl(double h, double s, double l) {
  double comp(double p, double q, double t) {
    var x = t;
    if (x < 0) x += 1;
    if (x > 1) x -= 1;
    if (x < 1 / 6) return p + (q - p) * 6 * x;
    if (x < 1 / 2) return q;
    if (x < 2 / 3) return p + (q - p) * (2 / 3 - x) * 6;
    return p;
  }

  final hh = h - h.floorToDouble();
  final q = l < .5 ? l * (1 + s) : l + s - l * s;
  final p = 2 * l - q;
  final r = (comp(p, q, hh + 1 / 3) * 255).round().clamp(0, 255);
  final g = (comp(p, q, hh) * 255).round().clamp(0, 255);
  final b = (comp(p, q, hh - 1 / 3) * 255).round().clamp(0, 255);
  return 0xFF000000 | (r << 16) | (g << 8) | b;
}

int _hash(String s) {
  var h = 0x811C9DC5;
  for (final u in s.codeUnits) {
    h ^= u;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// A class as a hub: a bright dot inside the cloud of its cluster.
class _Cls {
  _Cls(this.c, this.index);
  final NoteClass c;
  final int index;
  int cluster = 0, depth = 0, parent = -1, count = 0; // count: notes whose main class this is
  int col = 0xFFFFFFFF;
  double hue = 0, hr = 2, extent = 2; // cloud radius of its own notes / of the whole subtree
  List<int> kids = [];
  double lx = 0, ly = 0, lz = 0; // place inside the cluster
  double ox = 0, oy = 0, oz = 0; // growth drift, eases to 0
  Set<String> subtree = const {};
  // Filled by the painter.
  double wx = 0, wy = 0, wz = 0, sx = 0, sy = 0, sz = 1, rad = 6;
  bool vis = false;
}

/// One cluster: the vault itself (root == -1) or a root class with everything below it.
class _Cluster {
  _Cluster(this.index, this.root);
  final int index;
  final int root; // index into classes, -1 for the vault
  String name = '';
  int count = 0;
  double r = 4; // radius of the cloud plus margin
  double cx = 0, cz = 0, ox = 0, oz = 0; // place on the plane, growth drift
  double spinRate = .04, phase = 0;
  double get px => cx + ox;
  double get pz => cz + oz;
  // Filled by the painter.
  double sx = 0, sy = 0, sz = 1, sr = 0, cs = 1, sn = 0;
  bool vis = false;
  double get detail => ((sr - 70) / 110).clamp(0.0, 1.0).toDouble();
}

class _Nt {
  _Nt(this.n);
  final Note n;
  int hub = -1, cluster = 0, color = 0xFFFFFFFF;
  double lx = 0, ly = 0, lz = 0; // place inside the cluster
  double ox = 0, oy = 0, oz = 0, appear = 1; // growth drift, fade-in
  int? days;
  double size = 1, tw = 0, bright = 1;
  double wx = 0, wy = 0, wz = 0, sx = 0, sy = 0, sz = 1;
  bool vis = false;
}

class _Cam {
  double th = 0.5, ph = 1.0, rad = 140, goalRad = 56, vth = 0, vph = 0;
  double tx = 0, ty = 0, tz = 0;
  double px = 0, py = 0, pz = 0;
  double fx = 0, fy = 0, fz = 0, rx = 0, ry = 0, rz = 0, ux = 0, uy = 0, uz = 0;
  double focal = 1, cx = 0, cy = 0;

  void update(Size s) {
    final sp = math.sin(ph);
    px = tx + rad * sp * math.cos(th);
    py = ty + rad * math.cos(ph);
    pz = tz + rad * sp * math.sin(th);
    var dx = tx - px, dy = ty - py, dz = tz - pz;
    final l = math.sqrt(dx * dx + dy * dy + dz * dz);
    dx /= l;
    dy /= l;
    dz /= l;
    fx = dx;
    fy = dy;
    fz = dz;
    // right = forward x up(0,1,0)
    var qx = -dz, qz = dx;
    final ql = math.sqrt(qx * qx + qz * qz);
    qx /= ql;
    qz /= ql;
    rx = qx;
    ry = 0;
    rz = qz;
    // up = right x forward
    ux = ry * fz - rz * fy;
    uy = rz * fx - rx * fz;
    uz = rx * fy - ry * fx;
    focal = (s.height / 2) / math.tan(25 * math.pi / 180);
    cx = s.width / 2;
    cy = s.height / 2;
  }

  /// Writes screen x, y and depth into [o]. False if the point is behind.
  bool project(double x, double y, double z, List<double> o) {
    final dx = x - px, dy = y - py, dz = z - pz;
    final zc = dx * fx + dy * fy + dz * fz;
    if (zc < 0.2) return false;
    o[0] = cx + (dx * rx + dy * ry + dz * rz) / zc * focal;
    o[1] = cy - (dx * ux + dy * uy + dz * uz) / zc * focal;
    o[2] = zc;
    return true;
  }
}


class _Scene extends ChangeNotifier {
  final cam = _Cam();
  List<_Cls> classes = [];
  List<_Nt> notes = [];
  List<_Cluster> clusters = [];
  Map<String, _Cls> classById = {};
  Map<String, int> noteIndex = {};
  final List<List<int>> tree = []; // links between clusters: [a, b]
  final List<List<int>> cross = []; // extra parents: [class a, class b]
  Float32List stars = Float32List(0);
  double time = 0, homeRad = 60, maxRad = 120, reach = 20, spread = 1;
  bool dragging = false, morphing = false, painted = false;
  _Sel? sel;
  Set<int>? related; // classes lit up for the selection
  Set<String>? matched; // note ids found by the search

  double _g(math.Random r) => r.nextDouble() + r.nextDouble() - 1;

  void build(Repository repo, {bool keepCamera = false}) {
    final cs = repo.classes();
    final ns = repo.allNotes();
    // Hubs and clouds get a little more room as the vault grows.
    spread = 1 + .3 * math.log(1 + ns.length / 300.0);

    // Where everything is now, for the growth animation.
    final animate = keepCamera && painted && notes.isNotEmpty;
    final oldN = {for (final n in notes) n.n.id: [n.wx, n.wy, n.wz]};
    final oldH = {for (final c in classes) c.c.id: [c.wx, c.wy, c.wz]};
    final oldK = {
      for (final k in clusters) (k.root < 0 ? '' : classes[k.root].c.id): [k.cx + k.ox, k.cz + k.oz],
    };

    // ---- classes: the main parent builds the tree, the root above is the cluster
    final byId = {for (var i = 0; i < cs.length; i++) cs[i].id: i};
    final parent = List<int>.filled(cs.length, -1);
    for (var i = 0; i < cs.length; i++) {
      final p = cs[i].parentIds;
      if (p.isNotEmpty && byId.containsKey(p.first)) parent[i] = byId[p.first]!;
    }
    for (var i = 0; i < cs.length; i++) {
      var j = i, steps = 0;
      while (parent[j] >= 0 && steps <= cs.length) {
        j = parent[j];
        steps++;
      }
      if (steps > cs.length) parent[i] = -1; // a cycle (not possible through the repository)
    }
    classes = [for (var i = 0; i < cs.length; i++) _Cls(cs[i], i)];
    classById = {for (final c in classes) c.c.id: c};
    final rootOf = List<int>.filled(cs.length, 0);
    for (var i = 0; i < cs.length; i++) {
      var j = i, d = 0;
      while (parent[j] >= 0) {
        j = parent[j];
        d++;
      }
      rootOf[i] = j;
      classes[i].depth = d;
      classes[i].parent = parent[i];
      classes[i].hue = (i * .61803398875 + .08) % 1.0;
      classes[i].col = _hsl(classes[i].hue, .62, .74);
      if (parent[i] >= 0) classes[parent[i]].kids.add(i);
    }

    // ---- how many notes each hub owns
    final cnt = List<int>.filled(cs.length, 0);
    var orphans = 0;
    for (final n in ns) {
      final cid = n.primaryClassId ?? (n.classIds.isEmpty ? null : n.classIds.first);
      final k = cid == null ? null : byId[cid];
      if (k != null) {
        cnt[k]++;
      } else {
        orphans++;
      }
    }
    for (var i = 0; i < cs.length; i++) {
      classes[i].count = cnt[i];
      classes[i].hr = (1.5 + .62 * math.sqrt(cnt[i])) * spread;
    }

    // ---- sizes bottom-up, places top-down: the children of a hub sit on a
    // sphere around it, far enough out that their clouds do not overlap
    final byDepth = List<int>.generate(cs.length, (i) => i)
      ..sort((a, b) => classes[b].depth.compareTo(classes[a].depth));
    final ring = List<double>.filled(cs.length, 0);
    for (final i in byDepth) {
      final c = classes[i];
      if (c.kids.isEmpty) {
        c.extent = c.hr;
        continue;
      }
      var mk = 0.0;
      for (final k in c.kids) {
        mk = math.max(mk, classes[k].extent);
      }
      final n = c.kids.length;
      ring[i] = math.max(.6 * c.hr + 1.4 * mk, 1.8 * mk * math.sqrt(n / 12.57));
      c.extent = math.max(c.hr, ring[i] + mk);
    }
    for (final i in byDepth.reversed) {
      final c = classes[i];
      final n = c.kids.length;
      if (n == 0) continue;
      final rot = math.Random(_hash(c.c.id)).nextDouble() * 2 * math.pi;
      for (var k = 0; k < n; k++) {
        final y = 1 - (k + .5) * 2 / n;
        final rr = math.sqrt(math.max(0.0, 1 - y * y));
        final phi = rot + k * 2.399963;
        final kid = classes[c.kids[k]];
        kid.lx = c.lx + math.cos(phi) * rr * ring[i];
        kid.ly = c.ly + y * .75 * ring[i];
        kid.lz = c.lz + math.sin(phi) * rr * ring[i];
      }
    }

    // ---- clusters: the vault first, then one per root class
    final coreHr = (1.8 + .62 * math.sqrt(orphans)) * spread;
    final core = _Cluster(0, -1)
      ..name = 'Мой мозг'
      ..r = coreHr + 1.6
      ..spinRate = .03;
    clusters = [core];
    final clusterOfRoot = <int, int>{};
    for (var i = 0; i < cs.length; i++) {
      if (parent[i] >= 0) continue;
      final k = _Cluster(clusters.length, i)
        ..name = classes[i].c.name
        ..r = classes[i].extent + 1.6;
      final rnd = math.Random(_hash(classes[i].c.id) ^ 0x3c1);
      k.spinRate = (.03 + .04 * rnd.nextDouble()) * (rnd.nextBool() ? 1 : -1);
      k.phase = rnd.nextDouble() * 2 * math.pi;
      clusterOfRoot[i] = k.index;
      clusters.add(k);
    }
    for (var i = 0; i < cs.length; i++) {
      classes[i].cluster = clusterOfRoot[rootOf[i]] ?? 0;
    }

    // ---- notes: a random point in a ball around the hub, denser in the middle
    final now = DateTime.now();
    notes = [];
    noteIndex = {};
    for (final n in ns) {
      final nt = _Nt(n);
      final cid = n.primaryClassId ?? (n.classIds.isEmpty ? null : n.classIds.first);
      final k = cid == null ? null : byId[cid];
      final rnd = math.Random(_hash(n.id));
      var hr = coreHr, hx = 0.0, hy = 0.0, hz = 0.0, hue = .93;
      if (k != null) {
        final c = classes[k];
        nt.hub = k;
        nt.cluster = c.cluster;
        hr = c.hr;
        hx = c.lx;
        hy = c.ly;
        hz = c.lz;
        hue = c.hue;
      }
      var dx = _g(rnd), dy = _g(rnd), dz = _g(rnd);
      final len = math.max(1e-6, math.sqrt(dx * dx + dy * dy + dz * dz));
      final rr = hr * math.pow(rnd.nextDouble(), .55);
      nt.lx = hx + dx / len * rr;
      nt.ly = hy + dy / len * rr * .75;
      nt.lz = hz + dz / len * rr;
      nt.color = _hsl(hue + (rnd.nextDouble() - .5) * .05, k == null ? .35 : .6 + .15 * rnd.nextDouble(),
          .66 + .16 * rnd.nextDouble());
      nt.size = .8 + rnd.nextDouble() * .5;
      nt.tw = rnd.nextDouble() * 6.28;
      nt.bright = .75 + rnd.nextDouble() * .25;
      if (n.eventAt != null) nt.days = (n.eventAt!.difference(now).inMinutes / 1440).ceil();
      clusters[nt.cluster].count++;
      noteIndex[n.id] = notes.length;
      notes.add(nt);
    }

    // ---- put the clusters on the plane: each takes the nearest free spot to
    // the middle, starting from its own preferred direction
    for (var i = 1; i < clusters.length; i++) {
      final cl = clusters[i];
      final rnd = math.Random(_hash(classes[cl.root].c.id) ^ 0x51);
      final pref = i * 2.399963 + rnd.nextDouble() * .8;
      final gap = 3.5 + .12 * cl.r;
      var found = false;
      for (var step = 0; !found && step < 4000; step++) {
        final dist = core.r + cl.r + gap + step * 1.2;
        final nAng = math.max(16, (2 * math.pi * dist / (cl.r * .6 + 2)).ceil());
        for (var a = 0; a < nAng && !found; a++) {
          final off = ((a + 1) ~/ 2) * (a.isOdd ? 1 : -1) * 2 * math.pi / nAng;
          final x = math.cos(pref + off) * dist, z = math.sin(pref + off) * dist;
          var ok = true;
          for (var j = 0; j < i; j++) {
            final o = clusters[j];
            final ddx = x - o.cx, ddz = z - o.cz, need = cl.r + o.r + gap;
            if (ddx * ddx + ddz * ddz < need * need) {
              ok = false;
              break;
            }
          }
          if (ok) {
            cl.cx = x;
            cl.cz = z;
            found = true;
          }
        }
      }
    }
    tree.clear();
    for (var i = 1; i < clusters.length; i++) {
      var best = 0;
      var bd = double.infinity;
      for (var j = 0; j < i; j++) {
        final ddx = clusters[i].cx - clusters[j].cx, ddz = clusters[i].cz - clusters[j].cz;
        final d = ddx * ddx + ddz * ddz;
        if (d < bd) {
          bd = d;
          best = j;
        }
      }
      tree.add([i, best]);
    }
    cross.clear();
    for (var i = 0; i < cs.length; i++) {
      for (final p in cs[i].parentIds.skip(1)) {
        final j = byId[p];
        if (j != null) cross.add([i, j]);
      }
    }

    var rch = core.r;
    for (final k in clusters) {
      rch = math.max(rch, math.sqrt(k.cx * k.cx + k.cz * k.cz) + k.r);
    }
    reach = rch;
    // Sized for a portrait screen; the opening view stays readable however big it gets.
    homeRad = (reach * 4.5 + 10).clamp(40.0, 520.0).toDouble();
    maxRad = (reach * 6 + 60).clamp(100.0, 60000.0).toDouble();

    // ---- subtrees (all parents count, so a class with two parents is in both)
    final children = <String, List<String>>{};
    for (final c in cs) {
      for (final p in c.parentIds) {
        (children[p] ??= []).add(c.id);
      }
    }
    for (final c in classes) {
      final s = <String>{};
      void walk(String id) {
        if (!s.add(id)) return;
        for (final ch in children[id] ?? const <String>[]) {
          walk(ch);
        }
      }

      walk(c.c.id);
      c.subtree = s;
    }
    _ancCache.clear();

    // ---- growth animation: everything starts where it was and drifts to its new place
    if (animate) {
      double nx(_Cluster k, double lx, double lz) => k.cx + lx * math.cos(k.phase + time * k.spinRate) - lz * math.sin(k.phase + time * k.spinRate);
      double nz(_Cluster k, double lx, double lz) => k.cz + lx * math.sin(k.phase + time * k.spinRate) + lz * math.cos(k.phase + time * k.spinRate);
      for (final n in notes) {
        final o = oldN[n.n.id];
        if (o == null) {
          n.appear = 0;
          continue;
        }
        final k = clusters[n.cluster];
        n.ox = o[0] - nx(k, n.lx, n.lz);
        n.oy = o[1] - n.ly;
        n.oz = o[2] - nz(k, n.lx, n.lz);
      }
      for (final c in classes) {
        final o = oldH[c.c.id];
        if (o == null) continue;
        final k = clusters[c.cluster];
        c.ox = o[0] - nx(k, c.lx, c.lz);
        c.oy = o[1] - c.ly;
        c.oz = o[2] - nz(k, c.lx, c.lz);
      }
      for (final k in clusters) {
        final o = oldK[k.root < 0 ? '' : classes[k.root].c.id];
        if (o == null) continue;
        k.ox = o[0] - k.cx;
        k.oz = o[1] - k.cz;
      }
      morphing = true;
    } else {
      morphing = false;
    }

    final rs = math.Random(11);
    const ns2 = 700;
    stars = Float32List(ns2 * 3);
    for (var i = 0; i < ns2; i++) {
      double x, y, z, l;
      do {
        x = rs.nextDouble() * 2 - 1;
        y = rs.nextDouble() * 2 - 1;
        z = rs.nextDouble() * 2 - 1;
        l = x * x + y * y + z * z;
      } while (l > 1 || l < 0.01);
      final k = 1 / math.sqrt(l);
      stars[i * 3] = x * k;
      stars[i * 3 + 1] = y * k;
      stars[i * 3 + 2] = z * k;
    }

    if (!keepCamera) {
      cam.th = .4;
      cam.ph = .6;
      cam.rad = homeRad * 2.2;
    }
    cam.goalRad = homeRad;
    sel = null;
    related = null;
    notifyListeners();
  }

  List<int> noteIdxInClass(int ci) {
    final s = classes[ci].subtree;
    return [
      for (var i = 0; i < notes.length; i++)
        if (notes[i].n.classIds.any(s.contains)) i,
    ];
  }

  final _ancCache = <int, Set<int>>{};

  Set<int> ancestorsOf(int ci) => _ancCache.putIfAbsent(ci, () {
        final out = <int>{};
        void up(int i) {
          if (!out.add(i)) return;
          for (final p in classes[i].c.parentIds) {
            final pc = classById[p];
            if (pc != null) up(pc.index);
          }
        }

        up(ci);
        return out;
      });

  void setSel(_Sel? s) {
    sel = s;
    related = null;
    if (s == null || s.kind == _Kind.core) {
      cam.goalRad = s == null ? homeRad : math.max(20.0, clusters[0].r * 3 + 6);
      return;
    }
    final rel = <int>{};
    if (s.kind == _Kind.cls) {
      final c = classes[s.i];
      cam.goalRad = c.parent < 0 ? clusters[c.cluster].r * 3.2 + 6 : c.extent * 3.4 + 5;
      rel.addAll(ancestorsOf(s.i));
      for (final id in c.subtree) {
        final x = classById[id];
        if (x != null) rel.add(x.index);
      }
    } else {
      final n = notes[s.i];
      cam.goalRad = math.max(7.0, (n.hub >= 0 ? classes[n.hub].hr : 4.0) * .9 + 4);
      for (final id in n.n.classIds) {
        final c = classById[id];
        if (c != null) rel.addAll(ancestorsOf(c.index));
      }
    }
    related = rel;
  }

  void tick(double dt) {
    time += dt;
    if (morphing) {
      final kd = math.exp(-dt * 2.2), ka = 1 - math.exp(-dt * 2.6);
      var rest = 0.0;
      for (final k in clusters) {
        k.ox *= kd;
        k.oz *= kd;
        rest = math.max(rest, k.ox.abs() + k.oz.abs());
      }
      for (final c in classes) {
        c.ox *= kd;
        c.oy *= kd;
        c.oz *= kd;
        rest = math.max(rest, c.ox.abs() + c.oy.abs() + c.oz.abs());
      }
      for (final n in notes) {
        n.ox *= kd;
        n.oy *= kd;
        n.oz *= kd;
        n.appear += (1 - n.appear) * ka;
        rest = math.max(rest, n.ox.abs() + n.oy.abs() + n.oz.abs() + (1 - n.appear));
      }
      if (rest < .01) morphing = false;
    }
    if (!dragging) {
      cam.th += cam.vth * dt;
      cam.ph = (cam.ph + cam.vph * dt).clamp(0.15, 2.99);
      final k = math.exp(-dt * 3.5);
      cam.vth *= k;
      cam.vph *= k;
      if (sel == null && cam.vth.abs() < 0.02) cam.th += dt * 0.02; // slow drift
    }
    final k4 = 1 - math.exp(-dt * 4), k5 = 1 - math.exp(-dt * 5);
    cam.rad += (cam.goalRad - cam.rad) * k4;
    var gx = 0.0, gy = 0.0, gz = 0.0;
    final s = sel;
    if (s != null && s.kind == _Kind.cls) {
      final c = classes[s.i];
      gx = c.wx;
      gy = c.wy;
      gz = c.wz;
    } else if (s != null && s.kind == _Kind.note) {
      final n = notes[s.i];
      gx = n.wx;
      gy = n.wy;
      gz = n.wz;
    }
    cam.tx += (gx - cam.tx) * k5;
    cam.ty += (gy - cam.ty) * k5;
    cam.tz += (gz - cam.tz) * k5;
    notifyListeners();
  }

  /// Uses the screen positions of the last painted frame. Notes and hubs win
  /// over the cluster they are in; tapping the cloud itself picks the cluster.
  _Sel? pick(Offset p) {
    _Sel? best;
    var bd = double.infinity;
    for (final c in classes) {
      if (!c.vis) continue;
      final d = math.sqrt(math.pow(p.dx - c.sx, 2) + math.pow(p.dy - c.sy, 2));
      if (d < math.max(18.0, c.rad + 8) && d * .85 < bd) {
        bd = d * .85;
        best = _Sel(_Kind.cls, c.index);
      }
    }
    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      if (!n.vis) continue;
      final d = math.sqrt(math.pow(p.dx - n.sx, 2) + math.pow(p.dy - n.sy, 2));
      if (d < 15 && d < bd) {
        bd = d;
        best = _Sel(_Kind.note, i);
      }
    }
    if (best != null) return best;
    var bk = -1;
    var br = double.infinity;
    for (final k in clusters) {
      if (!k.vis) continue;
      final d = math.sqrt(math.pow(p.dx - k.sx, 2) + math.pow(p.dy - k.sy, 2));
      if (d < k.sr * 1.1 && d / k.sr < br) {
        br = d / k.sr;
        bk = k.index;
      }
    }
    if (bk < 0) return null;
    final k = clusters[bk];
    return k.root < 0 ? const _Sel(_Kind.core) : _Sel(_Kind.cls, k.root);
  }
}

// ================================================================== painter

class _GalaxyPainter extends CustomPainter {
  _GalaxyPainter(this.s) : super(repaint: s);

  final _Scene s;
  final _o = List<double>.filled(3, 0);
  Float32List _tmp = Float32List(0);
  Float32List _lines = Float32List(0);
  Float32List _xf = Float32List(0);
  Float32List _rc = Float32List(0);
  Int32List _cl = Int32List(0);
  ui.Image? _dot;
  static const _dotPx = 64.0;
  static final _tpCache = <String, TextPainter>{};

  Object? _hitFor;
  Set<int> _hitHubs = const {};
  Set<int> _hitClusters = const {};

  /// A soft round dot: bright core, quick falloff, faint halo. Tinted per
  /// instance by drawRawAtlas.
  ui.Image _makeDot() {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    const mid = Offset(32, 32);
    c.drawCircle(
      mid,
      32,
      Paint()
        ..shader = ui.Gradient.radial(
          mid,
          32,
          [_w(1), _w(.95), _w(.4), _w(.09), _w(0)],
          [0, .12, .26, .55, 1],
        ),
    );
    final pic = rec.endRecording();
    final img = pic.toImageSync(64, 64);
    pic.dispose();
    return img;
  }

  TextPainter _tp(String text, double size, double alpha,
      {bool mono = false, double ls = 0, FontWeight w = FontWeight.w600}) {
    if (_tpCache.length > 600) _tpCache.clear();
    final sz = (size * 2).round() / 2;
    final key = '$text|$sz|${(alpha * 20).round()}|$mono|$ls|${w.index}';
    return _tpCache.putIfAbsent(key, () {
      final base = mono
          ? AppText.mono(size: sz, color: _w(alpha), ls: ls)
          : GoogleFonts.manrope(fontSize: sz, color: _w(alpha), letterSpacing: ls, fontWeight: w);
      return TextPainter(
        text: TextSpan(
          text: text,
          style: base.copyWith(
            shadows: const [Shadow(blurRadius: 6, color: Colors.black), Shadow(blurRadius: 2, color: Colors.black)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  Color _argb(int rgb, double a) => Color(((a.clamp(0.0, 1.0) * 255).round() << 24) | (rgb & 0xFFFFFF));

  /// Hubs and clusters that contain search hits (cached per search result).
  void _prepareHits() {
    final m = s.matched;
    if (identical(m, _hitFor)) return;
    _hitFor = m;
    final hubs = <int>{}, cl = <int>{};
    if (m != null) {
      for (final n in s.notes) {
        if (!m.contains(n.n.id)) continue;
        cl.add(n.cluster);
        for (final id in n.n.classIds) {
          final c = s.classById[id];
          if (c != null) hubs.addAll(s.ancestorsOf(c.index));
        }
      }
    }
    _hitHubs = hubs;
    _hitClusters = cl;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cam = s.cam;
    cam.update(size);
    final t = s.time;
    final f = cam.focal;
    final o = _o;
    s.painted = true;
    _prepareHits();
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.space);

    // ---- far stars, very faint
    final sn = s.stars.length ~/ 3;
    if (_tmp.length < sn * 2) _tmp = Float32List(sn * 2);
    var k = 0;
    for (var i = 0; i < sn; i++) {
      if (cam.project(cam.px + s.stars[i * 3] * 600, cam.py + s.stars[i * 3 + 1] * 600,
          cam.pz + s.stars[i * 3 + 2] * 600, o)) {
        _tmp[k++] = o[0];
        _tmp[k++] = o[1];
      }
    }
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.sublistView(_tmp, 0, k),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.2
        ..color = _w(.22),
    );

    // ---- clusters: screen place and size, turn angle
    for (final c in s.clusters) {
      c.vis = cam.project(c.px, 0, c.pz, o);
      if (c.vis) {
        c.sx = o[0];
        c.sy = o[1];
        c.sz = o[2];
        c.sr = c.r * f / c.sz;
      }
      final a = c.phase + t * c.spinRate;
      c.cs = math.cos(a);
      c.sn = math.sin(a);
    }

    // ---- hubs: world and screen place
    for (final c in s.classes) {
      final cl = s.clusters[c.cluster];
      c.wx = cl.cx + c.lx * cl.cs - c.lz * cl.sn + c.ox;
      c.wy = c.ly + c.oy;
      c.wz = cl.cz + c.lx * cl.sn + c.lz * cl.cs + c.oz;
      c.vis = cam.project(c.wx, c.wy, c.wz, o);
      if (c.vis) {
        c.sx = o[0];
        c.sy = o[1];
        c.sz = o[2];
        c.rad = ((.5 + .1 * math.sqrt(c.count + 1)) * f / c.sz).clamp(3.5, 26.0).toDouble() *
            (c.parent < 0 ? 1.0 : .82);
      }
    }

    final sel = s.sel;
    final m = s.matched;
    int? selCluster;
    Set<String>? selSub;
    if (sel != null && sel.kind == _Kind.cls) {
      selCluster = s.classes[sel.i].cluster;
      selSub = s.classes[sel.i].subtree;
    } else if (sel != null && sel.kind == _Kind.note) {
      selCluster = s.notes[sel.i].cluster;
    }

    // ---- dotted rings round the clusters (on the plane, so they tilt with the view)
    const ringN = 96;
    for (final c in s.clusters) {
      if (!c.vis || c.sr < 9) continue;
      final rr = c.r * 1.1;
      final turn = t * .05 * (c.index.isEven ? 1 : -1);
      if (_tmp.length < ringN * 2) _tmp = Float32List(ringN * 2);
      k = 0;
      for (var i = 0; i < ringN; i++) {
        final a = i / ringN * 2 * math.pi + turn;
        if (cam.project(c.px + math.cos(a) * rr, 0, c.pz + math.sin(a) * rr, o)) {
          _tmp[k++] = o[0];
          _tmp[k++] = o[1];
        }
      }
      final lit = _hitClusters.contains(c.index) || selCluster == c.index;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_tmp, 0, k),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = lit ? 2.0 : 1.5
          ..color = _w(lit ? .7 : (m != null ? .16 : .38)),
      );
    }

    // ---- lines between clusters, with beads that travel along them
    final linkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..color = _w(.26);
    final p2 = List<double>.filled(3, 0);
    for (var li = 0; li < s.tree.length; li++) {
      final a = s.clusters[s.tree[li][0]], b = s.clusters[s.tree[li][1]];
      var dx = b.px - a.px, dz = b.pz - a.pz;
      final len = math.sqrt(dx * dx + dz * dz);
      if (len < (a.r + b.r) * 1.15) continue;
      dx /= len;
      dz /= len;
      final ax = a.px + dx * a.r * 1.12, az = a.pz + dz * a.r * 1.12;
      final bx = b.px - dx * b.r * 1.12, bz = b.pz - dz * b.r * 1.12;
      if (!cam.project(ax, 0, az, o) || !cam.project(bx, 0, bz, p2)) continue;
      canvas.drawLine(Offset(o[0], o[1]), Offset(p2[0], p2[1]), linkPaint);
      for (var bi = 0; bi < 2; bi++) {
        final u = (t * .05 + li * .31 + bi * .5) % 1.0;
        if (!cam.project(ax + (bx - ax) * u, 0, az + (bz - az) * u, o)) continue;
        final at = Offset(o[0], o[1]);
        canvas.drawCircle(
          at,
          7,
          Paint()
            ..shader = ui.Gradient.radial(at, 7, [_w(.5), _w(0)])
            ..blendMode = BlendMode.plus,
        );
        canvas.drawCircle(at, 2.1, Paint()..color = _w(.95));
      }
    }
    // extra parents: a stronger line between the two hubs
    final crossPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _w(.34);
    for (final l in s.cross) {
      final a = s.classes[l[0]], b = s.classes[l[1]];
      if (a.vis && b.vis) canvas.drawLine(Offset(a.sx, a.sy), Offset(b.sx, b.sy), crossPaint);
    }

    // ---- notes: world and screen place, one batched sprite draw
    final nn = s.notes.length;
    if (_cl.length < nn) {
      _xf = Float32List(nn * 4);
      _rc = Float32List(nn * 4);
      _cl = Int32List(nn);
      for (var i = 0; i < nn; i++) {
        _rc[i * 4 + 2] = _dotPx;
        _rc[i * 4 + 3] = _dotPx;
      }
    }
    _dot ??= _makeDot();
    if (_lines.length < nn * 4 + 8) _lines = Float32List(nn * 4 + 8);
    var q = 0, lq = 0;
    var maxDetail = 0.0;
    for (final c in s.clusters) {
      if (c.vis) maxDetail = math.max(maxDetail, c.detail);
    }
    for (final n in s.notes) {
      final cl = s.clusters[n.cluster];
      n.wx = cl.cx + n.lx * cl.cs - n.lz * cl.sn + n.ox;
      n.wy = n.ly + n.oy;
      n.wz = cl.cz + n.lx * cl.sn + n.lz * cl.cs + n.oz;
      n.vis = cam.project(n.wx, n.wy, n.wz, o);
      if (!n.vis) continue;
      n.sx = o[0];
      n.sy = o[1];
      n.sz = o[2];
      if (n.sx < -20 || n.sx > size.width + 20 || n.sy < -20 || n.sy > size.height + 20) continue;

      final hit = m != null && m.contains(n.n.id);
      var dim = m == null ? 1.0 : (hit ? 1.0 : .12);
      if (sel != null && sel.kind != _Kind.core) {
        final same = n.cluster == selCluster;
        final inSub = selSub != null && n.hub >= 0 && selSub.contains(s.classes[n.hub].c.id);
        dim *= selSub != null ? (inSub ? 1.0 : (same ? .55 : .2)) : (same ? 1.0 : .25);
      }
      final dc = (.30 * f / n.sz * n.size).clamp(1.5, 8.5).toDouble() * (hit ? 1.7 : 1.0) * n.appear;
      final sc = dc * 3.8 / _dotPx;
      final tw = .9 + .1 * math.sin(t * 1.6 + n.tw);
      final al = (dim * n.bright * tw * 255).round().clamp(0, 255);
      _cl[q] = (al << 24) | (n.color & 0xFFFFFF);
      _xf[q * 4] = sc;
      _xf[q * 4 + 1] = 0;
      _xf[q * 4 + 2] = n.sx - sc * _dotPx / 2;
      _xf[q * 4 + 3] = n.sy - sc * _dotPx / 2;
      q++;

      // thin line from the note to its hub, only when the cluster is big on screen
      if (maxDetail > 0 && cl.detail > 0 && dim > .3) {
        final h = n.hub >= 0 ? s.classes[n.hub] : null;
        final tx = h != null ? h.sx : cl.sx, ty = h != null ? h.sy : cl.sy;
        if ((h == null || h.vis) && cl.vis) {
          _lines[lq++] = n.sx;
          _lines[lq++] = n.sy;
          _lines[lq++] = tx;
          _lines[lq++] = ty;
        }
      }
    }
    if (lq > 0) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_lines, 0, lq),
        Paint()
          ..strokeWidth = .7
          ..color = _w(.11 * maxDetail),
      );
    }
    // hub to parent hub
    final hubLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..color = _w(.2);
    for (final c in s.classes) {
      if (c.parent >= 0 && c.vis) {
        final p = s.classes[c.parent];
        if (p.vis) canvas.drawLine(Offset(c.sx, c.sy), Offset(p.sx, p.sy), hubLine);
      }
    }
    if (q > 0) {
      canvas.drawRawAtlas(
        _dot!,
        Float32List.sublistView(_xf, 0, q * 4),
        Float32List.sublistView(_rc, 0, q * 4),
        Int32List.sublistView(_cl, 0, q),
        ui.BlendMode.modulate,
        null,
        Paint()..blendMode = BlendMode.screen,
      );
    }

    // ---- hubs
    for (final c in s.classes) {
      if (!c.vis) continue;
      final cl = s.clusters[c.cluster];
      var a = 1.0;
      if (m != null) a = _hitHubs.contains(c.index) ? 1.0 : .25;
      if (sel != null && sel.kind != _Kind.core) {
        final lit = s.related != null && s.related!.contains(c.index);
        a *= lit ? 1.0 : (cl.index == selCluster ? .6 : .25);
      }
      final p = Offset(c.sx, c.sy);
      final r = c.rad;
      canvas.drawCircle(
        p,
        r * 3.4,
        Paint()
          ..shader = ui.Gradient.radial(p, r * 3.4, [_argb(c.col, .5 * a), _argb(c.col, 0)])
          ..blendMode = BlendMode.plus,
      );
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            p,
            r,
            [_argb(0xFFFFFF, a), _argb(c.col, a), _argb(c.col, .9 * a)],
            [0, .45, 1],
          ),
      );
      if (sel != null && sel.kind == _Kind.cls && sel.i == c.index) {
        canvas.drawCircle(
          p,
          r + 6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = _w(.9),
        );
      }
      // names appear when the cluster is big enough to read them
      final show = cl.detail > .15 || (s.related != null && s.related!.contains(c.index)) ||
          (c.parent < 0 && cl.sr > 40);
      if (show) {
        final fs = (9.5 + r * .12).clamp(9.5, 14.0).toDouble();
        final tp = _tp(c.c.name, fs, (c.parent < 0 ? .95 : .8) * a);
        tp.paint(canvas, Offset(c.sx + r + 5, c.sy - tp.height / 2));
      }
    }

    // ---- search hits and upcoming events
    if (m != null) {
      var drawn = 0;
      for (final n in s.notes) {
        if (!n.vis || !m.contains(n.n.id)) continue;
        if (++drawn > 40) break;
        canvas.drawCircle(
          Offset(n.sx, n.sy),
          7 + 1.5 * math.sin(t * 4 + n.tw),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1
            ..color = _w(.85),
        );
      }
    }
    var pulses = 0;
    for (final n in s.notes) {
      final d = n.days;
      if (d == null || d < 0 || d > 14 || !n.vis || ++pulses > 30) continue;
      final ph = (t * .8 + n.tw) % 1.0;
      canvas.drawCircle(
        Offset(n.sx, n.sy),
        4 + 14 * ph,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _w((1 - ph) * .7),
      );
    }
    if (sel != null && sel.kind == _Kind.note) {
      final n = s.notes[sel.i];
      if (n.vis) {
        canvas.drawCircle(
          Offset(n.sx, n.sy),
          9,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = _w(.95),
        );
        final tp = _tp(n.n.title, 12, 1);
        tp.paint(canvas, Offset(n.sx + 12, n.sy - tp.height / 2));
      }
    }

    // ---- cluster names above the rings
    for (final c in s.clusters) {
      if (!c.vis || c.sr < 8 || c.sr > 600) continue;
      var a = (.55 + c.sr / 220).clamp(.55, 1.0).toDouble();
      if (m != null && !_hitClusters.contains(c.index)) a *= .35;
      if (sel != null && sel.kind != _Kind.core && c.index != selCluster) a *= .5;
      final fs = (10.5 + c.sr * .05).clamp(10.5, 24.0).toDouble();
      final title = c.index == 0 ? c.name.toUpperCase() : c.name;
      final tp = _tp(title, fs, a, ls: c.index == 0 ? 1.4 : 0);
      final y = c.sy - c.sr * 1.12 - tp.height - 2;
      tp.paint(canvas, Offset(c.sx - tp.width / 2, y));
      if (c.index == 0 && c.sr > 20) {
        final t2 = _tp('${s.notes.length} ЗАМЕТОК · ${s.classes.length} КЛАССОВ', 9, .5 * a, mono: true, ls: .6);
        t2.paint(canvas, Offset(c.sx - t2.width / 2, y + tp.height + 1));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GalaxyPainter old) => old.s != s;
}
