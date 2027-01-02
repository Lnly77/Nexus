part of '../galaxy_page.dart';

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
    final key = '$text|$sz|${(alpha * 20).round()}|$mono|$ls|${w.value}';
    return _tpCache.putIfAbsent(key, () {
      final base = mono
          ? AppText.mono(size: sz, color: _w(alpha), ls: ls)
          : GoogleFonts.onest(
              fontSize: sz,
              color: _w(alpha),
              letterSpacing: ls,
              fontWeight: w,
            );
      return TextPainter(
        text: TextSpan(
          text: text,
          style: base.copyWith(
            shadows: const [
              Shadow(blurRadius: 6, color: Colors.black),
              Shadow(blurRadius: 2, color: Colors.black)
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  Color _argb(int rgb, double a) =>
      Color(((a.clamp(0.0, 1.0) * 255).round() << 24) | (rgb & 0xFFFFFF));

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
      if (cam.project(
          cam.px + s.stars[i * 3] * 600,
          cam.py + s.stars[i * 3 + 1] * 600,
          cam.pz + s.stars[i * 3 + 2] * 600,
          o)) {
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
        c.rad = ((.5 + .1 * math.sqrt(c.count + 1)) * f / c.sz)
                .clamp(3.5, 26.0)
                .toDouble() *
            (c.parent < 0 ? 1.0 : .82);
      }
    }

    // ---- petal cores: world and screen place
    for (final p in s.petals) {
      final cl = s.clusters[p.cluster];
      p.wx = cl.cx + p.lx * cl.cs - p.lz * cl.sn + p.ox;
      p.wy = p.ly + p.oy;
      p.wz = cl.cz + p.lx * cl.sn + p.lz * cl.cs + p.oz;
      p.vis = cam.project(p.wx, p.wy, p.wz, o);
      if (p.vis) {
        p.sx = o[0];
        p.sy = o[1];
        p.sz = o[2];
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

    // ---- dashed rings round the clusters: short radial ticks with gaps, lying
    // on the plane so they tilt with the view
    const ringN = 120;
    final p2 = List<double>.filled(3, 0);
    for (final c in s.clusters) {
      if (!c.vis || c.sr < 9) continue;
      final r0 = c.r * 1.06, r1 = c.r * 1.1;
      final turn = t * .03 * (c.index.isEven ? 1 : -1) + c.phase;
      if (_tmp.length < ringN * 4) _tmp = Float32List(ringN * 4);
      k = 0;
      for (var i = 0; i < ringN; i++) {
        final a = i / ringN * 2 * math.pi + turn;
        // the ring is broken into arcs, like in the reference
        if (math.sin(a * 2.0 + c.phase * 3) < -.35) continue;
        final ca = math.cos(a), sa = math.sin(a);
        if (cam.project(c.px + ca * r0, 0, c.pz + sa * r0, o) &&
            cam.project(c.px + ca * r1, 0, c.pz + sa * r1, p2)) {
          _tmp[k++] = o[0];
          _tmp[k++] = o[1];
          _tmp[k++] = p2[0];
          _tmp[k++] = p2[1];
        }
      }
      final lit = _hitClusters.contains(c.index) || selCluster == c.index;
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_tmp, 0, k),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = lit ? 1.8 : 1.3
          ..color = _w(lit ? .7 : (m != null ? .16 : .34)),
      );
    }

    // ---- lines between clusters, with beads that travel along them
    final linkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..color = _w(.26);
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
        if (!cam.project(ax + (bx - ax) * u, 0, az + (bz - az) * u, o))
          continue;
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
      if (a.vis && b.vis)
        canvas.drawLine(Offset(a.sx, a.sy), Offset(b.sx, b.sy), crossPaint);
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
      if (n.sx < -20 ||
          n.sx > size.width + 20 ||
          n.sy < -20 ||
          n.sy > size.height + 20) continue;

      final hit = m != null && m.contains(n.n.id);
      var dim = m == null ? 1.0 : (hit ? 1.0 : .12);
      if (sel != null && sel.kind != _Kind.core) {
        final same = n.cluster == selCluster;
        final inSub = selSub != null &&
            n.hub >= 0 &&
            selSub.contains(s.classes[n.hub].c.id);
        dim *= selSub != null
            ? (inSub ? 1.0 : (same ? .55 : .2))
            : (same ? 1.0 : .25);
      }
      final dc = (.30 * f / n.sz * n.size).clamp(1.5, 8.5).toDouble() *
          (hit ? 1.7 : 1.0) *
          n.appear;
      final sc = dc * 3.8 / _dotPx;
      final tw = .9 + .1 * math.sin(t * 1.6 + n.tw);
      if (NoteStatus.isFinished(n.n.status)) dim *= .35;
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
        final pt = n.petal >= 0 ? s.petals[n.petal] : null;
        // a note hangs on the core of its petal, or on the hub when the petal sits on it
        final onCore = pt != null && pt.core && pt.vis;
        final tx = onCore ? pt.sx : (h != null ? h.sx : cl.sx);
        final ty = onCore ? pt.sy : (h != null ? h.sy : cl.sy);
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
    // petal core to its hub
    k = 0;
    if (_tmp.length < s.petals.length * 4)
      _tmp = Float32List(s.petals.length * 4);
    for (final p in s.petals) {
      if (!p.core || !p.vis) continue;
      final h = s.classes[p.hub];
      if (!h.vis || s.clusters[p.cluster].detail <= 0) continue;
      _tmp[k++] = p.sx;
      _tmp[k++] = p.sy;
      _tmp[k++] = h.sx;
      _tmp[k++] = h.sy;
    }
    if (k > 0) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_tmp, 0, k),
        Paint()
          ..strokeWidth = .8
          ..color = _w(.16 * maxDetail),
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
        if (p.vis)
          canvas.drawLine(Offset(c.sx, c.sy), Offset(p.sx, p.sy), hubLine);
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

    // ---- petal cores: small soft glows in the middle of every rosette
    for (final p in s.petals) {
      if (!p.core || !p.vis) continue;
      final cl = s.clusters[p.cluster];
      if (cl.sr < 30) continue;
      var a = .9;
      if (m != null) a *= _hitClusters.contains(cl.index) ? 1.0 : .25;
      if (sel != null && sel.kind != _Kind.core)
        a *= cl.index == selCluster ? 1.0 : .3;
      final at = Offset(p.sx, p.sy);
      final r = (.34 * f / p.sz).clamp(2.0, 9.0).toDouble();
      canvas.drawCircle(
        at,
        r * 3,
        Paint()
          ..shader = ui.Gradient.radial(
              at, r * 3, [_argb(p.col, .42 * a), _argb(p.col, 0)])
          ..blendMode = BlendMode.plus,
      );
      canvas.drawCircle(at, r, Paint()..color = _argb(0xFFFFFF, .9 * a));
    }
    // the vault itself: a bright centre in the middle of its rings
    final vault = s.clusters[0];
    if (vault.vis && vault.sr > 6) {
      final at = Offset(vault.sx, vault.sy);
      final r = (vault.sr * .09).clamp(3.0, 12.0).toDouble();
      canvas.drawCircle(
        at,
        r * 3.4,
        Paint()
          ..shader = ui.Gradient.radial(
              at, r * 3.4, [_argb(0xF4A6C8, .55), _argb(0xF4A6C8, 0)])
          ..blendMode = BlendMode.plus,
      );
      canvas.drawCircle(at, r, Paint()..color = _argb(0xFFFFFF, .95));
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
          ..shader = ui.Gradient.radial(
              p, r * 3.4, [_argb(c.col, .5 * a), _argb(c.col, 0)])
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
      final show = cl.detail > .15 ||
          (s.related != null && s.related!.contains(c.index)) ||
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
    // titles of the nearest notes, only when the camera is really close
    if (maxDetail > .5) {
      final near = <_Nt>[];
      for (final n in s.notes) {
        if (!n.vis || n.sz > 26 || n.appear < .9) continue;
        if (n.sx < 10 ||
            n.sx > size.width - 10 ||
            n.sy < 10 ||
            n.sy > size.height - 10) continue;
        if (m != null && !m.contains(n.n.id)) continue;
        near.add(n);
      }
      near.sort((a, b) => a.sz.compareTo(b.sz));
      final ink = <Rect>[];
      for (final n in near.take(70)) {
        final tp =
            _tp(n.n.title, 9.5, (.75 * maxDetail).clamp(0.0, .8).toDouble());
        final r =
            Rect.fromLTWH(n.sx + 5, n.sy - tp.height / 2, tp.width, tp.height);
        if (ink.any((x) => x.overlaps(r)))
          continue; // no piles of overlapping text
        ink.add(r);
        tp.paint(canvas, r.topLeft);
      }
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
      if (sel != null && sel.kind != _Kind.core && c.index != selCluster)
        a *= .5;
      final fs = (10.5 + c.sr * .05).clamp(10.5, 24.0).toDouble();
      final title = c.index == 0 ? c.name.toUpperCase() : c.name;
      final tp = _tp(title, fs, a, ls: c.index == 0 ? 1.4 : 0);
      final y = c.sy - c.sr * 1.14 - tp.height - 2;
      tp.paint(canvas, Offset(c.sx - tp.width / 2, y));
      if (c.index == 0 && c.sr > 20) {
        final t2 = _tp(
            '${s.notes.length} ЗАМЕТОК · ${s.classes.length} КЛАССОВ',
            9,
            .5 * a,
            mono: true,
            ls: .6);
        t2.paint(canvas, Offset(c.sx - t2.width / 2, y + tp.height + 1));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GalaxyPainter old) => old.s != s;
}
