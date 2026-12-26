import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import 'note_editor.dart';
import 'theme.dart';

/// Temporary list view. The galaxy view will replace it as the main screen,
/// this list stays as the accessible fallback and the search results view.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.repo});

  final Repository repo;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _listKey = GlobalKey<AnimatedListState>();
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
    final classes = {for (final c in widget.repo.classes()) c.id: c};
    final nextNotes = widget.repo.smartSearch(_searchCtrl.text).notes;
    final list = _listKey.currentState;
    if (list == null) {
      setState(() {
        _classes = classes;
        _notes = [...nextNotes];
      });
      return;
    }

    final nextIds = nextNotes.map((note) => note.id).toSet();
    for (var i = _notes.length - 1; i >= 0; i--) {
      if (nextIds.contains(_notes[i].id)) continue;
      final removed = _notes.removeAt(i);
      list.removeItem(
        i,
        (_, animation) => _animatedTile(removed, animation),
        duration: Motion.base,
      );
    }

    for (var i = 0; i < nextNotes.length; i++) {
      final next = nextNotes[i];
      if (i < _notes.length && _notes[i].id == next.id) {
        _notes[i] = next;
        continue;
      }

      final movedIndex = _notes.indexWhere((note) => note.id == next.id);
      if (movedIndex >= 0) {
        final moved = _notes.removeAt(movedIndex);
        list.removeItem(
          movedIndex,
          (_, animation) => _animatedTile(moved, animation),
          duration: Motion.base,
        );
        _notes.insert(i, next);
        list.insertItem(i, duration: Motion.base);
      } else {
        _notes.insert(i, next);
        list.insertItem(i, duration: Motion.base);
      }
    }

    setState(() => _classes = classes);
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
            child: Stack(
              children: [
                AnimatedList(
                  key: _listKey,
                  initialItemCount: _notes.length,
                  itemBuilder: (_, index, animation) =>
                      _animatedTile(_notes[index], animation),
                ),
                if (_notes.isEmpty)
                  const Center(child: Text('Ничего не найдено')),
              ],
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

  Widget _animatedTile(Note note, Animation<double> animation) =>
      SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: FadeTransition(
          opacity: animation,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [_noteTile(note), const Divider(height: 1)],
          ),
        ),
      );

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
