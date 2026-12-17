import 'package:flutter/material.dart';

/// An icon for every note type (the catalog itself is in the domain layer).
class NoteKindIcons {
  static const _icons = <String, IconData>{
    'event': Icons.event_outlined,
    'task': Icons.check_circle_outline_rounded,
    'meeting': Icons.groups_outlined,
    'habit': Icons.repeat_rounded,
    'goal': Icons.flag_outlined,
    'project': Icons.folder_open_outlined,
    'schedule': Icons.schedule_outlined,
    'journal': Icons.edit_note_rounded,
    'note': Icons.notes_rounded,
    'idea': Icons.lightbulb_outline_rounded,
    'question': Icons.help_outline_rounded,
    'decision': Icons.alt_route_rounded,
    'definition': Icons.abc_rounded,
    'quote': Icons.format_quote_rounded,
    'draft': Icons.edit_outlined,
    'reference': Icons.info_outline_rounded,
    'person': Icons.person_outline_rounded,
    'organization': Icons.apartment_outlined,
    'place': Icons.place_outlined,
    'conversation': Icons.forum_outlined,
    'gift': Icons.card_giftcard_outlined,
    'link': Icons.link_rounded,
    'document': Icons.description_outlined,
    'book': Icons.auto_stories_outlined,
    'movie': Icons.movie_outlined,
    'course': Icons.school_outlined,
    'snippet': Icons.code_rounded,
    'list': Icons.checklist_rounded,
    'recipe': Icons.restaurant_outlined,
    'access': Icons.key_outlined,
    'trip': Icons.luggage_outlined,
    'expense': Icons.payments_outlined,
    'health': Icons.monitor_heart_outlined,
    'flashcard': Icons.style_outlined,
  };

  static IconData of(String kindId) => _icons[kindId] ?? Icons.notes_rounded;
}
