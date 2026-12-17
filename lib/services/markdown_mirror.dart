import 'dart:convert';
import 'dart:io';

import '../data/repository.dart';

class MirrorReport {
  const MirrorReport({this.notes = 0, this.classes = 0, this.skipped = 0, this.errors = const []});
  final int notes;
  final int classes;
  final int skipped; // the local copy was newer
  final List<String> errors;
}

/// Writes the whole vault to a folder as plain files and reads it back:
/// `classes.json` (the class graph) and `notes/<id>.md` (one note per file,
/// with a small header). Files of notes in protected classes contain the
/// encrypted text, never the plain one. Point a file-sync tool (Syncthing,
/// a cloud folder, Git) at the folder to move the vault between devices.
/// Deleting a note is not synced yet.
class MarkdownMirror {
  static Future<MirrorReport> exportTo(Directory dir, Repository repo) async {
    final notesDir = Directory('${dir.path}/notes');
    await notesDir.create(recursive: true);
    final classes = repo.classes();
    await File('${dir.path}/classes.json').writeAsString(
      const JsonEncoder.withIndent('  ').convert([
        for (final c in classes)
          {
            'id': c.id,
            'name': c.name,
            'parents': c.parentIds,
            'color': c.color,
            'encrypted': c.encrypted,
            if (c.leadMinutes != null) 'lead': c.leadMinutes,
            if (c.defaultKind != null) 'kind': c.defaultKind,
          },
      ]),
    );
    final notes = repo.allNotes(includeArchived: true);
    for (final n in notes) {
      final links = [
        for (final l in repo.linksOf(n.id))
          if (l.outgoing && l.kind != 'ref') '${l.kind}:${l.other.id}',
      ];
      final head = <String, Object?>{
        'id': n.id,
        'title': n.title,
        'class': n.primaryClassId,
        'classes': n.classIds,
        if (n.eventAt != null) 'event': n.eventAt!.toIso8601String(),
        if (n.repeat != 'none') 'repeat': n.repeat,
        if (n.leadMinutes != null) 'lead': n.leadMinutes,
        if (n.keywords.isNotEmpty) 'keywords': n.keywords,
        if (n.kind != 'note') 'kind': n.kind,
        if (n.status != 'open') 'status': n.status,
        if (n.doneAt != null) 'done': n.doneAt!.toIso8601String(),
        if (n.fields.isNotEmpty) 'fields': n.fields,
        if (n.archived) 'archived': true,
        if (links.isNotEmpty) 'links': links,
        'updated': n.updatedAt.toIso8601String(),
      };
      final b = StringBuffer('---\n');
      head.forEach((k, v) => b.writeln('$k: ${jsonEncode(v)}'));
      b.write('---\n${n.body}\n');
      await File('${notesDir.path}/${n.id}.md').writeAsString(b.toString());
    }
    return MirrorReport(notes: notes.length, classes: classes.length);
  }

  static Future<MirrorReport> importFrom(Directory dir, Repository repo) async {
    final errors = <String>[];
    final pendingLinks = <String, List<String>>{};
    var classCount = 0, noteCount = 0, skipped = 0;
    final classFile = File('${dir.path}/classes.json');
    if (await classFile.exists()) {
      try {
        final list = jsonDecode(await classFile.readAsString()) as List;
        repo.transaction(() {
          // Parents may come later in the list: first create all, then link.
          for (final c in list.cast<Map<String, dynamic>>()) {
            repo.upsertClass(
              id: c['id'] as String,
              name: c['name'] as String,
              parentIds: const [],
              color: c['color'] as int? ?? 0xFF9BB7FF,
              encrypted: c['encrypted'] as bool? ?? false,
              leadMinutes: (c['lead'] as List?)?.cast<int>(),
              defaultKind: c['kind'] as String?,
            );
          }
          for (final c in list.cast<Map<String, dynamic>>()) {
            repo.setParents(c['id'] as String, (c['parents'] as List).cast<String>());
          }
        });
        classCount = list.length;
      } catch (e) {
        errors.add('classes.json: $e');
      }
    }
    final notesDir = Directory('${dir.path}/notes');
    if (await notesDir.exists()) {
      final local = {for (final n in repo.allNotes(includeArchived: true)) n.id: n.updatedAt};
      final files = await notesDir.list().where((f) => f.path.endsWith('.md')).toList();
      repo.transaction(() {
        for (final f in files) {
          try {
            final parsed = _parse(File(f.path).readAsStringSync());
            final id = parsed.head['id'] as String;
            final updated = DateTime.parse(parsed.head['updated'] as String);
            final mine = local[id];
            if (mine != null && !updated.isAfter(mine)) {
              skipped++;
              continue;
            }
            final classes = (parsed.head['classes'] as List? ?? const []).cast<String>();
            final primary = parsed.head['class'] as String? ?? (classes.isEmpty ? null : classes.first);
            if (primary == null) throw 'no class';
            repo.saveNote(
              id: id,
              title: parsed.head['title'] as String,
              body: parsed.body,
              primaryClassId: primary,
              extraClassIds: [for (final c in classes) if (c != primary) c],
              eventAt: parsed.head['event'] == null ? null : DateTime.parse(parsed.head['event'] as String),
              repeat: parsed.head['repeat'] as String? ?? 'none',
              leadMinutes: (parsed.head['lead'] as List?)?.cast<int>(),
              keywords: parsed.head['keywords'] as String? ?? '',
              updatedAt: updated,
              kind: parsed.head['kind'] as String? ?? 'note',
              status: parsed.head['status'] as String? ?? 'open',
              doneAt: parsed.head['done'] == null ? null : DateTime.parse(parsed.head['done'] as String),
              fields: Map<String, Object?>.from(parsed.head['fields'] as Map? ?? const {}),
              archived: parsed.head['archived'] as bool? ?? false,
            );
            final ls = (parsed.head['links'] as List?)?.cast<String>();
            if (ls != null) pendingLinks[id] = ls;
            noteCount++;
          } catch (e) {
            errors.add('${f.path.split(RegExp(r'[\\/]')).last}: $e');
          }
        }
      });
    }
    // Links go last, when every note they point to exists.
    pendingLinks.forEach((from, list) {
      for (final s in list) {
        final i = s.indexOf(':');
        if (i > 0) repo.addLink(from, s.substring(i + 1), kind: s.substring(0, i));
      }
    });
    return MirrorReport(notes: noteCount, classes: classCount, skipped: skipped, errors: errors);
  }

  static ({Map<String, Object?> head, String body}) _parse(String text) {
    final lines = text.split('\n');
    if (lines.isEmpty || lines.first.trim() != '---') throw 'no header';
    final end = lines.indexOf('---', 1);
    if (end < 0) throw 'header not closed';
    final head = <String, Object?>{};
    for (final line in lines.sublist(1, end)) {
      final i = line.indexOf(': ');
      if (i < 0) continue;
      final raw = line.substring(i + 2);
      Object? v;
      try {
        v = jsonDecode(raw);
      } catch (_) {
        v = raw;
      }
      head[line.substring(0, i)] = v;
    }
    var body = lines.sublist(end + 1).join('\n');
    if (body.endsWith('\n')) body = body.substring(0, body.length - 1);
    return (head: head, body: body);
  }
}
