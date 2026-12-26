import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/models.dart';
import 'package:nexus/domain/note_kinds.dart';
import 'package:nexus/ui/graph/graph_layout.dart';
import 'package:nexus/ui/graph/graph_inertia.dart';
import 'package:nexus/ui/graph/graph_model.dart';

NoteClass cls(String id, String name, [List<String> parents = const []]) =>
    NoteClass(
        id: id, name: name, color: 0, encrypted: false, parentIds: parents);

NoteClass protectedCls(String id, String name,
        [List<String> parents = const []]) =>
    NoteClass(
        id: id, name: name, color: 0, encrypted: true, parentIds: parents);

Note note(String id, String cid,
        {String kind = 'note', String status = 'open', DateTime? at}) =>
    Note(
      id: id,
      title: id,
      body: '',
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
      classIds: [cid],
      primaryClassId: cid,
      kind: kind,
      status: status,
      eventAt: at,
    );

void main() {
  test('graph inertia is frame-rate independent and slows to a stop', () {
    const initial = Offset(1200, -600);
    final oneFrame =
        GraphInertia.displacement(initial, const Duration(microseconds: 16667));
    final twoFrames =
        GraphInertia.displacement(initial, const Duration(microseconds: 8333)) +
            GraphInertia.displacement(
                GraphInertia.decay(initial, const Duration(microseconds: 8333)),
                const Duration(microseconds: 8333));
    expect((oneFrame - twoFrames).distance, lessThan(.01));
    expect(
      GraphInertia.decay(initial, const Duration(milliseconds: 200)).distance,
      lessThan(initial.distance),
    );
    expect(
      GraphInertia.decay(initial, const Duration(seconds: 2)),
      Offset.zero,
    );
  });

  final classes = [
    cls('a', 'A'),
    cls('b', 'B', ['a']),
    cls('c', 'C')
  ];
  final notes = [
    note('n1', 'a', kind: 'task'),
    note('n2', 'b'),
    note('n3', 'c', kind: 'event', at: DateTime(2026, 12, 20)),
    note('n4', 'a', kind: 'task', status: 'done'),
  ];
  final links = [const RawLink('n1', 'n2', 'depends')];
  final now = DateTime(2026, 12, 15);

  GraphData build(GraphMode m, [GraphFilter f = const GraphFilter()]) =>
      GraphBuilder.build(
          classes: classes,
          notes: notes,
          links: links,
          mode: m,
          filter: f,
          now: now);

  test('structure: classes and notes, with hierarchy, membership and links',
      () {
    final g = build(GraphMode.structure);
    expect(g.nodes.length, 3 + 4);
    expect(g.edges.where((e) => e.kind == EdgeKind.hierarchy).length, 1);
    expect(g.edges.where((e) => e.kind == EdgeKind.member).length, 4);
    expect(g.edges.where((e) => e.kind == EdgeKind.link).single.linkKind,
        'depends');
  });

  test('filters: by root class and hide done', () {
    final onlyA =
        build(GraphMode.structure, const GraphFilter(rootClassIds: {'a'}));
    expect(onlyA.index.containsKey('c:c'), isFalse);
    expect(onlyA.index.containsKey('n:n3'), isFalse);
    expect(onlyA.index.containsKey('c:b'), isTrue);
    final noDone =
        build(GraphMode.structure, const GraphFilter(hideDone: true));
    expect(noDone.index.containsKey('n:n4'), isFalse);
  });

  test('status filters select only matching status-capable notes', () {
    final done = build(
        GraphMode.structure, const GraphFilter(statuses: {NoteStatus.done}));
    expect(done.nodes.where((n) => !n.isClass).map((n) => n.noteId), ['n4']);

    final active = build(GraphMode.structure,
        const GraphFilter(statuses: {NoteStatus.open, NoteStatus.waiting}));
    expect(
      active.nodes.where((n) => !n.isClass).map((n) => n.noteId),
      unorderedEquals(['n1']),
    );
  });

  test('date range includes both calendar days and uses event date first', () {
    final g = build(
      GraphMode.structure,
      GraphFilter(
        dateRange: GraphDateRange(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 1),
        ),
      ),
    );
    expect(
      g.nodes.where((n) => !n.isClass).map((n) => n.noteId),
      unorderedEquals(['n1', 'n2', 'n4']),
    );
  });

  test('protection filters include inherited protection from any ancestor', () {
    final protectedClasses = [
      cls('root', 'Root'),
      protectedCls('vault', 'Vault', ['root']),
      cls('child', 'Child', ['vault', 'public']),
      cls('public', 'Public'),
    ];
    final protectedNotes = [
      note('vault-note', 'vault'),
      note('child-note', 'child'),
      note('public-note', 'public'),
    ];

    GraphData protectedGraph(GraphProtectionFilter protection) =>
        GraphBuilder.build(
            classes: protectedClasses,
            notes: protectedNotes,
            links: const [],
            mode: GraphMode.structure,
            filter: GraphFilter(protection: protection),
            now: now);

    final protected = protectedGraph(GraphProtectionFilter.protectedOnly);
    expect(
      protected.nodes.where((n) => !n.isClass).map((n) => n.noteId),
      unorderedEquals(['vault-note', 'child-note']),
    );
    expect(protected.index.containsKey('c:vault'), isTrue);
    expect(protected.index.containsKey('c:child'), isTrue);
    expect(protected.index.containsKey('c:public'), isFalse);

    final ordinary = protectedGraph(GraphProtectionFilter.unprotectedOnly);
    expect(
      ordinary.nodes.where((n) => !n.isClass).map((n) => n.noteId),
      ['public-note'],
    );
    expect(ordinary.index.containsKey('c:root'), isTrue);
    expect(ordinary.index.containsKey('c:vault'), isFalse);
  });

  test('links mode keeps only linked notes and their classes', () {
    final g = build(GraphMode.links);
    expect(g.nodes.where((n) => !n.isClass).map((n) => n.noteId),
        unorderedEquals(['n1', 'n2']));
    expect(g.index.containsKey('c:c'), isFalse);
  });

  test('status mode keeps only notes with a status', () {
    final g = build(GraphMode.status);
    expect(g.nodes.every((n) => n.taskLike), isTrue);
    expect(g.nodes.length, 2);
  });

  test('a task before today and not finished is overdue', () {
    final late = GraphBuilder.build(
      classes: classes,
      notes: [note('x', 'a', kind: 'task', at: DateTime(2026, 12, 1))],
      links: const [],
      mode: GraphMode.structure,
      filter: const GraphFilter(),
      now: now,
    );
    expect(late.nodes.firstWhere((n) => !n.isClass).overdue, isTrue);
  });

  test('shortest path follows edges; unconnected nodes have none', () {
    final g = build(GraphMode.structure);
    final p = g.path(g.index['n:n1']!, g.index['n:n2']!);
    expect(p.length, 2); // the direct link
    expect(g.path(g.index['n:n1']!, g.index['n:n3']!), isEmpty);
  });

  test(
      'layout: deterministic, members stay near their class, classes do not overlap',
      () {
    GraphLayout run() {
      final l = GraphLayout()
        ..load(build(GraphMode.structure), GraphMode.structure, now);
      l.settle();
      return l;
    }

    final a = run(), b = run();
    expect(a.x, b.x);
    final g = a.data;
    final ca = g.index['c:a']!, cc = g.index['c:c']!, n1 = g.index['n:n1']!;
    double dist(int i, int j) =>
        (a.x[i] - a.x[j]) * (a.x[i] - a.x[j]) +
        (a.y[i] - a.y[j]) * (a.y[i] - a.y[j]);
    expect(dist(n1, ca), lessThan(120 * 120));
    expect(dist(ca, cc), greaterThan(40 * 40));
  });

  test('time layout puts earlier notes to the left', () {
    final g = GraphBuilder.build(
      classes: classes,
      notes: [
        note('early', 'a', at: DateTime(2026, 1, 1)),
        note('late', 'a', at: DateTime(2026, 12, 1))
      ],
      links: const [],
      mode: GraphMode.time,
      filter: const GraphFilter(),
      now: now,
    );
    final l = GraphLayout()..load(g, GraphMode.time, now);
    l.settle();
    expect(l.x[g.index['n:early']!], lessThan(l.x[g.index['n:late']!]));
  });

  test('status layout separates the columns', () {
    final g = GraphBuilder.build(
      classes: classes,
      notes: [
        note('o', 'a', kind: 'task'),
        note('d', 'a', kind: 'task', status: 'done')
      ],
      links: const [],
      mode: GraphMode.status,
      filter: const GraphFilter(),
      now: now,
    );
    final l = GraphLayout()..load(g, GraphMode.status, now);
    l.settle();
    expect(l.x[g.index['n:o']!], lessThan(l.x[g.index['n:d']!]));
  });
}
