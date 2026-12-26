import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../domain/note_kinds.dart';
import '../services/vault.dart';
import 'class_data_page.dart';
import 'note_kind_icons.dart';
import 'theme.dart';

/// Manage the class graph: rename, move, protect, reminder defaults, delete.
class ClassesPage extends StatefulWidget {
  const ClassesPage({super.key, required this.repo});

  final Repository repo;

  @override
  State<ClassesPage> createState() => _ClassesPageState();
}

class _ClassesPageState extends State<ClassesPage> {
  late List<NoteClass> _classes;
  final _counts = <String, int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _classes = widget.repo.classes();
    _counts
      ..clear()
      ..addAll(widget.repo.primaryCounts());
  }

  void _refresh() => setState(_load);

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Depth-first rows: roots first, children under their main parent.
  List<(NoteClass, int)> _rows() {
    final byId = {for (final c in _classes) c.id: c};
    final kids = <String, List<NoteClass>>{};
    final roots = <NoteClass>[];
    for (final c in _classes) {
      final p = c.parentIds.isEmpty ? null : byId[c.parentIds.first];
      if (p == null) {
        roots.add(c);
      } else {
        (kids[p.id] ??= []).add(c);
      }
    }
    final out = <(NoteClass, int)>[];
    final seen = <String>{};
    void walk(NoteClass c, int d) {
      if (!seen.add(c.id)) return;
      out.add((c, d));
      for (final k in kids[c.id] ?? const <NoteClass>[]) {
        walk(k, d + 1);
      }
    }

    for (final r in roots) {
      walk(r, 0);
    }
    return out;
  }

  Future<String?> _askName(String title, [String initial = '']) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Название')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Готово')),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final name = await _askName('Новый класс');
    if (name == null || name.isEmpty) return;
    widget.repo.createClass(name, const []);
    _refresh();
  }

  Future<void> _rename(NoteClass c) async {
    final name = await _askName('Переименовать', c.name);
    if (name == null || name.isEmpty) return;
    widget.repo.renameClass(c.id, name);
    _refresh();
  }

  Future<void> _parents(NoteClass c) async {
    final banned = widget.repo.descendantIds(c.id); // would make a cycle
    final chosen = {...c.parentIds};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Входит в'),
          content: SingleChildScrollView(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in _classes)
                  if (!banned.contains(o.id))
                    FilterChip(
                      showCheckmark: false,
                      label: Text(o.name),
                      selected: chosen.contains(o.id),
                      onSelected: (v) =>
                          set(() => v ? chosen.add(o.id) : chosen.remove(o.id)),
                    ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Готово')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    widget.repo.setParents(c.id, chosen.toList());
    _refresh();
  }

  Future<void> _protect(NoteClass c) async {
    final on = !c.encrypted;
    widget.repo.setClassEncrypted(c.id, on);
    final n = on
        ? await Vault.instance.encryptNotesOf(widget.repo, c.id)
        : await Vault.instance.decryptNotesOf(widget.repo, c.id);
    if (n < 0) {
      // Unlock refused: keep the class protected.
      widget.repo.setClassEncrypted(c.id, true);
      _toast('Защиту не снять без отпечатка или PIN');
    } else {
      _toast(on
          ? 'Класс защищён, зашифровано заметок: $n'
          : 'Защита снята, расшифровано заметок: $n');
    }
    _refresh();
  }

  Future<void> _lead(NoteClass c) async {
    const options = {
      10080: 'за неделю',
      1440: 'за день',
      60: 'за час',
      0: 'в момент'
    };
    final chosen = {...?c.leadMinutes};
    var inherit = c.leadMinutes == null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Напоминать по умолчанию'),
          content: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                  label: const Text('как у родителя'),
                  selected: inherit,
                  onSelected: (_) => set(() => inherit = true)),
              for (final e in options.entries)
                FilterChip(
                  showCheckmark: false,
                  label: Text(e.value),
                  selected: !inherit && chosen.contains(e.key),
                  onSelected: (v) => set(() {
                    inherit = false;
                    v ? chosen.add(e.key) : chosen.remove(e.key);
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Готово')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    widget.repo.setClassLeadMinutes(c.id,
        inherit ? null : (chosen.toList()..sort((a, b) => b.compareTo(a))));
    _refresh();
  }

  Future<void> _defaultKind(NoteClass c) async {
    String? chosen = c.defaultKind;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Тип заметок по умолчанию'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                      label: const Text('как обычно'),
                      selected: chosen == null,
                      onSelected: (_) => set(() => chosen = null)),
                  for (final k in NoteKinds.all)
                    ChoiceChip(
                      avatar: Icon(NoteKindIcons.of(k.id), size: 16),
                      label: Text(k.name),
                      selected: chosen == k.id,
                      onSelected: (_) => set(() => chosen = k.id),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Готово')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    widget.repo.setClassDefaultKind(c.id, chosen);
    _refresh();
  }

  Future<void> _delete(NoteClass c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить «${c.name}»?'),
        content: const Text(
          'Подклассы поднимутся на уровень выше. Заметки этого класса перейдут в родительский класс, '
          'а если родителя нет, останутся без класса рядом с ядром.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    widget.repo.deleteClass(c.id);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Классы'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: AppButton(
                label: 'Новый', icon: Icons.add_rounded, onTap: _create),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 40),
        children: [
          for (var i = 0; i < rows.length; i++)
            Reveal(
              delay: Duration(milliseconds: 25 * (i < 12 ? i : 12)),
              dy: 8,
              child: _row(rows[i].$1, rows[i].$2),
            ),
        ],
      ),
    );
  }

  Widget _row(NoteClass c, int depth) {
    final extra = c.parentIds.length > 1
        ? ' · ещё в: ${c.parentIds.skip(1).map((p) => _classes.where((x) => x.id == p).firstOrNull?.name ?? '').join(', ')}'
        : '';
    return Container(
      margin: EdgeInsets.only(left: depth * 18.0, bottom: 8),
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: BoxDecoration(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line, width: .8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                          child: Text(c.name,
                              style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600))),
                      if (c.encrypted) ...const [
                        SizedBox(width: 8),
                        Icon(Icons.lock_outline_rounded,
                            size: 14, color: AppColors.textDim),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                      'заметок: ${_counts[c.id] ?? 0}${c.defaultKind == null ? '' : ' · тип: ${NoteKinds.byId(c.defaultKind!).name}'}$extra',
                      style: const TextStyle(
                          fontSize: 12.5, color: AppColors.textDim)),
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            icon:
                const Icon(Icons.more_horiz_rounded, color: AppColors.textDim),
            onSelected: (v) {
              switch (v) {
                case 'rename':
                  _rename(c);
                case 'parents':
                  _parents(c);
                case 'protect':
                  _protect(c);
                case 'lead':
                  _lead(c);
                case 'kind':
                  _defaultKind(c);
                case 'data':
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(
                          builder: (_) =>
                              ClassDataPage(repo: widget.repo, classId: c.id)))
                      .then((_) => _refresh());
                case 'delete':
                  _delete(c);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                  value: 'rename', child: Text('Переименовать')),
              const PopupMenuItem(
                  value: 'parents', child: Text('Куда входит…')),
              PopupMenuItem(
                  value: 'protect',
                  child: Text(
                      c.encrypted ? 'Снять защиту' : 'Защитить (шифрование)')),
              const PopupMenuItem(
                  value: 'lead', child: Text('Напоминания по умолчанию…')),
              const PopupMenuItem(
                  value: 'kind', child: Text('Тип заметок по умолчанию…')),
              const PopupMenuItem(
                  value: 'data', child: Text('Список и диаграммы')),
              const PopupMenuItem(value: 'delete', child: Text('Удалить')),
            ],
          ),
        ],
      ),
    );
  }
}
