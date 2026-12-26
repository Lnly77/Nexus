import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import 'note_editor.dart';

/// Temporary list view. The galaxy view will replace it as the main screen,
/// this list stays as the accessible fallback and the search results view.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.repo});

  final Repository repo;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _searchCtrl = TextEditingController();
  List<Note> _notes = const [];
  Map<String, NoteClass> _classes = const {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _classes = {for (final c in widget.repo.classes()) c.id: c};
      _notes = widget.repo.smartSearch(_searchCtrl.text).notes;
    });
  }

  Future<void> _openEditor([Note? note]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteEditorPage(repo: widget.repo, note: note),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _createClass() async {
    final nameCtrl = TextEditingController();
    final parents = <String>{};

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Новый класс'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Название'),
                ),
                const SizedBox(height: 16),
                const Text('Родители (можно несколько)'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final c in _classes.values)
                      FilterChip(
                        label: Text(c.name),
                        selected: parents.contains(c.id),
                        onSelected: (selected) => setLocal(() {
                          if (selected) {
                            parents.add(c.id);
                          } else {
                            parents.remove(c.id);
                          }
                        }),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Создать'),
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    if (confirmed == true && name.isNotEmpty) {
      widget.repo.createClass(name, parents.toList());
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nexus'),
        actions: [
          IconButton(
            tooltip: 'Новый класс',
            icon: const Icon(Icons.account_tree_outlined),
            onPressed: _createClass,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _refresh(),
              decoration: InputDecoration(
                hintText: 'Поиск по заметкам',
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: _notes.isEmpty
                ? const Center(child: Text('Ничего не найдено'))
                : ListView.separated(
                    itemCount: _notes.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => _noteTile(_notes[i]),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _noteTile(Note note) {
    final primary = _classes[note.primaryClassId];
    final names = [
      for (final id in note.classIds)
        if (_classes[id] != null) _classes[id]!.name,
    ];
    return ListTile(
      leading: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color(primary?.color ?? 0xFF9BB7FF),
        ),
      ),
      title: Text(note.title),
      subtitle: Text(names.join(' · ')),
      onTap: () => _openEditor(note),
    );
  }
}
