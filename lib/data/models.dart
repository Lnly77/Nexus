/// A node of the class graph. Can have several parents.
class NoteClass {
  const NoteClass({
    required this.id,
    required this.name,
    required this.color,
    required this.encrypted,
    required this.parentIds,
  });

  final String id;
  final String name;

  /// ARGB color, used for the class star in the galaxy view.
  final int color;

  /// Notes of this class (and of all its subclasses) must be stored encrypted.
  /// The flag is stored now; encryption itself is not implemented yet.
  final bool encrypted;

  final List<String> parentIds;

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
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Date of the event for date-like notes (a birthday, a deadline).
  final DateTime? eventAt;

  /// The class where the note "lives" in the galaxy.
  final String? primaryClassId;

  /// All classes of the note, including the primary one.
  final List<String> classIds;
}
