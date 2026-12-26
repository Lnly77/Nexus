import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../domain/diagram_data.dart';
import '../domain/note_kinds.dart';
import 'charts.dart';
import 'format.dart';
import 'note_editor.dart';
import 'note_kind_icons.dart';
import 'theme.dart';

/// All notes of a class in two views: a list and diagrams. The switch at the
/// top flips between them.
class ClassDataPage extends StatefulWidget {
  const ClassDataPage({super.key, required this.repo, required this.classId});

  final Repository repo;
  final String classId;

  @override
  State<ClassDataPage> createState() => _ClassDataPageState();
}

class _ClassDataPageState extends State<ClassDataPage> {
  late List<Note> _notes;
  late Map<String, List<DateTime>> _done;
  late Map<String, String> _names;
  bool _diagrams = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _names = {for (final c in widget.repo.classes()) c.id: c.name};
    _notes = widget.repo.notesInClass(widget.classId);
    _done = widget.repo.completionTimes(_notes.map((n) => n.id));
  }

  String _line(Note n) {
    final k = NoteKinds.byId(n.kind);
    final parts = <String>[k.name];
    if (k.hasStatus) parts.add(NoteStatus.label(n.status));
    if (n.eventAt != null) parts.add(fmtDateTime(n.eventAt!));
    for (final f in k.fields.take(2)) {
      final v = n.fields[f.key];
      if (v != null && v != '')
        parts.add(f.type == FieldType.rating ? '★$v' : '$v');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final name = _names[widget.classId] ?? 'Класс';
    final specs = DiagramBuilder.build(_notes, _done, DateTime.now(),
        classOf: (id) => _names[id] ?? id);
    return Scaffold(
      appBar: AppBar(
        leading: _selected.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(_selected.clear)),
        title: AnimatedSwitcher(
          duration: Motion.fast,
          child: Text(_selected.isEmpty ? name : 'Выбрано: ${_selected.length}',
              key: ValueKey(_selected.isEmpty)),
        ),
        actions: _selected.isEmpty ? null : _batchActions(),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: _ViewToggle(
                diagrams: _diagrams,
                onChanged: (v) => setState(() => _diagrams = v)),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.base,
              switchInCurve: Motion.out,
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                    position:
                        Tween(begin: const Offset(0, .02), end: Offset.zero)
                            .animate(a),
                    child: c),
              ),
              child: _diagrams ? _diagramView(specs) : _listView(),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _batchActions() => [
        PopupMenuButton<String>(
          tooltip: 'Статус',
          icon: const Icon(Icons.flag_outlined),
          onSelected: (s) => _batch(status: s),
          itemBuilder: (_) => [
            for (final s in NoteStatus.all)
              PopupMenuItem(value: s, child: Text(NoteStatus.label(s)))
          ],
        ),
        IconButton(
            tooltip: 'В другой класс',
            icon: const Icon(Icons.drive_file_move_outlined),
            onPressed: _moveSelected),
        IconButton(
            tooltip: 'В архив',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _batch(archived: true)),
        IconButton(
            tooltip: 'Удалить',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _deleteSelected),
        const SizedBox(width: 6),
      ];

  void _toast(String t) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(t)));

  void _batch({String? status, bool? archived, String? classId}) {
    final skipped = widget.repo.changeNotes(_selected,
        status: status, archived: archived, primaryClassId: classId);
    if (skipped > 0) _toast('Пропущено защищённых: $skipped');
    setState(() {
      _selected.clear();
      _load();
    });
  }

  Future<void> _moveSelected() async {
    final classes = widget.repo.classes();
    final target = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.all(18),
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppColors.line, width: .8),
        ),
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Перенести в класс',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in classes)
                AppChip(label: c.name, onTap: () => Navigator.pop(ctx, c.id))
            ]),
          ]),
        ),
      ),
    );
    if (target != null) _batch(classId: target);
  }

  Future<void> _deleteSelected() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить заметок: ${_selected.length}?'),
        content: const Text(
            'Это нельзя отменить. Если нужно просто убрать с карты, используй архив.'),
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
    widget.repo.deleteNotes(_selected);
    setState(() {
      _selected.clear();
      _load();
    });
  }

  Widget _diagramView(List<DiagramSpec> specs) {
    return ListView(
      key: const ValueKey('diagrams'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      children: [
        if (specs.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(
                child: Text(
                    'Пока нечего показывать.\nДобавь заметки в этот класс.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textDim, height: 1.5))),
          ),
        for (var i = 0; i < specs.length; i++)
          Reveal(
              delay: Duration(milliseconds: 70 * i),
              dy: 12,
              child: DiagramCard(specs[i])),
      ],
    );
  }

  Widget _listView() {
    final notes = [..._notes]..sort((a, b) {
        final fa = NoteStatus.isFinished(a.status) ? 1 : 0,
            fb = NoteStatus.isFinished(b.status) ? 1 : 0;
        if (fa != fb) return fa.compareTo(fb);
        return (a.eventAt ?? a.updatedAt).compareTo(b.eventAt ?? b.updatedAt);
      });
    return ListView(
      key: const ValueKey('list'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      children: [
        if (notes.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(
                child: Text('В этом классе пока нет заметок.',
                    style: TextStyle(color: AppColors.textDim))),
          ),
        for (var i = 0; i < notes.length; i++)
          Reveal(
            delay: Duration(milliseconds: 25 * (i < 12 ? i : 12)),
            dy: 8,
            child: _row(notes[i]),
          ),
      ],
    );
  }

  Widget _row(Note n) {
    final k = NoteKinds.byId(n.kind);
    final finished = NoteStatus.isFinished(n.status);
    final picked = _selected.contains(n.id);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () =>
          setState(() => picked ? _selected.remove(n.id) : _selected.add(n.id)),
      child: Pressable(
        scale: .98,
        onTap: () async {
          if (_selected.isNotEmpty) {
            setState(
                () => picked ? _selected.remove(n.id) : _selected.add(n.id));
            return;
          }
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => NoteEditorPage(repo: widget.repo, note: n)));
          if (mounted) setState(_load);
        },
        child: AnimatedOpacity(
          duration: Motion.base,
          opacity: finished ? .5 : 1,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            decoration: BoxDecoration(
              color: picked ? const Color(0x24FFFFFF) : const Color(0x0DFFFFFF),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: picked ? AppColors.accent : AppColors.line,
                  width: picked ? 1.2 : .8),
            ),
            child: Row(children: [
              AnimatedSwitcher(
                duration: Motion.fast,
                child: picked
                    ? const Icon(Icons.check_circle_rounded,
                        key: ValueKey('on'), size: 20, color: AppColors.accent)
                    : Icon(NoteKindIcons.of(n.kind),
                        key: const ValueKey('kind'),
                        size: 20,
                        color: AppColors.textDim),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(n.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              decoration: finished
                                  ? TextDecoration.lineThrough
                                  : null)),
                      const SizedBox(height: 2),
                      Text(_line(n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5, color: AppColors.textDim)),
                    ]),
              ),
              if (k.hasStatus)
                IconButton(
                  tooltip: finished ? 'Вернуть в работу' : 'Выполнено',
                  icon: AnimatedSwitcher(
                    duration: Motion.fast,
                    child: Icon(
                        finished
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        key: ValueKey(finished),
                        color:
                            finished ? AppColors.accent : AppColors.textFaint),
                  ),
                  onPressed: () {
                    finished
                        ? widget.repo.reopenNote(n.id)
                        : widget.repo.completeNote(n.id);
                    setState(_load);
                  },
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Two-segment switch: list or diagrams. The pill slides under the label.
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.diagrams, required this.onChanged});
  final bool diagrams;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(String label, IconData icon, bool value) => Expanded(
          child: Pressable(
            scale: .97,
            onTap: () => onChanged(value),
            child: SizedBox(
              height: 40,
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon,
                    size: 17,
                    color: diagrams == value
                        ? AppColors.space
                        : AppColors.textDim),
                const SizedBox(width: 7),
                AnimatedDefaultTextStyle(
                  duration: Motion.fast,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: diagrams == value
                          ? AppColors.space
                          : AppColors.textDim),
                  child: Text(label),
                ),
              ]),
            ),
          ),
        );
    return Container(
      height: 44,
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(
        color: const Color(0x0FFFFFFF),
        shape: const StadiumBorder(
            side: BorderSide(color: AppColors.line, width: .8)),
      ),
      child: Stack(children: [
        AnimatedAlign(
          duration: Motion.base,
          curve: Motion.out,
          alignment: diagrams ? Alignment.centerRight : Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: .5,
            child: Container(
                decoration: const ShapeDecoration(
                    color: AppColors.accent, shape: StadiumBorder())),
          ),
        ),
        Row(children: [
          seg('Список', Icons.view_list_rounded, false),
          seg('Диаграммы', Icons.insights_rounded, true)
        ]),
      ]),
    );
  }
}
