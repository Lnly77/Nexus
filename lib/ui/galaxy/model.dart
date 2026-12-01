part of '../galaxy_page.dart';

// ============================================================ scene and data
//
// The picture: a vault in the middle and a cluster for every root class around
// it, strung together by thin lines with beads on them.
//   cluster = a root class and everything below it, edge marked by a dashed ring
//   hub     = a class: a bright dot with its petals around it
//   petal   = a group of related notes (same first word of the title): a small
//             rosette of points with a faint core; peripheral ones throw rays
//   note    = one point, coloured like its petal
// More notes make bigger petals, more classes make bigger clusters, new
// clusters take the nearest free spot further out: the picture only grows.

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

const double _tau = 2 * math.pi;
const double _gold = 2.399963;

/// A class as a hub: a bright dot with its petals around it.
class _Cls {
  _Cls(this.c, this.index);
  final NoteClass c;
  final int index;
  int cluster = 0, depth = 0, parent = -1, count = 0; // count: notes whose main class this is
  int col = 0xFFFFFFFF;
  double hue = 0;
  double g = 2; // radius of the group: the hub and its petals
  double reach = 2; // radius of the hub with everything below it (camera fly-to)
  List<int> kids = [];
  List<int> petals = []; // indices into the scene's petals
  double lx = 0, ly = 0, lz = 0; // place inside the cluster
  double ox = 0, oy = 0, oz = 0; // growth drift, eases to 0
  Set<String> subtree = const {};
  // Filled by the painter.
  double wx = 0, wy = 0, wz = 0, sx = 0, sy = 0, sz = 1, rad = 6;
  bool vis = false;
}

/// A group of related notes of one class: a rosette with a faint core.
class _Petal {
  _Petal(this.hub, this.key);
  final int hub; // index into classes
  final String key; // stable name, used to match petals between rebuilds
  int cluster = 0, col = 0xFFFFFFFF;
  double hue = 0, r = 1, pr = 1; // rosette radius / radius with margin
  List<int> notes = []; // indices into the scene's notes
  bool core = true; // false when the petal sits right on its hub
  double rx = 0, ry = 0, rz = 0; // place relative to the hub
  double lx = 0, ly = 0, lz = 0; // place inside the cluster
  double ox = 0, oy = 0, oz = 0; // growth drift
  // Filled by the painter.
  double wx = 0, wy = 0, wz = 0, sx = 0, sy = 0, sz = 1;
  bool vis = false;
}

/// One cluster: the vault itself (root == -1) or a root class with everything below it.
class _Cluster {
  _Cluster(this.index, this.root);
  final int index;
  final int root; // index into classes, -1 for the vault
  String name = '';
  int count = 0;
  double r = 4; // radius of the content plus margin
  double cx = 0, cz = 0, ox = 0, oz = 0; // place on the plane, growth drift
  double spinRate = .03, phase = 0;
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
  int hub = -1, petal = -1, cluster = 0, color = 0xFFFFFFFF;
  bool ray = false;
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
