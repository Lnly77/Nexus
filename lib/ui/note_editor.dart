import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import 'theme.dart';

class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({super.key, required this.repo, this.note, this.initialClassId});

  final Repository repo;
  final Note? note;

  /// Class preselected for a new note (when it is created from a class).
  final String? initialClassId;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  late final List<NoteClass> _classes;
  String? _primaryId;
  final Set<String> _extraIds = {};

  @override
  void initState() {
    super.initState();
    final note = widget.note;
    _title = TextEditingController(text: note?.title ?? '');
    _body = TextEditingController(text: note?.body ?? '');
    _classes = widget.repo.classes();
    _primaryId = widget.initialClassId;
    if (note != null) {
      _primaryId = note.primaryClassId;
      _extraIds.addAll(note.classIds.where((id) => id != note.primaryClassId));
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    final primary = _primaryId;
    if (title.isEmpty || primary == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нужны название и основной класс')),
      );
      return;
    }
    widget.repo.saveNote(
      id: widget.note?.id,
      title: title,
      body: _body.text,
      primaryClassId: primary,
      extraClassIds: _extraIds.toList(),
      eventAt: widget.note?.eventAt,
    );
    Navigator.of(context).pop();
  }

  void _delete() {
    final note = widget.note;
    if (note == null) return;
    widget.repo.deleteNote(note.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.note == null ? 'Новая заметка' : 'Заметка'),
        actions: [
          if (widget.note != null)
            IconButton(
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
          IconButton(
            tooltip: 'Сохранить',
            icon: const Icon(Icons.check),
            onPressed: _save,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Название'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _body,
            minLines: 5,
            maxLines: null,
            decoration: const InputDecoration(
              labelText: 'Текст',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 24),
          Text('ОСНОВНОЙ КЛАСС', style: AppText.mono(size: 11, ls: 1.2)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final c in _classes)
                ChoiceChip(
                  label: Text(c.name),
                  selected: _primaryId == c.id,
                  onSelected: (_) => setState(() {
                    _primaryId = c.id;
                    _extraIds.remove(c.id);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text('ЕЩЁ ОТНОСИТСЯ К', style: AppText.mono(size: 11, ls: 1.2)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final c in _classes)
                if (c.id != _primaryId)
                  FilterChip(
                    showCheckmark: false,
                    label: Text(c.name),
                    selected: _extraIds.contains(c.id),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _extraIds.add(c.id);
                      } else {
                        _extraIds.remove(c.id);
                      }
                    }),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
