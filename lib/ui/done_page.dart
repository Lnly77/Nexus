import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../domain/note_kinds.dart';
import 'format.dart';
import 'note_kind_icons.dart';
import 'theme.dart';

/// What is done: recent finished notes and the archive, with a way back.
class DonePage extends StatefulWidget {
  const DonePage({super.key, required this.repo});
  final Repository repo;

  @override
  State<DonePage> createState() => _DonePageState();
}

class _DonePageState extends State<DonePage> {
  late List<Note> _recent;
  late List<Note> _archive;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _recent = widget.repo
        .allNotes()
        .where((n) => n.status == NoteStatus.done)
        .toList()
      ..sort((a, b) =>
          (b.doneAt ?? b.updatedAt).compareTo(a.doneAt ?? a.updatedAt));
    _archive = widget.repo.archivedNotes();
  }

  Widget _row(Note n,
      {required String actionLabel, required VoidCallback action}) {
    final when = n.doneAt ?? n.eventAt ?? n.updatedAt;
    return GlassSurface(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      radius: 18,
      child: Row(children: [
        Icon(NoteKindIcons.of(n.kind), size: 19, color: AppColors.textDim),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(n.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            Text('${fmtDay(when)} · ${relativeDay(when)}',
                style:
                    const TextStyle(fontSize: 12.5, color: AppColors.textDim)),
          ]),
        ),
        AppButton(
            label: actionLabel, style: AppButtonStyle.ghost, onTap: action),
      ]),
    );
  }

  Widget _caption(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Text(t,
            style: AppText.mono(size: 11, ls: 1.2, color: AppColors.textFaint)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сделано и архив')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          Row(children: [
            Expanded(
              child: Text(
                'Выполненное через 7 дней уходит в архив само. Прошедшие разовые события через 30 дней. Ничего не удаляется.',
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.textDim, height: 1.4),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          if (_recent.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: AppButton(
                label: 'Убрать сделанное в архив сейчас',
                icon: Icons.inventory_2_outlined,
                onTap: () {
                  widget.repo
                      .archiveFinished(doneAfterDays: 0, pastEventDays: 30);
                  setState(_load);
                },
              ),
            ),
          _caption('СДЕЛАНО · ${_recent.length}'),
          if (_recent.isEmpty)
            const Text('Пока ничего.',
                style: TextStyle(color: AppColors.textDim)),
          for (var i = 0; i < _recent.length; i++)
            Reveal(
              delay: Duration(milliseconds: 25 * (i < 10 ? i : 10)),
              dy: 8,
              child: _row(_recent[i], actionLabel: 'Вернуть', action: () {
                widget.repo.reopenNote(_recent[i].id);
                setState(_load);
              }),
            ),
          _caption('АРХИВ · ${_archive.length}'),
          if (_archive.isEmpty)
            const Text('Архив пуст.',
                style: TextStyle(color: AppColors.textDim)),
          for (var i = 0; i < _archive.length; i++)
            Reveal(
              delay: Duration(milliseconds: 25 * (i < 10 ? i : 10)),
              dy: 8,
              child: _row(_archive[i], actionLabel: 'Достать', action: () {
                widget.repo.reopenNote(_archive[i].id);
                setState(_load);
              }),
            ),
        ],
      ),
    );
  }
}
