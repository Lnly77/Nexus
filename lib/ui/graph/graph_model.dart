import '../../data/models.dart';
import '../../domain/note_kinds.dart';

/// The practical graph: what is a node, what is an edge, and which of them are
/// shown. Pure data and rules, no drawing, so it can be tested.
enum GraphMode {
  structure('Структура'),
  links('Связи'),
  time('Время'),
  status('Статусы');

  const GraphMode(this.title);
  final String title;
}

/// What an edge means.
enum EdgeKind {
  hierarchy, // class to its subclass (main parent)
  crossParent, // class to an extra parent
  member, // class to a note whose main class it is
  extraMember, // class to a note that also belongs to it
  link, // note to note
}

class GNode {
  GNode({
    required this.key,
    required this.isClass,
    required this.label,
    required this.hue,
    this.noteId,
    this.classId,
    this.kindId = 'note',
    this.status = 'open',
    this.weight = 0,
    this.at,
    this.overdue = false,
    this.lane = 0,
  });

  /// "c:<class id>" or "n:<note id>".
  final String key;
  final bool isClass;
  final String label;

  /// 0..1, the same hue the map gives the class.
  final double hue;
  final String? noteId;
  final String? classId;
  final String kindId;
  final String status;

  /// Classes: notes directly in it. Notes: number of links.
  int weight;
  final DateTime? at;
  final bool overdue;

  /// Index of the root class (a row in the time and status layouts).
  final int lane;

  bool get finished => NoteStatus.isFinished(status);
  bool get taskLike => !isClass && NoteKinds.byId(kindId).hasStatus;
  bool get dated => !isClass && NoteKinds.byId(kindId).hasDate;
}

class GEdge {
  const GEdge(this.a, this.b, this.kind, [this.linkKind]);
  final int a;
  final int b;
  final EdgeKind kind;
  final String? linkKind;
}

class GraphDateRange {
  const GraphDateRange(this.start, this.end);

  final DateTime start;
  final DateTime end;

  bool contains(DateTime value) {
    final date = DateTime(value.year, value.month, value.day);
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    return !date.isBefore(first) && !date.isAfter(last);
  }
}

enum GraphProtectionFilter { all, protectedOnly, unprotectedOnly }

class GraphFilter {
  const GraphFilter(
      {this.kinds = const {},
      this.rootClassIds = const {},
      this.statuses = const {},
      this.dateRange,
      this.protection = GraphProtectionFilter.all,
      this.hideDone = false});

  /// Empty means all.
  final Set<String> kinds;
  final Set<String> rootClassIds;
  final Set<String> statuses;
  final GraphDateRange? dateRange;
  final GraphProtectionFilter protection;
  final bool hideDone;

  bool get isEmpty =>
      kinds.isEmpty &&
      rootClassIds.isEmpty &&
      statuses.isEmpty &&
      dateRange == null &&
      protection == GraphProtectionFilter.all &&
      !hideDone;

  GraphFilter copyWith(
          {Set<String>? kinds,
          Set<String>? rootClassIds,
          Set<String>? statuses,
          GraphDateRange? dateRange,
          bool clearDateRange = false,
          GraphProtectionFilter? protection,
          bool? hideDone}) =>
      GraphFilter(
        kinds: kinds ?? this.kinds,
        rootClassIds: rootClassIds ?? this.rootClassIds,
        statuses: statuses ?? this.statuses,
        dateRange: clearDateRange ? null : dateRange ?? this.dateRange,
        protection: protection ?? this.protection,
        hideDone: hideDone ?? this.hideDone,
      );
}

class GraphData {
  GraphData(this.nodes, this.edges, this.index, this.roots);
  final List<GNode> nodes;
  final List<GEdge> edges;
  final Map<String, int> index;

  /// Root classes in lane order (for labels of the time and status layouts).
  final List<NoteClass> roots;

  /// Neighbours of a node (one step), built on demand.
  late final List<List<int>> adjacency = () {
    final adj = List.generate(nodes.length, (_) => <int>[]);
    for (final e in edges) {
      adj[e.a].add(e.b);
      adj[e.b].add(e.a);
    }
    return adj;
  }();

  /// The shortest chain of nodes from [a] to [b] (breadth first), or empty.
  List<int> path(int a, int b) {
    if (a == b) return [a];
    final prev = List<int>.filled(nodes.length, -1);
    final seen = List<bool>.filled(nodes.length, false)..[a] = true;
    final queue = <int>[a];
    for (var i = 0; i < queue.length; i++) {
      for (final n in adjacency[queue[i]]) {
        if (seen[n]) continue;
        seen[n] = true;
        prev[n] = queue[i];
        if (n == b) {
          final out = <int>[b];
          var cur = b;
          while (prev[cur] != -1) {
            cur = prev[cur];
            out.add(cur);
          }
          return out.reversed.toList();
        }
        queue.add(n);
      }
    }
    return const [];
  }
}

class GraphBuilder {
  static GraphData build({
    required List<NoteClass> classes,
    required List<Note> notes,
    required List<RawLink> links,
    required GraphMode mode,
    required GraphFilter filter,
    required DateTime now,
  }) {
    final byId = {for (final c in classes) c.id: c};
    final order = {for (var i = 0; i < classes.length; i++) classes[i].id: i};
    final protectionCache = <String, bool>{};

    bool isProtectedClass(String id) => protectionCache.putIfAbsent(id, () {
          final visited = <String>{};
          final pending = <String>[id];
          while (pending.isNotEmpty) {
            final current = pending.removeLast();
            if (!visited.add(current)) continue;
            final currentClass = byId[current];
            if (currentClass == null) continue;
            if (currentClass.encrypted) return true;
            pending.addAll(currentClass.parentIds);
          }
          return false;
        });

    bool matchesProtection(bool isProtected) => switch (filter.protection) {
          GraphProtectionFilter.all => true,
          GraphProtectionFilter.protectedOnly => isProtected,
          GraphProtectionFilter.unprotectedOnly => !isProtected,
        };

    // the root of every class: follow the main parent up
    String rootOf(String id) {
      var cur = id;
      for (var i = 0; i < 30; i++) {
        final p = byId[cur]?.parentIds;
        if (p == null || p.isEmpty || !byId.containsKey(p.first)) return cur;
        cur = p.first;
      }
      return cur;
    }

    final roots = [
      for (final c in classes)
        if (c.parentIds.isEmpty || !byId.containsKey(c.parentIds.first)) c
    ];
    final lane = {for (var i = 0; i < roots.length; i++) roots[i].id: i};
    double hue(String classId) =>
        ((order[classId] ?? 0) * .61803398875 + .08) % 1.0;
    final today = DateTime(now.year, now.month, now.day);

    // notes that pass the filter
    final shown = <Note>[];
    for (final n in notes) {
      if (filter.kinds.isNotEmpty && !filter.kinds.contains(n.kind)) continue;
      final p = n.primaryClassId;
      if (filter.rootClassIds.isNotEmpty &&
          (p == null || !filter.rootClassIds.contains(rootOf(p)))) continue;
      if (filter.statuses.isNotEmpty &&
          (!NoteKinds.byId(n.kind).hasStatus ||
              !filter.statuses.contains(n.status))) continue;
      final dateRange = filter.dateRange;
      if (dateRange != null && !dateRange.contains(n.eventAt ?? n.createdAt))
        continue;
      if (filter.protection != GraphProtectionFilter.all) {
        final noteClasses = {...n.classIds, if (p != null) p};
        if (!matchesProtection(noteClasses.any(isProtectedClass))) continue;
      }
      if (filter.hideDone && NoteStatus.isFinished(n.status)) continue;
      if (mode == GraphMode.status && !NoteKinds.byId(n.kind).hasStatus)
        continue;
      if (mode == GraphMode.time &&
          (n.eventAt ?? n.createdAt).millisecondsSinceEpoch == 0) continue;
      shown.add(n);
    }
    final shownIds = {for (final n in shown) n.id};
    final usable = [
      for (final l in links)
        if (shownIds.contains(l.from) && shownIds.contains(l.to)) l,
    ];
    final linked = {
      for (final l in usable) ...[l.from, l.to]
    };

    final nodes = <GNode>[];
    final index = <String, int>{};
    int addNode(GNode n) {
      index[n.key] = nodes.length;
      nodes.add(n);
      return nodes.length - 1;
    }

    final showClasses = mode == GraphMode.structure || mode == GraphMode.links;
    final noteList = mode == GraphMode.links
        ? [
            for (final n in shown)
              if (linked.contains(n.id)) n
          ]
        : shown;

    if (showClasses) {
      // in "links" mode only the classes of the shown notes
      final needed = <String>{};
      if (mode == GraphMode.links) {
        for (final n in noteList) {
          for (final id in n.classIds) {
            needed.add(id);
          }
        }
      }
      for (final c in classes) {
        if (mode == GraphMode.links && !needed.contains(c.id)) continue;
        if (filter.rootClassIds.isNotEmpty &&
            !filter.rootClassIds.contains(rootOf(c.id))) continue;
        if (filter.protection != GraphProtectionFilter.all &&
            !matchesProtection(isProtectedClass(c.id))) continue;
        addNode(GNode(
          key: 'c:${c.id}',
          isClass: true,
          label: c.name,
          hue: hue(c.id),
          classId: c.id,
          lane: lane[rootOf(c.id)] ?? 0,
        ));
      }
    }
    for (final n in noteList) {
      final p = n.primaryClassId;
      final k = NoteKinds.byId(n.kind);
      final at = n.eventAt;
      addNode(GNode(
        key: 'n:${n.id}',
        isClass: false,
        label: n.title,
        hue: p == null ? 0 : hue(p),
        noteId: n.id,
        classId: p,
        kindId: n.kind,
        status: n.status,
        at: at ?? n.createdAt,
        overdue: k.hasStatus &&
            at != null &&
            at.isBefore(today) &&
            !NoteStatus.isFinished(n.status),
        lane: p == null ? 0 : (lane[rootOf(p)] ?? 0),
      ));
    }

    final edges = <GEdge>[];
    void edge(String a, String b, EdgeKind kind, [String? linkKind]) {
      final ia = index[a], ib = index[b];
      if (ia != null && ib != null) edges.add(GEdge(ia, ib, kind, linkKind));
    }

    if (showClasses) {
      for (final c in classes) {
        for (var i = 0; i < c.parentIds.length; i++) {
          edge('c:${c.id}', 'c:${c.parentIds[i]}',
              i == 0 ? EdgeKind.hierarchy : EdgeKind.crossParent);
        }
      }
      for (final n in noteList) {
        for (final id in n.classIds) {
          edge('n:${n.id}', 'c:$id',
              id == n.primaryClassId ? EdgeKind.member : EdgeKind.extraMember);
        }
      }
    }
    for (final l in usable) {
      edge('n:${l.from}', 'n:${l.to}', EdgeKind.link, l.kind);
    }

    // sizes: classes by the notes in them, notes by their links
    for (final n in noteList) {
      final p = n.primaryClassId;
      if (p != null && index['c:$p'] != null) nodes[index['c:$p']!].weight++;
    }
    for (final e in edges) {
      if (e.kind == EdgeKind.link) {
        nodes[e.a].weight++;
        nodes[e.b].weight++;
      }
    }
    return GraphData(nodes, edges, index, roots);
  }
}
