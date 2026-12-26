import 'package:flutter/material.dart';

import '../data/repository.dart';
import '../domain/note_kinds.dart';
import '../domain/reminder_planner.dart';
import '../services/reminder_service.dart';
import 'format.dart';
import 'note_editor.dart';
import 'note_kind_icons.dart';
import 'theme.dart';

/// "Today and soon": overdue tasks, then the next occurrence of every dated note.
class UpcomingPage extends StatefulWidget {
  const UpcomingPage({super.key, required this.repo});

  final Repository repo;

  @override
  State<UpcomingPage> createState() => _UpcomingPageState();
}

class _UpcomingPageState extends State<UpcomingPage> {
  late List<UpcomingEvent> _events;
  late List<UpcomingEvent> _overdue;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final notes = widget.repo.datedNotes();
    final now = DateTime.now();
    _events = ReminderPlanner.upcoming(notes, now, days: 120);
    _overdue = ReminderPlanner.overdue(notes, now);
  }

  void _changed() {
    setState(_load);
    ReminderService.instance.sync(widget.repo);
  }

  static const _repeatLabel = {
    'daily': 'каждый день',
    'weekly': 'каждую неделю',
    'monthly': 'каждый месяц',
    'yearly': 'каждый год',
  };

  String _group(DateTime at) {
    final now = DateTime.now();
    final diff = DateTime(at.year, at.month, at.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    if (diff <= 0) return 'СЕГОДНЯ';
    if (diff == 1) return 'ЗАВТРА';
    if (diff < 7) return 'НА ЭТОЙ НЕДЕЛЕ';
    if (diff < 31) return 'В ЭТОМ МЕСЯЦЕ';
    return 'ПОЗЖЕ';
  }

  Widget _caption(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Text(t,
            style: AppText.mono(size: 11, ls: 1.2, color: AppColors.textFaint)),
      );

  Widget _card(UpcomingEvent e, int i, {bool overdue = false}) {
    final note = e.note;
    final k = NoteKinds.byId(note.kind);
    final finishable =
        k.hasStatus || note.repeat != 'none' || note.kind == 'habit';
    return Reveal(
      key: ValueKey('${note.id}|${e.at.millisecondsSinceEpoch}'),
      delay: Duration(milliseconds: 30 * (i < 10 ? i : 10)),
      dy: 8,
      child: Pressable(
        scale: .98,
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => NoteEditorPage(repo: widget.repo, note: note)));
          if (mounted) _changed();
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
          decoration: BoxDecoration(
            color: const Color(0x0DFFFFFF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color:
                    overdue ? AppColors.danger.withAlpha(120) : AppColors.line,
                width: .8),
          ),
          child: Row(children: [
            Icon(NoteKindIcons.of(note.kind),
                size: 20,
                color: overdue ? AppColors.danger : AppColors.textDim),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(note.title,
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(
                      '${fmtDateTime(e.at)}${overdue ? ' · ${relativeDay(e.at)}' : ''}${note.repeat == 'none' ? '' : ' · ${_repeatLabel[note.repeat] ?? ''}'}',
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              overdue ? AppColors.danger : AppColors.textDim),
                    ),
                  ]),
            ),
            if (overdue)
              IconButton(
                tooltip: 'Перенести на завтра',
                icon: const Icon(Icons.schedule_send_outlined,
                    color: AppColors.textDim),
                onPressed: () {
                  final n = DateTime.now();
                  widget.repo.snoozeNote(
                      note.id,
                      DateTime(
                          n.year, n.month, n.day + 1, e.at.hour, e.at.minute));
                  _changed();
                },
              ),
            if (finishable)
              IconButton(
                tooltip: 'Выполнено',
                icon: const Icon(Icons.check_circle_outline_rounded,
                    color: AppColors.textDim),
                onPressed: () {
                  widget.repo.completeNote(note.id);
                  _changed();
                },
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    var i = 0;
    if (_overdue.isNotEmpty) {
      children.add(_caption('ПРОСРОЧЕНО · ${_overdue.length}'));
      for (final e in _overdue) {
        children.add(_card(e, i++, overdue: true));
      }
    }
    String? last;
    for (final e in _events) {
      final g = _group(e.at);
      if (g != last) {
        children.add(_caption(g));
        last = g;
      }
      children.add(_card(e, i++));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Скоро')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          if (!ReminderService.instance.supported)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'На этой платформе уведомления по расписанию недоступны, поэтому смотри этот список.',
                style: TextStyle(
                    fontSize: 13, color: AppColors.textDim, height: 1.4),
              ),
            ),
          if (_events.isEmpty && _overdue.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Center(
                child: Text('Событий с датой пока нет.\nДобавь дату в заметке.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textDim, height: 1.5)),
              ),
            ),
          ...children,
        ],
      ),
    );
  }
}
