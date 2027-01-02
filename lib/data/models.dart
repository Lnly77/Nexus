/// A node of the class graph. Can have several parents.
class NoteClass {
  const NoteClass({
    required this.id,
    required this.name,
    required this.color,
    required this.encrypted,
    required this.parentIds,
    this.leadMinutes,
    this.defaultKind,
  });

  final String id;
  final String name;

  /// ARGB color, used for the class star in the galaxy view.
  final int color;

  /// Notes of this class (and of all its subclasses) must be stored encrypted.
  /// Applies to everything below it as well (the stricter rule wins).
  final bool encrypted;

  final List<String> parentIds;

  /// Default reminder lead times for the notes of this class, in minutes
  /// before the event (for example [10080, 1440, 0]). Null: inherit.
  final List<int>? leadMinutes;

  /// Type new notes of this class start with (see note_kinds.dart). Null: note.
  final String? defaultKind;

  bool get isRoot => parentIds.isEmpty;
}

class Note {
  const Note({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    required this.classIds,
    this.primaryClassId,
    this.eventAt,
    this.repeat = 'none',
    this.leadMinutes,
    this.keywords = '',
    this.kind = 'note',
    this.status = 'open',
    this.doneAt,
    this.fields = const {},
    this.archived = false,
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Date of the event for date-like notes (a birthday, a deadline).
  final DateTime? eventAt;

  /// How the event repeats: none, daily, weekly, monthly or yearly.
  final String repeat;

  /// Own reminder lead times in minutes; null means: use the class defaults.
  final List<int>? leadMinutes;

  /// The type of the note (see note_kinds.dart).
  final String kind;

  /// open, in_progress, waiting, done or cancelled.
  final String status;
  final DateTime? doneAt;

  /// Values of the type's extra fields, by field key.
  final Map<String, Object?> fields;

  /// Finished notes leave the map and go to the archive.
  final bool archived;

  /// Extra words to find the note by (aliases the user adds by hand).
  final String keywords;

  /// The class where the note "lives" in the galaxy.
  final String? primaryClassId;

  /// All classes of the note, including the primary one.
  final List<String> classIds;
}

/// A raw row of the links table (for the graph, which needs all of them).
class RawLink {
  const RawLink(this.from, this.to, this.kind);
  final String from;
  final String to;
  final String kind;
}

/// A link from or to a note. [outgoing] is true when the note we asked about
/// links to [other], false for a backlink.
class NoteLink {
  const NoteLink(this.other, this.kind, this.outgoing);
  final Note other;
  final String kind;
  final bool outgoing;
}

/// A recent or saved local search.
class SearchRecord {
  const SearchRecord({
    required this.query,
    required this.isSaved,
    required this.lastUsed,
  });

  final String query;
  final bool isSaved;
  final DateTime lastUsed;
}

/// One thing an external AI did, with the state of the note before (to undo).
class AiLogEntry {
  const AiLogEntry({
    required this.id,
    required this.at,
    required this.client,
    required this.tool,
    required this.summary,
    this.noteId,
    this.before,
    this.undone = false,
  });
  final int id;
  final DateTime at;
  final String client;
  final String tool;
  final String summary;
  final String? noteId;
  final String? before;
  final bool undone;
}

/// A change an AI asked for and the user has not yet accepted.
class AiProposal {
  const AiProposal({
    required this.id,
    required this.at,
    required this.client,
    required this.tool,
    required this.payload,
    required this.summary,
    required this.status,
  });
  final int id;
  final DateTime at;
  final String client;
  final String tool;
  final String payload; // JSON of the tool arguments
  final String summary;
  final String status; // pending, accepted, rejected
}
