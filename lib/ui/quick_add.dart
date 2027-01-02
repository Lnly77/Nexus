import 'dart:async';

import 'package:flutter/material.dart';

import '../data/repository.dart';
import '../domain/note_kinds.dart';
import '../domain/smart_add.dart';
import '../services/reminder_service.dart';
import '../services/semantic_search.dart';
import '../services/vault.dart';
import 'create_subclass_dialog.dart';
import 'format.dart';
import 'note_editor.dart';
import 'note_kind_icons.dart';
import 'theme.dart';

/// Quick capture: one line, the system picks the type, class and date. Returns
/// a draft when the user asks for more details, otherwise null (saved or closed).
Future<NoteDraft?> showQuickAdd(BuildContext context, Repository repo) {
  return showModalBottomSheet<NoteDraft>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _QuickAdd(repo: repo),
  );
}

class _QuickAdd extends StatefulWidget {
  const _QuickAdd({required this.repo});
  final Repository repo;

  @override
  State<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<_QuickAdd> {
  final _ctrl = TextEditingController();
  late SmartIndex _index;
  late final Map<String, String> _names;
  SmartSuggestion? _s;
  final _semantic = SemanticSearchService.instance;
  String? _chosen;
  Timer? _debounce;
  int _semanticGeneration = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final classes = widget.repo.classes();
    _names = {for (final c in classes) c.id: c.name};
    _index = SmartIndex(classes, widget.repo.allNotes());
    _ctrl.addListener(() {
      final generation = ++_semanticGeneration;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        final t = _ctrl.text.trim();
        final suggestion = t.isEmpty
            ? null
            : SmartAdd.analyze(t, _index, DateTime.now());
        setState(() {
          _chosen = null;
          _s = suggestion;
        });
        if (suggestion != null && _semantic.isReady) {
          unawaited(_augmentSemantic(t, generation));
        }
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _semanticGeneration++;
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _augmentSemantic(String text, int generation) async {
    try {
      final hits = await _semantic.search(
        text,
        widget.repo.unprotectedNotes(),
        widget.repo,
      );
      if (!mounted ||
          generation != _semanticGeneration ||
          text != _ctrl.text.trim() ||
          _s == null)
        return;
      final duplicates = [
        for (final hit in hits)
          if (hit.score >= .82) hit.note,
      ];
      final duplicateIds = {
        ..._s!.duplicateNotes.map((note) => note.id),
        ...duplicates.map((note) => note.id),
      };
      final related = [
        for (final hit in hits)
          if (hit.score >= .48 && !duplicateIds.contains(hit.note.id)) hit.note,
      ];
      setState(() {
        _s = _s!.copyWith(
          duplicateNotes: [..._s!.duplicateNotes, ...duplicates],
          relatedNotes: [..._s!.relatedNotes, ...related],
        );
      });
    } on Object catch (error) {
      if (!mounted || generation != _semanticGeneration) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Не удалось получить похожие заметки: $error'),
          ),
        );
    }
  }

  SmartSuggestion? _now() {
    final t = _ctrl.text.trim();
    return t.isEmpty ? null : SmartAdd.analyze(t, _index, DateTime.now());
  }

  Future<void> _createSubclass() async {
    final suggestion = _now();
    final parentId = suggestion?.subclassParentId;
    if (suggestion == null || parentId == null) return;
    final parent = widget.repo.classes().firstWhere((c) => c.id == parentId);
    final name = await askSubclassName(
      context,
      parentName: parent.name,
      suggestedName: suggestion.title,
    );
    if (name == null || !mounted) return;
    final id = widget.repo.createClass(name, [parentId]);
    final classes = widget.repo.classes();
    setState(() {
      _names[id] = name;
      _chosen = id;
      _index = SmartIndex(classes, widget.repo.allNotes());
      _s = SmartAdd.analyze(_ctrl.text, _index, DateTime.now());
    });
  }

  Future<void> _save() async {
    final s = _now();
    if (s == null || _saving) return;
    setState(() => _saving = true);
    final classId =
        _chosen ?? s.bestClass?.classId ?? widget.repo.inboxClassId();
    final protected = widget.repo.requiresEncryption([classId]);
    var body = s.body;
    if (body.isNotEmpty && protected) body = await Vault.instance.encrypt(body);
    widget.repo.saveNote(
      title: s.title.isEmpty ? _ctrl.text.trim().split('\n').first : s.title,
      body: body,
      primaryClassId: classId,
      kind: s.kindId,
      eventAt: s.eventAt,
      repeat: s.repeat,
      fields: protected
          ? const {}
          : {
              if (s.person != null) 'person': s.person,
              if (s.place != null) 'place': s.place,
              if (s.links.isNotEmpty) 'url': s.links.first,
            },
    );
    if (s.eventAt != null)
      unawaited(ReminderService.instance.requestPermission());
    if (mounted) Navigator.pop(context);
  }

  void _more() {
    final s = _now();
    final classId = _chosen ?? s?.bestClass?.classId;
    final protected =
        classId != null && widget.repo.requiresEncryption([classId]);
    Navigator.pop(
      context,
      s == null
          ? const NoteDraft()
          : NoteDraft(
              title: s.title,
              body: s.body,
              kindId: s.kindId,
              classId: classId,
              eventAt: s.eventAt,
              repeat: s.repeat,
              fields: protected
                  ? const {}
                  : {
                      if (s.person != null) 'person': s.person,
                      if (s.place != null) 'place': s.place,
                      if (s.links.isNotEmpty) 'url': s.links.first,
                    },
            ),
    );
  }

  void _openExisting(String noteId) {
    Navigator.pop(context, NoteDraft(openNoteId: noteId));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final classId = _chosen ?? s?.bestClass?.classId;
    final kind = s == null ? null : NoteKinds.byId(s.kindId);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: GlassSurface(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        radius: 26,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'БЫСТРАЯ ЗАМЕТКА',
              style: AppText.mono(
                size: 10.5,
                ls: 1.2,
                color: AppColors.textFaint,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _ctrl,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Например: позвонить маме завтра в 9',
              ),
            ),
            AnimatedSize(
              duration: Motion.base,
              curve: Motion.out,
              alignment: Alignment.topLeft,
              child: s == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _pill(NoteKindIcons.of(kind!.id), kind.name, true),
                          if (s.eventAt != null)
                            _pill(
                              Icons.event_outlined,
                              fmtDateTime(s.eventAt!) +
                                  (s.repeat == 'none' ? '' : ' · повтор'),
                              true,
                            ),
                          if (s.person != null)
                            _pill(
                              Icons.person_outline_rounded,
                              s.person!,
                              true,
                            ),
                          if (s.place != null)
                            _pill(Icons.place_outlined, s.place!, true),
                          if (s.links.isNotEmpty)
                            _pill(Icons.link_rounded, 'Ссылка', true),
                          for (final g in s.classes)
                            ChoiceChip(
                              label: Text(_names[g.classId] ?? ''),
                              selected: classId == g.classId,
                              onSelected: (_) =>
                                  setState(() => _chosen = g.classId),
                            ),
                          if (_chosen != null &&
                              !s.classes.any((g) => g.classId == _chosen))
                            ChoiceChip(
                              label: Text(_names[_chosen] ?? 'Новый подкласс'),
                              selected: true,
                              onSelected: null,
                            ),
                          if (s.classes.isEmpty)
                            _pill(Icons.inbox_outlined, 'Входящие', true),
                          if (s.subclassParentId != null)
                            AppButton(
                              label: 'Создать подкласс',
                              icon: Icons.create_new_folder_outlined,
                              onTap: _createSubclass,
                            ),
                          for (final note in s.duplicateNotes.take(2))
                            AppChip(
                              label: 'Дубликат? ${note.title}',
                              onTap: () => _openExisting(note.id),
                            ),
                          for (final note in s.relatedNotes.take(2))
                            AppChip(
                              label: 'Похоже: ${note.title}',
                              dim: true,
                              onTap: () => _openExisting(note.id),
                            ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                AppButton(
                  label: 'Подробнее',
                  style: AppButtonStyle.ghost,
                  onTap: _more,
                ),
                const Spacer(),
                AppButton(
                  label: 'Сохранить',
                  icon: Icons.check_rounded,
                  style: AppButtonStyle.filled,
                  onTap: s == null || _saving ? null : _save,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String label, bool on) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: ShapeDecoration(
      color: const Color(0x14FFFFFF),
      shape: const StadiumBorder(
        side: BorderSide(color: AppColors.line, width: .8),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.textDim),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );
}
