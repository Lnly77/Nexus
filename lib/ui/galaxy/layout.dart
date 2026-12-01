part of '../galaxy_page.dart';

// ============================================================== layout
//
// Pure geometry, no drawing. All places are local to a cluster (x and z on the
// plane, y is the thin height), the painter turns the cluster around its middle.
//
//   notes of a class  -> petals (rosettes of related notes)
//   petals of a class -> packed round the hub  -> group of radius g
//   groups of a root  -> packed in a disc, each in the direction of its parent
//   clusters          -> packed round the vault, nearest free spot first

final _wordRe = RegExp(r'\p{L}{3,}', unicode: true);

/// The first real word of a title, lower-case: "Идея по учёбе 12" -> "идея".
String _wordKey(String title) {
  final m = _wordRe.firstMatch(title.toLowerCase());
  return m == null ? '~' : m.group(0)!;
}

class _PetalSeed {
  _PetalSeed(this.key, this.notes);
  final String key;
  final List<int> notes;
}

/// Splits the notes of one class (indices into [nts]) into petals. Notes with
/// the same first title word go together; rare words are pooled; a group that
/// is too big is cut into equal parts. Deterministic, so a petal keeps its
/// notes when other notes are added.
List<_PetalSeed> _splitPetals(List<int> idx, List<_Nt> nts, int maxP) {
  const minP = 5;
  final keys = <int, String>{for (final i in idx) i: _wordKey(nts[i].n.title)};
  final sorted = [...idx]..sort((a, b) {
      final c = keys[a]!.compareTo(keys[b]!);
      return c != 0 ? c : nts[a].n.id.compareTo(nts[b].n.id);
    });
  final groups = <String, List<int>>{};
  for (final i in sorted) {
    (groups[keys[i]!] ??= []).add(i);
  }
  final out = <_PetalSeed>[];
  final rest = <int>[];
  for (final key in groups.keys) {
    final g = groups[key]!;
    if (g.length >= minP) {
      final parts = (g.length / maxP).ceil();
      for (var p = 0; p < parts; p++) {
        out.add(_PetalSeed('$key#$p', g.sublist(p * g.length ~/ parts, (p + 1) * g.length ~/ parts)));
      }
    } else {
      rest.addAll(g);
    }
  }
  if (rest.isNotEmpty) {
    final parts = (rest.length / maxP).ceil();
    for (var p = 0; p < parts; p++) {
      out.add(_PetalSeed('~#$p', rest.sublist(p * rest.length ~/ parts, (p + 1) * rest.length ~/ parts)));
    }
  }
  return out;
}

/// The nearest free spot round (cx, cz) for a circle of radius [r], looking
/// from direction [pref] outwards from distance [d0]. [placed] holds circles
/// as x, z, radius triples. Returns [x, z].
List<double> _findSpot(
  double cx,
  double cz,
  double r,
  List<double> placed,
  double pref,
  double gap,
  double d0,
) {
  var d = d0;
  final step = math.max(.4, r * .12);
  var x = cx + math.cos(pref) * d, z = cz + math.sin(pref) * d;
  for (var guard = 0; guard < 6000; guard++) {
    final nA = math.max(14, (_tau * d / (r * .5 + 1)).ceil());
    for (var a = 0; a < nA; a++) {
      final off = ((a + 1) ~/ 2) * (a.isOdd ? 1 : -1) * _tau / nA;
      x = cx + math.cos(pref + off) * d;
      z = cz + math.sin(pref + off) * d;
      var ok = true;
      for (var j = 0; j < placed.length; j += 3) {
        final dx = x - placed[j], dz = z - placed[j + 1], need = r + placed[j + 2] + gap;
        if (dx * dx + dz * dz < need * need) {
          ok = false;
          break;
        }
      }
      if (ok) return [x, z];
    }
    d += step;
  }
  return [x, z];
}

/// Packs circles round the origin, the biggest first. Returns x, z pairs.
List<double> _packAround(List<double> radii, double r0, double rot, double gap) {
  final n = radii.length;
  final out = List<double>.filled(n * 2, 0);
  final placed = <double>[];
  final order = List<int>.generate(n, (i) => i)
    ..sort((a, b) {
      final c = radii[b].compareTo(radii[a]);
      return c != 0 ? c : a.compareTo(b);
    });
  for (var k = 0; k < n; k++) {
    final i = order[k], r = radii[i];
    final s = _findSpot(0, 0, r, placed, rot + k * _gold, gap, r0 + r + gap);
    out[i * 2] = s[0];
    out[i * 2 + 1] = s[1];
    placed
      ..add(s[0])
      ..add(s[1])
      ..add(r);
  }
  return out;
}

/// Makes the petals of every class and the radius [_Cls.g] of its group.
void _buildPetals(
  List<_Cls> classes,
  List<_Nt> nts,
  List<List<int>> classNotes,
  double spread,
  List<_Petal> petals,
) {
  for (var i = 0; i < classes.length; i++) {
    final c = classes[i];
    final ids = classNotes[i];
    final maxP = math.max(40, (ids.length / 36).ceil()); // at most ~36 petals per class
    final rnd = math.Random(_hash(c.c.id));
    final rot = rnd.nextDouble() * _tau;
    final mine = <_Petal>[];
    for (final s in _splitPetals(ids, nts, maxP)) {
      final p = _Petal(i, s.key)..notes = s.notes;
      p.r = (.9 + .42 * math.sqrt(s.notes.length)) * spread;
      p.pr = p.r * 1.12 + .3;
      c.petals.add(petals.length);
      petals.add(p);
      mine.add(p);
    }
    if (mine.isEmpty) {
      c.g = 1.4;
    } else if (mine.length == 1) {
      mine[0].core = false; // sits right on the hub
      c.g = mine[0].pr;
    } else {
      final pos = _packAround([for (final p in mine) p.pr], 1.4, rot, .6 * spread);
      var g = 1.4;
      for (var k = 0; k < mine.length; k++) {
        final p = mine[k];
        p.rx = pos[k * 2];
        p.rz = pos[k * 2 + 1];
        p.ry = (rnd.nextDouble() - .5) * .5 * math.min(p.pr, 6.0);
        g = math.max(g, math.sqrt(p.rx * p.rx + p.rz * p.rz) + p.pr);
      }
      c.g = g;
    }
  }
}

/// Places a root class and everything below it inside its cluster and the
/// notes inside their petals. Returns the radius of the cluster (with margin).
double _layoutCluster(
  int rootIdx,
  List<_Cls> classes,
  List<_Petal> petals,
  List<_Nt> nts,
  double spread,
) {
  final root = classes[rootIdx];
  final members = <int>[];
  void walk(int i) {
    members.add(i);
    for (final k in classes[i].kids) {
      walk(k);
    }
  }

  walk(rootIdx);

  // ---- hubs: every class is looked for round the middle, in the direction of
  // its parent, so a branch stays together and the cluster stays a round disc
  root
    ..lx = 0
    ..ly = 0
    ..lz = 0;
  final placed = <double>[0, 0, root.g];
  final order = members.sublist(1)
    ..sort((a, b) {
      final d = classes[a].depth.compareTo(classes[b].depth);
      return d != 0 ? d : classes[a].c.id.compareTo(classes[b].c.id);
    });
  final gap = .8 * spread;
  for (final i in order) {
    final c = classes[i];
    final p = classes[c.parent];
    final rnd = math.Random(_hash(c.c.id));
    final pref = c.parent == rootIdx
        ? (_hash(c.c.id) % 1000) / 1000 * _tau
        : math.atan2(p.lz, p.lx) + (rnd.nextDouble() - .5) * .8;
    final s = _findSpot(0, 0, c.g, placed, pref, gap, root.g * .6);
    c.lx = s[0];
    c.lz = s[1];
    c.ly = p.ly + (rnd.nextDouble() - .5) * .5 * math.min(c.g, 8.0);
    placed
      ..add(s[0])
      ..add(s[1])
      ..add(c.g);
  }

  // ---- centre the cluster on the middle of its content, then measure it
  var x0 = double.infinity, x1 = -double.infinity, z0 = double.infinity, z1 = -double.infinity;
  for (final i in members) {
    final c = classes[i];
    x0 = math.min(x0, c.lx - c.g);
    x1 = math.max(x1, c.lx + c.g);
    z0 = math.min(z0, c.lz - c.g);
    z1 = math.max(z1, c.lz + c.g);
  }
  final mx = (x0 + x1) / 2, mz = (z0 + z1) / 2;
  var ext = 1.0;
  for (final i in members) {
    final c = classes[i];
    c.lx -= mx;
    c.lz -= mz;
    ext = math.max(ext, math.sqrt(c.lx * c.lx + c.lz * c.lz) + c.g);
    for (final pi in c.petals) {
      final p = petals[pi];
      p.lx = c.lx + (p.core ? p.rx : 0);
      p.ly = c.ly + (p.core ? p.ry : 0);
      p.lz = c.lz + (p.core ? p.rz : 0);
    }
  }

  // ---- notes: a rosette in every petal (a sunflower spiral, dense in the
  // middle, a thin lens in height); petals at the edge throw rays outwards
  var tip = ext;
  for (final i in members) {
    final c = classes[i];
    final count = c.petals.length;
    for (var k = 0; k < count; k++) {
      final p = petals[c.petals[k]];
      final ids = p.notes;
      final total = ids.length;
      final rnd = math.Random(_hash('${c.c.id}|${p.key}'));
      p.hue = c.hue + ((k - (count - 1) / 2) * .1).clamp(-.3, .3).toDouble();
      p.col = _hsl(p.hue, .62, .74);
      p.cluster = c.cluster;
      final dist = math.sqrt(p.lx * p.lx + p.lz * p.lz);
      final nray = (total >= 14 && dist > .4 * ext) ? (total * .14).floor() : 0;
      final body = total - nray;
      final big = p.r;
      for (var j = 0; j < body; j++) {
        final nt = nts[ids[j]];
        var rr = big * math.pow((j + .5) / math.max(body, 1), .62).toDouble();
        final a = j * _gold + rnd.nextDouble() * .25;
        rr += (rnd.nextDouble() - .5) * (big / math.sqrt(math.max(body, 1))) * .6;
        final t = (rr / big).abs().clamp(0.0, 1.0).toDouble();
        final thick = .45 * big * math.sqrt(math.max(0.0, 1 - t * t));
        nt.lx = p.lx + math.cos(a) * rr;
        nt.ly = p.ly + (rnd.nextDouble() * 2 - 1) * thick;
        nt.lz = p.lz + math.sin(a) * rr;
        nt.petal = c.petals[k];
        nt.ray = false;
        nt.color = _hsl(p.hue + (rnd.nextDouble() - .5) * .04, .6 + .15 * rnd.nextDouble(),
            .66 + .16 * rnd.nextDouble());
      }
      if (nray > 0) {
        final rays = math.max(1, math.min(4, nray ~/ 5));
        final out = math.atan2(p.lz, p.lx);
        final angs = <double>[
          for (var q = 0; q < rays; q++) out + (q - (rays - 1) / 2) * .55 + (rnd.nextDouble() - .5) * .2,
        ];
        final per = (nray / rays).ceil();
        final sp = math.max(.35, math.min(.95, .9 * big / per));
        for (var j = 0; j < nray; j++) {
          final nt = nts[ids[body + j]];
          final q = j % rays, step = j ~/ rays;
          final d = big * 1.05 + step * sp;
          final a = angs[q] + (rnd.nextDouble() - .5) * .05;
          nt.lx = p.lx + math.cos(a) * d;
          nt.ly = p.ly + (rnd.nextDouble() - .5) * .3;
          nt.lz = p.lz + math.sin(a) * d;
          nt.petal = c.petals[k];
          nt.ray = true;
          nt.color = _hsl(p.hue + (rnd.nextDouble() - .5) * .04, .65, .74);
          tip = math.max(tip, dist + d);
        }
      }
    }
  }
  return tip + 1.2;
}
