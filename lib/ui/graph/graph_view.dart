import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/models.dart';
import '../../domain/note_kinds.dart';
import '../format.dart';
import '../note_kind_icons.dart';
import '../theme.dart';
import 'graph_layout.dart';
import 'graph_inertia.dart';
import 'graph_model.dart';

/// The practical view of the vault: classes, subclasses and notes as a graph,
/// with the links between them. Pan and zoom with fingers or the wheel, tap a
/// node to select it (its neighbours light up), long-press another node to see
/// the chain between the two.
class GraphView extends StatefulWidget {
  const GraphView({
    super.key,
    required this.classes,
    required this.notes,
    required this.links,
    required this.version,
    required this.onSelect,
    this.matched,
    this.selectedKey,
    this.showControls = true,
  });

  final List<NoteClass> classes;
  final List<Note> notes;
  final List<RawLink> links;

  /// Bump it when the data changed; the graph is rebuilt only then.
  final int version;
  final Set<String>? matched;
  final String? selectedKey;
  final bool showControls;
  final ValueChanged<String?> onSelect;

  @override
  State<GraphView> createState() => _GraphViewState();
}

class _GraphViewState extends State<GraphView>
    with SingleTickerProviderStateMixin {
  final _layout = GraphLayout();
  final _repaint = ValueNotifier<int>(0);
  late final Ticker _ticker;
  GraphMode _mode = GraphMode.structure;
  GraphFilter _filter = const GraphFilter();
  GraphData _data = GraphData(const [], const [], const {}, const []);

  double _scale = 1, _startScale = 1;
  Offset _offset = Offset.zero, _focalStart = Offset.zero;
  Offset _startOffset = Offset.zero;
  Offset _velocity = Offset.zero;
  Duration _lastInertiaTick = Duration.zero;
  Size _size = Size.zero;
  bool _fitPending = true;
  bool _didPinch = false;
  Set<int> _path = const {};
  List<int> _pathList = const [];

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _rebuild();
  }

  @override
  void didUpdateWidget(GraphView old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _rebuild();
    if (old.selectedKey != widget.selectedKey) _path = const {};
    _repaint.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _rebuild({bool refit = false}) {
    _data = GraphBuilder.build(
      classes: widget.classes,
      notes: widget.notes,
      links: widget.links,
      mode: _mode,
      filter: _filter,
      now: DateTime.now(),
    );
    _layout.load(_data, _mode, DateTime.now());
    _path = const {};
    _pathList = const [];
    if (refit || _layout.x.isEmpty) _fitPending = true;
    if (_fitPending && _data.nodes.isNotEmpty) {
      // First picture: let the layout run to rest before it is shown.
      if (_mode == GraphMode.structure || _mode == GraphMode.links) {
        for (var i = 0; i < 60 && _layout.alpha > .35; i++) {
          _layout.step();
        }
      }
    }
    _startTicker();
    _repaint.value++;
  }

  void _startTicker() {
    if (_ticker.isActive) return;
    _lastInertiaTick = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final inertiaElapsed = elapsed - _lastInertiaTick;
    _lastInertiaTick = elapsed;
    if (_velocity != Offset.zero) {
      _offset += GraphInertia.displacement(_velocity, inertiaElapsed);
      _velocity = GraphInertia.decay(_velocity, inertiaElapsed);
      _repaint.value++;
    }
    if (!_layout.settled) {
      _layout.step();
      if (_data.nodes.length < 500 && _layout.alpha > .3) _layout.step();
      if (_fitPending &&
          (_layout.alpha < .45 ||
              _mode == GraphMode.time ||
              _mode == GraphMode.status))
        _fit(animate: false);
      _repaint.value++;
    } else if (_fitPending) {
      _fit(animate: false);
      _repaint.value++;
    }
    if (_velocity == Offset.zero && _layout.settled) _ticker.stop();
  }

  void _fit({bool animate = true}) {
    if (_size.isEmpty || _data.nodes.isEmpty) return;
    final b = _layout.bounds();
    if (b.isEmpty) return;
    final s = math.min(_size.width / b.width, _size.height / b.height) * .86;
    _scale = s.clamp(.08, 2.2).toDouble();
    _offset = Offset(
      -(b.left + b.width / 2) * _scale,
      -(b.top + b.height / 2) * _scale,
    );
    _fitPending = false;
    _repaint.value++;
  }

  int get _selectedIndex =>
      widget.selectedKey == null ? -1 : (_data.index[widget.selectedKey] ?? -1);

  Offset _screen(int i) => Offset(
    _size.width / 2 + _offset.dx + _layout.x[i] * _scale,
    _size.height / 2 + _offset.dy + _layout.y[i] * _scale,
  );

  int _hit(Offset p) {
    var best = -1;
    var bd = double.infinity;
    for (var i = _data.nodes.length - 1; i >= 0; i--) {
      final r = math.max(12.0, GraphLayout.radius(_data.nodes[i]) * _scale + 8);
      final d = (_screen(i) - p).distance;
      if (d < r && d < bd) {
        bd = d;
        best = i;
      }
    }
    return best;
  }

  // ---------------------------------------------------------------- input

  void _onScaleStart(ScaleStartDetails d) {
    _startTicker();
    _velocity = Offset.zero;
    _didPinch = false;
    _startScale = _scale;
    _startOffset = _offset;
    _focalStart = d.localFocalPoint;
    _fitPending = false;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount > 1) _didPinch = true;
    final c = Offset(_size.width / 2, _size.height / 2);
    final ns = (_startScale * d.scale).clamp(.06, 4.0).toDouble();
    final world = (_focalStart - c - _startOffset) / _startScale;
    _scale = ns;
    _offset = d.localFocalPoint - c - world * ns;
    _repaint.value++;
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (_didPinch || MediaQuery.of(context).disableAnimations) return;
    final velocity = d.velocity.pixelsPerSecond;
    _velocity = Offset(
      velocity.dx.clamp(-2400.0, 2400.0).toDouble(),
      velocity.dy.clamp(-2400.0, 2400.0).toDouble(),
    );
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final c = Offset(_size.width / 2, _size.height / 2);
    final world = (e.localPosition - c - _offset) / _scale;
    final ns = (_scale * math.exp(-e.scrollDelta.dy * .0011))
        .clamp(.06, 4.0)
        .toDouble();
    _scale = ns;
    _offset = e.localPosition - c - world * ns;
    _repaint.value++;
  }

  void _onTap(TapUpDetails d) {
    FocusManager.instance.primaryFocus?.unfocus();
    final i = _hit(d.localPosition);
    _path = const {};
    _pathList = const [];
    widget.onSelect(i < 0 ? null : _data.nodes[i].key);
    setState(() {});
  }

  void _onLongPress(LongPressStartDetails d) {
    final sel = _selectedIndex;
    final i = _hit(d.localPosition);
    if (sel < 0 || i < 0 || i == sel) return;
    final p = _data.path(sel, i);
    setState(() {
      _pathList = p;
      _path = p.toSet();
    });
    _repaint.value++;
  }

  void _setMode(GraphMode m) {
    if (m == _mode) return;
    setState(() => _mode = m);
    _fitPending = true;
    _rebuild(refit: true);
  }

  void _setFilter(GraphFilter f) {
    setState(() => _filter = f);
    _rebuild(refit: true);
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return LayoutBuilder(
      builder: (context, box) {
        _size = Size(box.maxWidth, box.maxHeight);
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: _onWheel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: _onScaleUpdate,
                  onScaleEnd: _onScaleEnd,
                  onTapUp: _onTap,
                  onLongPressStart: _onLongPress,
                  child: CustomPaint(
                    painter: _GraphPainter(this),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 86 + pad.bottom,
              child: IgnorePointer(
                ignoring: !widget.showControls,
                child: AnimatedSlide(
                  offset: widget.showControls
                      ? Offset.zero
                      : const Offset(0, .8),
                  duration: Motion.base,
                  curve: Motion.out,
                  child: AnimatedOpacity(
                    opacity: widget.showControls ? 1 : 0,
                    duration: Motion.base,
                    child: _controls(),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static const _modeIcons = {
    GraphMode.structure: Icons.account_tree_outlined,
    GraphMode.links: Icons.share_outlined,
    GraphMode.time: Icons.timeline_rounded,
    GraphMode.status: Icons.view_kanban_outlined,
  };

  Widget _controls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_pathList.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Reveal(
              child: AppChip(
                label:
                    'Путь: ${_pathList.length - 1} шаг. · коснись, чтобы убрать',
                onTap: () => setState(() {
                  _path = const {};
                  _pathList = const [];
                  _repaint.value++;
                }),
              ),
            ),
          )
        else if (_data.nodes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _mode == GraphMode.links
                  ? 'Связей пока нет: добавь [[название]] в тексте заметки.'
                  : 'Нет заметок под этот фильтр.',
              style: const TextStyle(fontSize: 13, color: AppColors.textDim),
            ),
          ),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: ShapeDecoration(
            color: const Color(0xE6141619),
            shape: const StadiumBorder(
              side: BorderSide(color: AppColors.line, width: .8),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in GraphMode.values)
                Pressable(
                  scale: .92,
                  onTap: () => _setMode(m),
                  child: AnimatedContainer(
                    duration: Motion.base,
                    curve: Motion.out,
                    padding: EdgeInsets.symmetric(
                      horizontal: _mode == m ? 14 : 11,
                      vertical: 9,
                    ),
                    decoration: ShapeDecoration(
                      color: _mode == m ? AppColors.accent : Colors.transparent,
                      shape: const StadiumBorder(),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _modeIcons[m],
                          size: 18,
                          color: _mode == m
                              ? AppColors.space
                              : AppColors.textDim,
                        ),
                        AnimatedSize(
                          duration: Motion.base,
                          curve: Motion.out,
                          child: _mode == m
                              ? Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    m.title,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.space,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
              Container(
                width: .8,
                height: 22,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: AppColors.line,
              ),
              Pressable(
                scale: .9,
                onTap: _openFilter,
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(
                        Icons.filter_list_rounded,
                        size: 20,
                        color: AppColors.textDim,
                      ),
                      if (!_filter.isEmpty)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Pressable(
                scale: .9,
                onTap: () {
                  _fitPending = true;
                  _fit();
                },
                child: const Padding(
                  padding: EdgeInsets.all(9),
                  child: Icon(
                    Icons.fit_screen_outlined,
                    size: 20,
                    color: AppColors.textDim,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openFilter() async {
    final kinds = {for (final n in widget.notes) n.kind}.toList()..sort();
    final roots = [
      for (final c in widget.classes)
        if (c.parentIds.isEmpty) c,
    ];
    var f = _filter;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          void update(GraphFilter nf) {
            set(() => f = nf);
            _setFilter(nf);
          }

          Widget caption(String t) => Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 10),
            child: Text(
              t,
              style: AppText.mono(
                size: 10.5,
                ls: 1.2,
                color: AppColors.textFaint,
              ),
            ),
          );
          return GlassSurface(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            radius: 26,
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * .8,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Фильтры графа',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!f.isEmpty)
                        AppButton(
                          label: 'Сбросить',
                          style: AppButtonStyle.ghost,
                          onTap: () => update(const GraphFilter()),
                        ),
                    ],
                  ),
                  caption('КЛАССЫ'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in roots)
                        FilterChip(
                          showCheckmark: false,
                          label: Text(c.name),
                          selected: f.rootClassIds.contains(c.id),
                          onSelected: (v) => update(
                            f.copyWith(
                              rootClassIds: {...f.rootClassIds}
                                ..toggle(c.id, v),
                            ),
                          ),
                        ),
                    ],
                  ),
                  caption('ТИПЫ'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final k in kinds)
                        FilterChip(
                          showCheckmark: false,
                          avatar: Icon(NoteKindIcons.of(k), size: 16),
                          label: Text(NoteKinds.byId(k).name),
                          selected: f.kinds.contains(k),
                          onSelected: (v) => update(
                            f.copyWith(kinds: {...f.kinds}..toggle(k, v)),
                          ),
                        ),
                    ],
                  ),
                  caption('СТАТУСЫ'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final status in NoteStatus.all)
                        FilterChip(
                          showCheckmark: false,
                          label: Text(NoteStatus.label(status)),
                          selected: f.statuses.contains(status),
                          onSelected: (v) => update(
                            f.copyWith(
                              statuses: {...f.statuses}..toggle(status, v),
                            ),
                          ),
                        ),
                    ],
                  ),
                  caption('ДАТА'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      AppButton(
                        label: f.dateRange == null
                            ? 'Выбрать период'
                            : '${fmtDay(f.dateRange!.start)} — ${fmtDay(f.dateRange!.end)}',
                        style: AppButtonStyle.tonal,
                        onTap: () async {
                          final current = f.dateRange;
                          final range = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2200),
                            initialDateRange: current == null
                                ? null
                                : DateTimeRange(
                                    start: current.start,
                                    end: current.end,
                                  ),
                          );
                          if (range != null) {
                            update(
                              f.copyWith(
                                dateRange: GraphDateRange(
                                  range.start,
                                  range.end,
                                ),
                              ),
                            );
                          }
                        },
                      ),
                      if (f.dateRange != null)
                        AppButton(
                          label: 'Сбросить даты',
                          style: AppButtonStyle.ghost,
                          onTap: () => update(f.copyWith(clearDateRange: true)),
                        ),
                    ],
                  ),
                  caption('ЗАЩИЩЁННОСТЬ'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in GraphProtectionFilter.values)
                        FilterChip(
                          showCheckmark: false,
                          label: Text(switch (option) {
                            GraphProtectionFilter.all => 'Все',
                            GraphProtectionFilter.protectedOnly => 'Защищённые',
                            GraphProtectionFilter.unprotectedOnly =>
                              'Без защиты',
                          }),
                          selected: f.protection == option,
                          onSelected: (_) =>
                              update(f.copyWith(protection: option)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Скрыть выполненное'),
                    value: f.hideDone,
                    onChanged: (v) => update(f.copyWith(hideDone: v)),
                  ),
                  caption('КАК ЧИТАТЬ ГРАФ'),
                  const _LegendRow('━━', 'класс и его подкласс', 1),
                  const _LegendRow('──', 'заметка в своём классе', .5),
                  const _LegendRow(
                    '┅┅',
                    'дополнительный класс или родитель',
                    .35,
                  ),
                  const _LegendRow(
                    '━━',
                    'связь между заметками ([[…]], зависит, часть)',
                    1,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Круг: заметка. Квадрат: задача, цель, книга и другое со статусом. Ромб: событие. '
                    'Крупный круг: класс. Тусклое: выполнено. Красное кольцо: просрочено. '
                    'Коснись узла: подсветятся соседи. Долгое нажатие на другой узел: путь между ними.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textDim,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

extension on Set<String> {
  void toggle(String v, bool on) => on ? add(v) : remove(v);
}

class _LegendRow extends StatelessWidget {
  const _LegendRow(this.glyph, this.text, this.alpha);
  final String glyph;
  final String text;
  final double alpha;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            glyph,
            style: TextStyle(
              color: Colors.white.withAlpha((alpha * 255).round()),
              letterSpacing: -1,
            ),
          ),
        ),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );
}

// ---------------------------------------------------------------- painter

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.s) : super(repaint: s._repaint);
  final _GraphViewState s;

  static final _tp = <String, TextPainter>{};

  TextPainter _text(
    String text,
    double size,
    double alpha, {
    bool bold = false,
  }) {
    if (_tp.length > 400) _tp.clear();
    final sz = (size * 2).round() / 2;
    return _tp.putIfAbsent('$text|$sz|${(alpha * 10).round()}|$bold', () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: GoogleFonts.onest(
            fontSize: sz,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: Colors.white.withAlpha(
              (alpha.clamp(0.0, 1.0) * 255).round(),
            ),
            shadows: const [
              Shadow(blurRadius: 5, color: Colors.black),
              Shadow(blurRadius: 2, color: Colors.black),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 190);
    });
  }

  Color _color(GNode n, double a) {
    if (s._mode == GraphMode.status && !n.isClass) {
      final hsl = switch (n.status) {
        NoteStatus.inProgress => HSLColor.fromAHSL(1, 215, .75, .72),
        NoteStatus.waiting => HSLColor.fromAHSL(1, 38, .8, .7),
        NoteStatus.done => HSLColor.fromAHSL(1, 140, .35, .62),
        NoteStatus.cancelled => HSLColor.fromAHSL(1, 0, 0, .55),
        _ => HSLColor.fromAHSL(1, 210, .12, .93),
      };
      return hsl.toColor().withAlpha((a.clamp(0.0, 1.0) * 255).round());
    }
    return HSLColor.fromAHSL(
      1,
      n.hue * 360,
      .62,
      .74,
    ).toColor().withAlpha((a.clamp(0.0, 1.0) * 255).round());
  }

  @override
  void paint(Canvas canvas, Size size) {
    final st = s;
    final data = st._data;
    final lay = st._layout;
    final n = data.nodes.length;
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.space);
    if (n == 0) return;
    final scale = st._scale;
    final c = Offset(
      size.width / 2 + st._offset.dx,
      size.height / 2 + st._offset.dy,
    );
    Offset pos(int i) =>
        Offset(c.dx + lay.x[i] * scale, c.dy + lay.y[i] * scale);

    final sel = st._selectedIndex;
    final near = sel >= 0 ? {sel, ...data.adjacency[sel]} : null;
    final matched = st.widget.matched;
    final hits = matched == null
        ? null
        : {
            for (var i = 0; i < n; i++)
              if (data.nodes[i].noteId != null &&
                  matched.contains(data.nodes[i].noteId))
                i,
          };
    final path = st._path;

    double dimOf(int i) {
      var d = 1.0;
      if (near != null && !near.contains(i)) d = .16;
      if (hits != null && !hits.contains(i)) d = math.min(d, .14);
      if (path.isNotEmpty) d = path.contains(i) ? 1.0 : math.min(d, .2);
      return d;
    }

    // headers of the time and status layouts
    for (final h in lay.headers) {
      final tp = _text(h.text, 12, .5, bold: true);
      tp.paint(
        canvas,
        Offset(
          c.dx + h.x * scale - tp.width / 2,
          c.dy + h.y * scale - tp.height / 2,
        ),
      );
    }
    for (final l in lay.laneLabels) {
      final tp = _text(l.text, 13, .7, bold: true);
      tp.paint(
        canvas,
        Offset(
          c.dx + l.x * scale - tp.width,
          c.dy + l.y * scale - tp.height / 2,
        ),
      );
    }

    // edges, in groups by meaning and by whether they are in the highlight
    final groups = <List<double>>[for (var i = 0; i < 10; i++) <double>[]];
    for (final e in data.edges) {
      final lit = near == null || e.a == sel || e.b == sel;
      final quiet =
          (hits != null && !(hits.contains(e.a) && hits.contains(e.b))) ||
          (path.isNotEmpty && !(path.contains(e.a) && path.contains(e.b)));
      final g = e.kind.index * 2 + ((lit && !quiet) ? 0 : 1);
      final a = pos(e.a), b = pos(e.b);
      groups[g]
        ..add(a.dx)
        ..add(a.dy)
        ..add(b.dx)
        ..add(b.dy);
    }
    const widths = [1.7, 1.0, .9, .9, 1.5];
    const alphas = [.5, .3, .22, .16, .75];
    for (var k = 0; k < 5; k++) {
      for (var lit = 0; lit < 2; lit++) {
        final list = groups[k * 2 + (lit == 0 ? 0 : 1)];
        if (list.isEmpty) continue;
        final base = k == EdgeKind.link.index
            ? const Color(0xFFBFD4FF)
            : Colors.white;
        canvas.drawRawPoints(
          PointMode.lines,
          Float32List.fromList(list),
          Paint()
            ..strokeWidth = widths[k] * (lit == 0 && near != null ? 1.4 : 1)
            ..strokeCap = StrokeCap.round
            ..color = base.withAlpha(
              (alphas[k] * (lit == 0 ? (near != null ? 1.5 : 1) : .35) * 255)
                  .clamp(0, 255)
                  .round(),
            ),
        );
      }
    }
    if (st._pathList.length > 1) {
      final p = Path()
        ..moveTo(pos(st._pathList.first).dx, pos(st._pathList.first).dy);
      for (final i in st._pathList.skip(1)) {
        p.lineTo(pos(i).dx, pos(i).dy);
      }
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round
          ..color = AppColors.accent.withAlpha(230),
      );
    }

    // nodes: notes first, classes on top
    final t = DateTime.now().millisecondsSinceEpoch / 1000;
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < n; i++) {
        final node = data.nodes[i];
        if (node.isClass != (pass == 1)) continue;
        final p = pos(i);
        if (p.dx < -40 ||
            p.dy < -40 ||
            p.dx > size.width + 40 ||
            p.dy > size.height + 40)
          continue;
        final r = math.max(1.6, GraphLayout.radius(node) * scale);
        final dim = dimOf(i);
        final fade = node.finished ? .4 : 1.0;
        final fill = _color(
          node,
          (node.isClass ? .24 : (node.taskLike && !node.finished ? .12 : .9)) *
              dim *
              fade,
        );
        final line = _color(node, (node.isClass ? .95 : 1.0) * dim * fade);
        if (node.isClass) {
          canvas.drawCircle(p, r, Paint()..color = fill);
          canvas.drawCircle(
            p,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = line,
          );
        } else if (node.taskLike) {
          final rr = RRect.fromRectAndRadius(
            Rect.fromCenter(center: p, width: r * 1.9, height: r * 1.9),
            Radius.circular(math.max(1.0, r * .3)),
          );
          canvas.drawRRect(rr, Paint()..color = fill);
          canvas.drawRRect(
            rr,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = line,
          );
        } else if (node.dated) {
          final dia = Path()
            ..moveTo(p.dx, p.dy - r * 1.3)
            ..lineTo(p.dx + r * 1.3, p.dy)
            ..lineTo(p.dx, p.dy + r * 1.3)
            ..lineTo(p.dx - r * 1.3, p.dy)
            ..close();
          canvas.drawPath(dia, Paint()..color = fill);
        } else {
          canvas.drawCircle(p, r, Paint()..color = fill);
        }
        if (node.overdue) {
          canvas.drawCircle(
            p,
            r + 3 + math.sin(t * 3) * .6,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.3
              ..color = AppColors.danger.withAlpha((230 * dim).round()),
          );
        }
        if (i == sel) {
          canvas.drawCircle(
            p,
            r + 5,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = Colors.white,
          );
        }
      }
    }

    // labels: every class, notes when zoomed in or highlighted
    var drawn = 0;
    for (var i = 0; i < n && drawn < 90; i++) {
      final node = data.nodes[i];
      final dim = dimOf(i);
      final highlighted =
          i == sel ||
          (near != null && near.contains(i)) ||
          (hits?.contains(i) ?? false) ||
          path.contains(i);
      final show = node.isClass
          ? scale > .25 || highlighted
          : (scale > 1.05 && dim > .5) || highlighted;
      if (!show) continue;
      final p = pos(i);
      if (p.dx < -60 ||
          p.dy < -30 ||
          p.dx > size.width + 60 ||
          p.dy > size.height + 30)
        continue;
      final r = math.max(1.6, GraphLayout.radius(node) * scale);
      final tp = _text(
        node.label,
        node.isClass ? math.min(15, 10.5 + scale * 2) : 11,
        node.isClass ? .92 * dim.clamp(.35, 1.0) : .8,
        bold: node.isClass,
      );
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy + r + 4));
      drawn++;
    }
  }

  @override
  bool shouldRepaint(covariant _GraphPainter old) => old.s != s;
}
