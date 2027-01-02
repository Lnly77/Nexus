part of '../galaxy_page.dart';

class _Scene extends ChangeNotifier {
  final cam = _Cam();
  List<_Cls> classes = [];
  List<_Nt> notes = [];
  List<_Petal> petals = [];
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

  /// Reads the repository and lays everything out. With [keepCamera] the old
  /// places are remembered, so old points drift to their new places.
  void build(Repository repo, {bool keepCamera = false}) {
    final cs = repo.classes();
    final ns = repo.allNotes();
    // Petals and clusters get a little more room as the vault grows.
    spread = 1 + .3 * math.log(1 + ns.length / 300.0);

    // Where everything is now, for the growth animation.
    final animate = keepCamera && painted && notes.isNotEmpty;
    final oldN = {
      for (final n in notes) n.n.id: [n.wx, n.wy, n.wz],
    };
    final oldH = {
      for (final c in classes) c.c.id: [c.wx, c.wy, c.wz],
    };
    final oldP = {
      for (final p in petals)
        if (p.core && p.hub < classes.length)
          '${classes[p.hub].c.id}|${p.key}': [p.wx, p.wy, p.wz],
    };
    final oldK = {
      for (final k in clusters)
        (k.root < 0 || k.root >= classes.length ? '' : classes[k.root].c.id): [
          k.cx + k.ox,
          k.cz + k.oz,
        ],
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
      if (steps > cs.length)
        parent[i] = -1; // a cycle (not possible through the repository)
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

    // ---- notes and their main class
    notes = [];
    noteIndex = {};
    final classNotes = List<List<int>>.generate(cs.length, (_) => <int>[]);
    final orphans = <int>[];
    final now = DateTime.now();
    for (final n in ns) {
      final nt = _Nt(n);
      final cid =
          n.primaryClassId ?? (n.classIds.isEmpty ? null : n.classIds.first);
      final k = cid == null ? null : byId[cid];
      final rnd = math.Random(_hash(n.id));
      nt.size = .8 + rnd.nextDouble() * .5;
      nt.tw = rnd.nextDouble() * 6.28;
      nt.bright = .75 + rnd.nextDouble() * .25;
      if (n.eventAt != null)
        nt.days = (n.eventAt!.difference(now).inMinutes / 1440).ceil();
      noteIndex[n.id] = notes.length;
      if (k != null) {
        nt.hub = k;
        classNotes[k].add(notes.length);
        classes[k].count++;
      } else {
        orphans.add(notes.length);
      }
      notes.add(nt);
    }

    // ---- clusters: the vault first, then one per root class
    clusters = [
      _Cluster(0, -1)
        ..name = 'Nexus'
        ..spinRate = .03,
    ];
    for (var i = 0; i < cs.length; i++) {
      if (parent[i] >= 0) continue;
      final k = _Cluster(clusters.length, i)..name = classes[i].c.name;
      final rnd = math.Random(_hash(classes[i].c.id) ^ 0x3c1);
      k.spinRate = (.03 + .04 * rnd.nextDouble()) * (rnd.nextBool() ? 1 : -1);
      k.phase = rnd.nextDouble() * 2 * math.pi;
      clusters.add(k);
    }
    final clusterOfRoot = {
      for (final k in clusters)
        if (k.root >= 0) k.root: k.index,
    };
    for (var i = 0; i < cs.length; i++) {
      classes[i].cluster = clusterOfRoot[rootOf[i]] ?? 0;
    }

    // ---- petals, groups, clusters (see layout.dart)
    petals = [];
    _buildPetals(classes, notes, classNotes, spread, petals);
    for (final k in clusters) {
      if (k.root >= 0)
        k.r = _layoutCluster(k.root, classes, petals, notes, spread);
    }
    for (final p in petals) {
      p.cluster = classes[p.hub].cluster;
    }
    for (final n in notes) {
      if (n.hub >= 0) {
        n.cluster = classes[n.hub].cluster;
        clusters[n.cluster].count++;
      }
    }

    // ---- the vault: unfiled notes on concentric rings round a bright centre
    final core = clusters[0];
    final rings = <List<double>>[];
    var cap = 0;
    var ringR = 3.0;
    while (cap < orphans.length) {
      final c = (_tau * ringR / 1.0).floor();
      rings.add([ringR, c.toDouble()]);
      cap += c;
      ringR += 1.3;
    }
    var oi = 0;
    for (final ring in rings) {
      final cnt = ring[1].toInt();
      for (var j = 0; j < cnt && oi < orphans.length; j++, oi++) {
        final nt = notes[orphans[oi]];
        final rnd = math.Random(_hash(nt.n.id));
        final a = j / cnt * _tau + ring[0];
        nt.lx = math.cos(a) * ring[0];
        nt.ly = (rnd.nextDouble() - .5) * .5;
        nt.lz = math.sin(a) * ring[0];
        nt.color = _hsl(
          .93,
          .35 + .15 * rnd.nextDouble(),
          .72 + .12 * rnd.nextDouble(),
        );
        nt.cluster = 0;
        core.count++;
      }
    }
    core.r = (rings.isEmpty ? 1.6 : rings.last[0]) + 1.6;

    // ---- how far every hub reaches with everything below it (camera fly-to)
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
      var rch = c.g;
      for (final o in classes) {
        if (o.cluster != c.cluster || !s.contains(o.c.id)) continue;
        final dx = o.lx - c.lx, dz = o.lz - c.lz;
        rch = math.max(rch, math.sqrt(dx * dx + dz * dz) + o.g);
      }
      c.reach = rch;
    }
    _ancCache.clear();

    // ---- clusters on the plane: biggest first, each takes the nearest free
    // spot to the vault, starting from its own preferred direction
    final placed = <double>[0, 0, core.r];
    final order = [for (var i = 1; i < clusters.length; i++) i]
      ..sort((a, b) {
        final d = clusters[b].r.compareTo(clusters[a].r);
        return d != 0 ? d : a.compareTo(b);
      });
    for (var idx = 0; idx < order.length; idx++) {
      final cl = clusters[order[idx]];
      final rnd = math.Random(_hash(classes[cl.root].c.id) ^ 0x51);
      final pref = idx * _gold + rnd.nextDouble() * .8;
      final gap = 3.5 + .12 * cl.r;
      final s = _findSpot(0, 0, cl.r, placed, pref, gap, core.r + cl.r + gap);
      cl.cx = s[0];
      cl.cz = s[1];
      placed
        ..add(s[0])
        ..add(s[1])
        ..add(cl.r);
    }

    // ---- lines between clusters: every cluster hangs on the nearest one placed
    // before it (so all are connected), plus its two nearest neighbours, plus
    // spokes from the vault, like the reference. A line never crosses a third cluster.
    tree.clear();
    final seen = <int>{};
    double gapBetween(int a, int b) {
      final dx = clusters[a].cx - clusters[b].cx,
          dz = clusters[a].cz - clusters[b].cz;
      return math.sqrt(dx * dx + dz * dz) - clusters[a].r - clusters[b].r;
    }

    bool crosses(int a, int b) {
      final ax = clusters[a].cx, az = clusters[a].cz;
      final bx = clusters[b].cx - ax, bz = clusters[b].cz - az;
      final len2 = bx * bx + bz * bz;
      for (var k = 0; k < clusters.length; k++) {
        if (k == a || k == b) continue;
        final px = clusters[k].cx - ax, pz = clusters[k].cz - az;
        final u = len2 == 0
            ? 0.0
            : ((px * bx + pz * bz) / len2).clamp(0.0, 1.0).toDouble();
        final dx = px - bx * u, dz = pz - bz * u;
        if (dx * dx + dz * dz < clusters[k].r * clusters[k].r * .8) return true;
      }
      return false;
    }

    void link(int a, int b, {bool force = false}) {
      final lo = math.min(a, b), hi = math.max(a, b);
      if (lo == hi || seen.contains(lo * 100000 + hi)) return;
      if (!force && crosses(lo, hi)) return;
      seen.add(lo * 100000 + hi);
      tree.add([lo, hi]);
    }

    final before = <int>[0];
    for (final i in order) {
      var best = 0;
      var bd = double.infinity;
      for (final j in before) {
        final d = gapBetween(i, j);
        if (d < bd) {
          bd = d;
          best = j;
        }
      }
      link(i, best, force: true);
      before.add(i);
    }
    for (var i = 0; i < clusters.length; i++) {
      final near =
          [
            for (var j = 0; j < clusters.length; j++)
              if (j != i) j,
          ]..sort((a, b) {
            final d = gapBetween(i, a).compareTo(gapBetween(i, b));
            return d != 0 ? d : a.compareTo(b);
          });
      for (final j in near.take(i == 0 ? 6 : 2)) {
        link(i, j);
      }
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

    // ---- growth animation: everything starts where it was and drifts to its new place
    if (animate) {
      double nx(_Cluster k, double lx, double lz) =>
          k.cx +
          lx * math.cos(k.phase + time * k.spinRate) -
          lz * math.sin(k.phase + time * k.spinRate);
      double nz(_Cluster k, double lx, double lz) =>
          k.cz +
          lx * math.sin(k.phase + time * k.spinRate) +
          lz * math.cos(k.phase + time * k.spinRate);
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
      for (final p in petals) {
        final o = oldP['${classes[p.hub].c.id}|${p.key}'];
        if (o == null || !p.core) continue;
        final k = clusters[p.cluster];
        p.ox = o[0] - nx(k, p.lx, p.lz);
        p.oy = o[1] - p.ly;
        p.oz = o[2] - nz(k, p.lx, p.lz);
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
      cam.goalRad = c.parent < 0
          ? clusters[c.cluster].r * 3.2 + 6
          : c.reach * 3.4 + 5;
      rel.addAll(ancestorsOf(s.i));
      for (final id in c.subtree) {
        final x = classById[id];
        if (x != null) rel.add(x.index);
      }
    } else {
      final n = notes[s.i];
      cam.goalRad = math.max(
        7.0,
        (n.petal >= 0 ? petals[n.petal].r : 4.0) * .9 + 4,
      );
      for (final id in n.n.classIds) {
        final c = classById[id];
        if (c != null) rel.addAll(ancestorsOf(c.index));
      }
    }
    related = rel;
  }

  bool tick(double dt) {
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
      for (final p in petals) {
        p.ox *= kd;
        p.oy *= kd;
        p.oz *= kd;
        rest = math.max(rest, p.ox.abs() + p.oy.abs() + p.oz.abs());
      }
      for (final n in notes) {
        n.ox *= kd;
        n.oy *= kd;
        n.oz *= kd;
        n.appear += (1 - n.appear) * ka;
        rest = math.max(
          rest,
          n.ox.abs() + n.oy.abs() + n.oz.abs() + (1 - n.appear),
        );
      }
      if (rest < .01) morphing = false;
    }
    if (!dragging) {
      cam.th += cam.vth * dt;
      cam.ph = (cam.ph + cam.vph * dt).clamp(0.15, 2.99);
      final k = math.exp(-dt * 3.5);
      cam.vth *= k;
      cam.vph *= k;
      if (cam.vth.abs() < 0.001) cam.vth = 0;
      if (cam.vph.abs() < 0.001) cam.vph = 0;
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
    return dragging ||
        morphing ||
        cam.vth != 0 ||
        cam.vph != 0 ||
        (cam.rad - cam.goalRad).abs() > .01 ||
        (cam.tx - gx).abs() > .01 ||
        (cam.ty - gy).abs() > .01 ||
        (cam.tz - gz).abs() > .01;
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
