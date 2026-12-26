import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../../domain/note_kinds.dart';
import 'graph_model.dart';

/// Places the nodes of a [GraphData].
///
/// Structure and links use a force simulation: nodes push each other away,
/// edges are springs, a weak pull keeps everything near the middle. It warms up
/// from the previous positions, so adding a note does not shuffle the graph.
/// Time and status use fixed positions (a node slides there), because their
/// meaning is the position itself.
class GraphLayout {
  GraphData data = GraphData(const [], const [], const {}, const []);
  List<double> x = [], y = [], vx = [], vy = [];
  List<double> _fx = [], _fy = [];
  List<double>? _tx, _ty;
  double alpha = 1;
  bool _arrived = true;

  /// For the time and status layouts: text drawn in the graph.
  final headers = <({String text, double x, double y})>[];
  final laneLabels = <({String text, double x, double y})>[];

  final _memory = <String, Offset>{};

  bool get settled => _tx != null ? _arrived : alpha < .03;

  static double radius(GNode n) => n.isClass
      ? (9 + 3 * math.sqrt(n.weight.toDouble())).clamp(9.0, 26.0).toDouble()
      : 4.2 + math.min(3.0, n.weight * .6);

  static int _h(String s) {
    var h = 0x811C9DC5;
    for (final u in s.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  static double _unit(String s, int salt) =>
      ((_h(s) ^ (salt * 0x9E3779B1)) & 0xFFFF) / 0xFFFF;

  /// Takes new data. Nodes that existed keep their place.
  void load(GraphData d, GraphMode mode, DateTime now) {
    for (var i = 0; i < data.nodes.length && i < x.length; i++) {
      _memory[data.nodes[i].key] = Offset(x[i], y[i]);
    }
    final hadSome = _memory.isNotEmpty;
    data = d;
    final n = d.nodes.length;
    x = List.filled(n, 0);
    y = List.filled(n, 0);
    vx = List.filled(n, 0);
    vy = List.filled(n, 0);
    _fx = List.filled(n, 0);
    _fy = List.filled(n, 0);
    final lanes = math.max(1, d.roots.length);
    for (var i = 0; i < n; i++) {
      final node = d.nodes[i];
      final prev = _memory[node.key];
      if (prev != null) {
        x[i] = prev.dx;
        y[i] = prev.dy;
        continue;
      }
      final a0 = _unit(node.key, 1) * 2 * math.pi;
      if (node.isClass) {
        final a = (node.lane + _unit(node.key, 2) * .6) / lanes * 2 * math.pi;
        final r = 120 + 120 * _unit(node.key, 3);
        x[i] = math.cos(a) * r;
        y[i] = math.sin(a) * r;
      } else {
        final ci = node.classId == null ? null : d.index['c:${node.classId}'];
        final bx = ci == null ? 0.0 : x[ci], by = ci == null ? 0.0 : y[ci];
        final r = ci == null
            ? 200 + 200 * _unit(node.key, 4)
            : 26 + 26 * _unit(node.key, 4);
        x[i] = bx + math.cos(a0) * r;
        y[i] = by + math.sin(a0) * r;
      }
    }
    _tx = null;
    _ty = null;
    headers.clear();
    laneLabels.clear();
    if (mode == GraphMode.time) {
      _timeTargets(now);
    } else if (mode == GraphMode.status) {
      _statusTargets();
    }
    alpha = hadSome ? .6 : 1;
    _arrived = _tx == null;
  }

  void _timeTargets(DateTime now) {
    final n = data.nodes.length;
    final tx = List<double>.filled(n, 0), ty = List<double>.filled(n, 0);
    if (n == 0) {
      _tx = tx;
      _ty = ty;
      return;
    }
    var tmin = double.infinity, tmax = -double.infinity;
    for (final node in data.nodes) {
      final t = node.at!.millisecondsSinceEpoch.toDouble();
      tmin = math.min(tmin, t);
      tmax = math.max(tmax, t);
    }
    final span = math.max(tmax - tmin, 86400000.0);
    final width = (n * 16.0).clamp(900.0, 7000.0);
    final lanes = math.max(1, data.roots.length);
    for (var i = 0; i < n; i++) {
      final node = data.nodes[i];
      tx[i] =
          (node.at!.millisecondsSinceEpoch - tmin) / span * width - width / 2;
      ty[i] =
          (node.lane - (lanes - 1) / 2) * 130 + (_unit(node.key, 5) - .5) * 90;
    }
    for (var l = 0; l < data.roots.length; l++) {
      laneLabels.add((
        text: data.roots[l].name,
        x: -width / 2 - 30,
        y: (l - (lanes - 1) / 2) * 130
      ));
    }
    // month marks along the top
    final first = DateTime.fromMillisecondsSinceEpoch(tmin.toInt());
    var m = DateTime(first.year, first.month + 1);
    const names = [
      'янв',
      'фев',
      'мар',
      'апр',
      'май',
      'июн',
      'июл',
      'авг',
      'сен',
      'окт',
      'ноя',
      'дек'
    ];
    final top = -(lanes / 2) * 130 - 40;
    while (m.millisecondsSinceEpoch <= tmax) {
      headers.add((
        text: '${names[m.month - 1]} ${m.year}',
        x: (m.millisecondsSinceEpoch - tmin) / span * width - width / 2,
        y: top
      ));
      m = DateTime(m.year, m.month + 1);
    }
    _tx = tx;
    _ty = ty;
  }

  void _statusTargets() {
    const cols = [
      NoteStatus.open,
      NoteStatus.inProgress,
      NoteStatus.waiting,
      NoteStatus.done,
      NoteStatus.cancelled
    ];
    final n = data.nodes.length;
    final tx = List<double>.filled(n, 0), ty = List<double>.filled(n, 0);
    final lanes = math.max(1, data.roots.length);
    final count = <int, int>{};
    for (var i = 0; i < n; i++) {
      final node = data.nodes[i];
      final c = math.max(0, cols.indexOf(node.status));
      final cell = c * 1000 + node.lane;
      final k = count[cell] = (count[cell] ?? -1) + 1;
      tx[i] = (c - 2) * 240.0 + ((k % 6) - 2.5) * 30;
      ty[i] = (node.lane - (lanes - 1) / 2) * 190 + (k ~/ 6) * 28 - 20;
    }
    for (var c = 0; c < cols.length; c++) {
      headers.add((
        text: NoteStatus.label(cols[c]),
        x: (c - 2) * 240.0,
        y: -(lanes / 2) * 190 - 40
      ));
    }
    for (var l = 0; l < data.roots.length; l++) {
      laneLabels.add((
        text: data.roots[l].name,
        x: -2 * 240.0 - 170,
        y: (l - (lanes - 1) / 2) * 190
      ));
    }
    _tx = tx;
    _ty = ty;
  }

  /// One step of the simulation (or one glide towards the fixed positions).
  void step() {
    final n = data.nodes.length;
    if (n == 0) return;
    final tx = _tx, ty = _ty;
    if (tx != null && ty != null) {
      var far = 0.0;
      for (var i = 0; i < n; i++) {
        x[i] += (tx[i] - x[i]) * .14;
        y[i] += (ty[i] - y[i]) * .14;
        far = math.max(far, (tx[i] - x[i]).abs() + (ty[i] - y[i]).abs());
      }
      _arrived = far < .8;
      return;
    }
    for (var i = 0; i < n; i++) {
      _fx[i] = 0;
      _fy[i] = 0;
    }
    final nodes = data.nodes;
    final rad = [for (final nd in nodes) radius(nd)];

    void push(int i, int j) {
      var dx = x[i] - x[j], dy = y[i] - y[j];
      var d2 = dx * dx + dy * dy;
      if (d2 > 12100) return; // 110 px
      if (d2 < .01) {
        dx = (_unit(nodes[i].key, 7) - .5);
        dy = (_unit(nodes[j].key, 8) - .5);
        d2 = dx * dx + dy * dy + .01;
      }
      final d = math.sqrt(d2);
      final ci = nodes[i].isClass, cj = nodes[j].isClass;
      final strength = ci && cj ? 2600.0 : (ci || cj ? 900.0 : 260.0);
      var f = strength / (d2 + 25);
      final overlap = rad[i] + rad[j] + 6 - d;
      if (overlap > 0) f += overlap * .6;
      final ux = dx / d * f, uy = dy / d * f;
      _fx[i] += ux;
      _fy[i] += uy;
      _fx[j] -= ux;
      _fy[j] -= uy;
    }

    if (n <= 350) {
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          push(i, j);
        }
      }
    } else {
      // a grid, so each node only meets its neighbours
      const cell = 110.0;
      final grid = <int, List<int>>{};
      for (var i = 0; i < n; i++) {
        final key = ((x[i] / cell).floor() & 0xFFFF) * 65536 +
            ((y[i] / cell).floor() & 0xFFFF);
        (grid[key] ??= []).add(i);
      }
      for (var i = 0; i < n; i++) {
        final cx = (x[i] / cell).floor(), cy = (y[i] / cell).floor();
        for (var gx = cx - 1; gx <= cx + 1; gx++) {
          for (var gy = cy - 1; gy <= cy + 1; gy++) {
            final list = grid[(gx & 0xFFFF) * 65536 + (gy & 0xFFFF)];
            if (list == null) continue;
            for (final j in list) {
              if (j > i) push(i, j);
            }
          }
        }
      }
    }

    for (final e in data.edges) {
      final double len, k;
      switch (e.kind) {
        case EdgeKind.hierarchy:
          len = 110 + rad[e.a] + rad[e.b];
          k = .035;
        case EdgeKind.crossParent:
          len = 170;
          k = .01;
        case EdgeKind.member:
          len = 22 + rad[e.a] + rad[e.b];
          k = .05;
        case EdgeKind.extraMember:
          len = 100;
          k = .008;
        case EdgeKind.link:
          len = 120;
          k = .02;
      }
      final dx = x[e.b] - x[e.a], dy = y[e.b] - y[e.a];
      final d = math.max(.5, math.sqrt(dx * dx + dy * dy));
      final f = k * (d - len);
      final ux = dx / d * f, uy = dy / d * f;
      _fx[e.a] += ux;
      _fy[e.a] += uy;
      _fx[e.b] -= ux;
      _fy[e.b] -= uy;
    }

    for (var i = 0; i < n; i++) {
      final g = nodes[i].isClass ? .0045 : .002;
      _fx[i] -= x[i] * g;
      _fy[i] -= y[i] * g;
      vx[i] = ((vx[i] + _fx[i] * alpha) * .78).clamp(-24.0, 24.0).toDouble();
      vy[i] = ((vy[i] + _fy[i] * alpha) * .78).clamp(-24.0, 24.0).toDouble();
      x[i] += vx[i];
      y[i] += vy[i];
    }
    alpha = math.max(0, alpha * .988);
  }

  /// Runs the simulation to rest, for tests and for the first picture.
  void settle({int maxSteps = 400}) {
    for (var i = 0; i < maxSteps && !settled; i++) {
      step();
    }
  }

  Rect bounds() {
    if (x.isEmpty) return Rect.zero;
    var minX = double.infinity,
        minY = double.infinity,
        maxX = -double.infinity,
        maxY = -double.infinity;
    for (var i = 0; i < x.length; i++) {
      final tx = _tx?[i] ?? x[i], ty = _ty?[i] ?? y[i];
      minX = math.min(minX, tx);
      maxX = math.max(maxX, tx);
      minY = math.min(minY, ty);
      maxY = math.max(maxY, ty);
    }
    return Rect.fromLTRB(minX - 40, minY - 60, maxX + 40, maxY + 40);
  }
}
