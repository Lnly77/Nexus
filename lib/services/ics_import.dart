import '../data/repository.dart';
import '../domain/ics_parser.dart';

class IcsReport {
  const IcsReport({required this.imported, required this.skipped, required this.approximate});
  final int imported;
  final int skipped; // already imported, cancelled or old one-off events
  final int approximate; // repeat rule was simplified
}

/// Imports a calendar file (in Google Calendar: Settings, Import and export,
/// Export) as notes with dates. An event is imported once: its id comes from
/// the UID of the file, so importing the same file again changes nothing and
/// never overwrites what you edited.
class IcsImport {
  static IcsReport run(Repository repo, String icsText, {String? classId}) {
    final events = IcsParser.parse(icsText);
    final classes = repo.classes();
    if (classes.isEmpty) return const IcsReport(imported: 0, skipped: 0, approximate: 0);
    final target = classId ??
        (classes.where((c) => c.isRoot && c.name == 'События').firstOrNull ??
                classes.where((c) => c.isRoot).firstOrNull ??
                classes.first)
            .id;
    final known = {for (final n in repo.allNotes()) n.id};
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    var imported = 0, skipped = 0, approx = 0;
    repo.transaction(() {
      for (final e in events) {
        final id = 'ics-${_hash(e.uid)}';
        if (known.contains(id) || (e.repeat == 'none' && e.start.isBefore(cutoff))) {
          skipped++;
          continue;
        }
        final note = e.approximate
            ? '${e.description}\n\n(Правило повтора из календаря упрощено: проверь даты.)'.trim()
            : e.description;
        repo.saveNote(
          id: id,
          title: e.title,
          body: note,
          primaryClassId: target,
          eventAt: e.start,
          repeat: e.repeat,
          kind: 'event',
        );
        imported++;
        if (e.approximate) approx++;
      }
    });
    return IcsReport(imported: imported, skipped: skipped, approximate: approx);
  }

  static String _hash(String s) {
    var h = 0x811C9DC5;
    for (final u in s.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(36);
  }
}
