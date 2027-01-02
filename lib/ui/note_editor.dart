import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../domain/note_kinds.dart';
import '../domain/smart_add.dart';
import '../services/reminder_service.dart';
import '../services/semantic_search.dart';
import '../services/vault.dart';
import 'create_subclass_dialog.dart';
import 'format.dart';
import 'note_kind_icons.dart';
import 'note_icon_hero.dart';
import 'theme.dart';

/// Values for a new note, filled in by quick capture or smart add.
class NoteDraft {
  const NoteDraft({
    this.title = '',
    this.body = '',
    this.kindId,
    this.classId,
    this.eventAt,
    this.repeat = 'none',
    this.fields = const {},
    this.openNoteId,
  });
  final String title;
  final String body;
  final String? kindId;
  final String? classId;
  final DateTime? eventAt;
  final String repeat;
  final Map<String, Object?> fields;
  final String? openNoteId;
}

class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.repo,
    this.note,
    this.initialClassId,
    this.draft,
  });

  final Repository repo;
  final Note? note;

  /// Class preselected for a new note (when it is created from a class).
  final String? initialClassId;
  final NoteDraft? draft;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  late final TextEditingController _keywords;
  late List<NoteClass> _classes;
  SmartIndex? _smart;
  SmartSuggestion? _suggestion;
  final _semantic = SemanticSearchService.instance;
  Timer? _debounce;
  int _semanticGeneration = 0;

  String? _primaryId;
  final Set<String> _extraIds = {};
  String _kind = 'note';
  bool _kindTouched = false;
  String _status = NoteStatus.open;
  final Map<String, Object?> _fields = {};
  final Map<String, TextEditingController> _fieldCtrl = {};
  DateTime? _eventAt;
  String _repeat = 'none';
  List<int>? _lead; // null: as the class says
  bool _loading = false;
  bool _saving = false;

  static const _repeats = {
    'none': 'Не повторять',
    'yearly': 'Каждый год',
    'monthly': 'Каждый месяц',
    'weekly': 'Каждую неделю',
    'daily': 'Каждый день',
  };
  static const _leads = {
    10080: 'за неделю',
    1440: 'за день',
    60: 'за час',
    0: 'в момент',
  };

  NoteKind get _k => NoteKinds.byId(_kind);

  @override
  void initState() {
    super.initState();
    final note = widget.note;
    final draft = widget.draft;
    _title = TextEditingController(text: note?.title ?? draft?.title ?? '');
    _body = TextEditingController(text: note?.body ?? draft?.body ?? '');
    _keywords = TextEditingController(text: note?.keywords ?? '');
    _classes = widget.repo.classes();
    _primaryId = widget.initialClassId ?? draft?.classId;
    if (draft != null) {
      _kind = draft.kindId ?? 'note';
      _kindTouched = draft.kindId != null;
      _eventAt = draft.eventAt;
      _repeat = draft.repeat;
      _fields.addAll(draft.fields);
    }
    if (note != null) {
      _primaryId = note.primaryClassId;
      _extraIds.addAll(note.classIds.where((id) => id != note.primaryClassId));
      _kind = note.kind;
      _kindTouched = true;
      _status = note.status;
      _fields.addAll(note.fields);
      _eventAt = note.eventAt;
      _repeat = note.repeat;
      _lead = note.leadMinutes;
      if (Vault.isEncrypted(note.body)) _openProtected(note.body);
    } else {
      _applyClassDefault();
      // Suggestions help while typing a new note; an existing note stays as it is.
      _smart = SmartIndex(_classes, widget.repo.allNotes());
      _title.addListener(_scheduleSuggest);
      _body.addListener(_scheduleSuggest);
    }
  }

  /// A class can say which type its notes usually are.
  void _applyClassDefault() {
    final c = _classes.where((x) => x.id == _primaryId).firstOrNull;
    final dk = c?.defaultKind;
    if (!_kindTouched && dk != null && NoteKinds.exists(dk)) _kind = dk;
  }

  void _scheduleSuggest() {
    final generation = ++_semanticGeneration;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      final text = '${_title.text}\n${_body.text}';
      if (!mounted) return;
      final suggestion = text.trim().length < 4
          ? null
          : SmartAdd.analyze(text, _smart!, DateTime.now());
      setState(() => _suggestion = suggestion);
      if (suggestion != null && _semantic.isReady && !_protected) {
        unawaited(_augmentSemantic(text, generation));
      }
    });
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
          '${_title.text}\n${_body.text}' != text ||
          _suggestion == null)
        return;
      final duplicates = [
        for (final hit in hits)
          if (hit.score >= .82) hit.note,
      ];
      final duplicateIds = {
        ..._suggestion!.duplicateNotes.map((note) => note.id),
        ...duplicates.map((note) => note.id),
      };
      final related = [
        for (final hit in hits)
          if (hit.score >= .48 && !duplicateIds.contains(hit.note.id)) hit.note,
      ];
      setState(() {
        _suggestion = _suggestion!.copyWith(
          duplicateNotes: [..._suggestion!.duplicateNotes, ...duplicates],
          relatedNotes: [..._suggestion!.relatedNotes, ...related],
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

  /// A protected note asks for the device lock before it is shown.
  Future<void> _openProtected(String stored) async {
    setState(() => _loading = true);
    _body.text = '';
    final ok = await Vault.instance.unlock();
    if (!mounted) return;
    if (!ok) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Защищённая заметка осталась закрытой')),
      );
      return;
    }
    try {
      final plain = await Vault.instance.decrypt(stored);
      if (!mounted) return;
      setState(() {
        _body.text = plain;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось расшифровать заметку (другой ключ?)'),
        ),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _semanticGeneration++;
    _title.dispose();
    _body.dispose();
    _keywords.dispose();
    for (final c in _fieldCtrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _protected {
    final p = _primaryId;
    return p != null && widget.repo.requiresEncryption([p, ..._extraIds]);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final primary = _primaryId;
    if (title.isEmpty || primary == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нужны название и основной класс')),
      );
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    var body = _body.text;
    if (_protected) body = await Vault.instance.encrypt(body);
    widget.repo.saveNote(
      id: widget.note?.id,
      title: title,
      body: body,
      primaryClassId: primary,
      extraClassIds: _extraIds.toList(),
      eventAt: _eventAt,
      repeat: _eventAt == null ? 'none' : _repeat,
      leadMinutes: _eventAt == null ? null : _lead,
      keywords: _keywords.text.trim(),
      kind: _kind,
      status: _k.hasStatus ? _status : NoteStatus.open,
      fields: {
        for (final e in _fields.entries)
          if (e.value != null && e.value != '') e.key: e.value,
      },
    );
    if (_eventAt != null)
      unawaited(ReminderService.instance.requestPermission());
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _delete() {
    final note = widget.note;
    if (note == null) return;
    widget.repo.deleteNote(note.id);
    Navigator.of(context).pop();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _eventAt ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _eventAt?.hour ?? 9,
        minute: _eventAt?.minute ?? 0,
      ),
    );
    if (t == null) return;
    setState(
      () => _eventAt = DateTime(d.year, d.month, d.day, t.hour, t.minute),
    );
  }

  Future<void> _pickKind() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _KindSheet(current: _kind),
    );
    if (picked == null) return;
    setState(() {
      _kind = picked;
      _kindTouched = true;
      if (_body.text.trim().isEmpty && _k.template.isNotEmpty)
        _body.text = _k.template;
    });
  }

  void _applySuggestion(
    SmartSuggestion s, {
    bool all = false,
    String? classId,
  }) {
    setState(() {
      if (all || classId == null) {
        _kind = s.kindId;
        _kindTouched = true;
      }
      if (all && s.eventAt != null) {
        _eventAt = s.eventAt;
        _repeat = s.repeat;
      }
      if (all && !_protected) {
        if (s.person != null) _fields['person'] = s.person;
        if (s.place != null) _fields['place'] = s.place;
        if (s.links.isNotEmpty) _fields['url'] = s.links.first;
      }
      if (classId != null || (all && s.bestClass != null)) {
        _primaryId = classId ?? s.bestClass!.classId;
        _extraIds.remove(_primaryId);
      }
      if (all && s.title.isNotEmpty) {
        _title.removeListener(_scheduleSuggest);
        _title.text = s.title;
        _title.addListener(_scheduleSuggest);
      }
      if (_body.text.trim().isEmpty && _k.template.isNotEmpty)
        _body.text = _k.template;
      _suggestion = null;
    });
  }

  Future<void> _createSubclass(SmartSuggestion suggestion) async {
    final parentId = suggestion.subclassParentId;
    if (parentId == null) return;
    final parent = _classes.firstWhere((c) => c.id == parentId);
    final name = await askSubclassName(
      context,
      parentName: parent.name,
      suggestedName: suggestion.title,
    );
    if (name == null || !mounted) return;
    final id = widget.repo.createClass(name, [parentId]);
    final text = '${_title.text}\n${_body.text}';
    setState(() {
      _classes = widget.repo.classes();
      _primaryId = id;
      _smart = SmartIndex(_classes, widget.repo.allNotes());
      _suggestion = SmartAdd.analyze(text, _smart!, DateTime.now());
    });
  }

  Widget _caption(String t) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 10),
    child: Text(
      t,
      style: AppText.mono(size: 11, ls: 1.2, color: AppColors.textFaint),
    ),
  );

  // --------------------------------------------------------------- pieces

  Widget _suggestionBar() {
    final s = _suggestion;
    final chips = <Widget>[];
    if (s != null) {
      if (s.kindId != _kind) {
        chips.add(
          _hint(
            NoteKindIcons.of(s.kindId),
            NoteKinds.byId(s.kindId).name,
            () => _applySuggestion(s),
          ),
        );
      }
      for (final g in s.classes) {
        if (g.classId == _primaryId) continue;
        final name = _classes.firstWhere((c) => c.id == g.classId).name;
        chips.add(
          _hint(
            Icons.folder_open_outlined,
            name,
            () => _applySuggestion(s, classId: g.classId),
          ),
        );
      }
      if (s.eventAt != null && s.eventAt != _eventAt) {
        chips.add(
          _hint(
            Icons.event_outlined,
            fmtDateTime(s.eventAt!),
            () => setState(() {
              _eventAt = s.eventAt;
              _repeat = s.repeat;
            }),
          ),
        );
      }
      if (!_protected && s.person != null && _fields['person'] != s.person) {
        chips.add(
          _hint(Icons.person_outline_rounded, s.person!, () {
            setState(() => _fields['person'] = s.person);
          }),
        );
      }
      if (!_protected && s.place != null && _fields['place'] != s.place) {
        chips.add(
          _hint(Icons.place_outlined, s.place!, () {
            setState(() => _fields['place'] = s.place);
          }),
        );
      }
      if (!_protected &&
          s.links.isNotEmpty &&
          _fields['url'] != s.links.first) {
        chips.add(
          _hint(Icons.link_rounded, 'Добавить ссылку', () {
            setState(() => _fields['url'] = s.links.first);
          }),
        );
      }
    }
    final hasSimilar =
        s != null && (s.relatedNotes.isNotEmpty || s.duplicateNotes.isNotEmpty);
    return AnimatedSize(
      duration: Motion.base,
      curve: Motion.out,
      alignment: Alignment.topLeft,
      child: chips.isEmpty && s?.subclassParentId == null && !hasSimilar
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ПОХОЖЕ НА',
                    style: AppText.mono(
                      size: 10.5,
                      ls: 1.2,
                      color: AppColors.textFaint,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < chips.length; i++)
                        Reveal(
                          delay: Duration(milliseconds: 40 * i),
                          dy: 6,
                          child: chips[i],
                        ),
                      if (chips.length > 1)
                        AppButton(
                          label: 'Применить всё',
                          style: AppButtonStyle.ghost,
                          onTap: () => _applySuggestion(s!, all: true),
                        ),
                      if (s?.subclassParentId != null)
                        AppButton(
                          label: 'Создать подкласс',
                          icon: Icons.create_new_folder_outlined,
                          onTap: () => _createSubclass(s!),
                        ),
                      for (final note
                          in s?.duplicateNotes.take(3) ?? const <Note>[])
                        AppChip(
                          label: 'Возможно, уже есть: ${note.title}',
                          onTap: () => _openSimilar(note),
                        ),
                      for (final note
                          in s?.relatedNotes.take(3) ?? const <Note>[])
                        AppChip(
                          label: 'Похоже: ${note.title}',
                          dim: true,
                          onTap: () => _openSimilar(note),
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Future<void> _openSimilar(Note note) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteEditorPage(repo: widget.repo, note: note),
      ),
    );
    if (!mounted) return;
    setState(() {
      _classes = widget.repo.classes();
      _smart = SmartIndex(_classes, widget.repo.allNotes());
    });
  }

  Widget _hint(IconData icon, String label, VoidCallback onTap) => Pressable(
    onTap: onTap,
    child: Container(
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
    ),
  );

  Widget _fieldWidget(FieldDef f) {
    switch (f.type) {
      case FieldType.choice:
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in f.choices)
              ChoiceChip(
                label: Text(c),
                selected: _fields[f.key] == c,
                onSelected: (v) =>
                    setState(() => _fields[f.key] = v ? c : null),
              ),
          ],
        );
      case FieldType.rating:
        final cur = (_fields[f.key] as num?)?.toInt() ?? 0;
        return Row(
          children: [
            for (var i = 1; i <= 5; i++)
              Pressable(
                scale: .85,
                onTap: () =>
                    setState(() => _fields[f.key] = cur == i ? null : i),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: AnimatedSwitcher(
                    duration: Motion.fast,
                    child: Icon(
                      i <= cur
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      key: ValueKey(i <= cur),
                      size: 30,
                      color: i <= cur ? AppColors.accent : AppColors.textFaint,
                    ),
                  ),
                ),
              ),
          ],
        );
      default:
        final ctrl = _fieldCtrl.putIfAbsent(
          f.key,
          () => TextEditingController(text: '${_fields[f.key] ?? ''}'),
        );
        final number = f.type == FieldType.number;
        return TextField(
          controller: ctrl,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : (f.type == FieldType.url
                    ? TextInputType.url
                    : TextInputType.text),
          onChanged: (v) => _fields[f.key] = number
              ? (num.tryParse(v.replaceAll(',', '.')) ?? v)
              : v,
          decoration: InputDecoration(
            labelText: f.unit == null ? f.label : '${f.label}, ${f.unit}',
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lead = _lead;
    final k = _k;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.note != null) ...[
              NoteIconHero(
                noteId: widget.note!.id,
                icon: NoteKindIcons.of(widget.note!.kind),
              ),
              const SizedBox(width: 8),
            ],
            Text(widget.note == null ? 'Новая заметка' : 'Заметка'),
          ],
        ),
        actions: [
          if (widget.note != null)
            IconButton(
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: AppButton(
              label: 'Сохранить',
              style: AppButtonStyle.filled,
              onTap: _loading || _saving ? null : _save,
            ),
          ),
        ],
      ),
      body: AnimatedOpacity(
        opacity: _loading ? .35 : 1,
        duration: Motion.base,
        child: IgnorePointer(
          ignoring: _loading,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 40),
            children: [
              Reveal(
                child: Row(
                  children: [
                    AppButton(
                      label: k.name,
                      icon: NoteKindIcons.of(k.id),
                      onTap: _pickKind,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'тип заметки',
                      style: AppText.mono(
                        size: 10.5,
                        color: AppColors.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Reveal(
                delay: const Duration(milliseconds: 40),
                child: TextField(
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Название'),
                ),
              ),
              const SizedBox(height: 14),
              Reveal(
                delay: const Duration(milliseconds: 80),
                child: TextField(
                  controller: _body,
                  minLines: 5,
                  maxLines: null,
                  decoration: const InputDecoration(
                    labelText: 'Текст',
                    alignLabelWithHint: true,
                    helperText: 'Ссылка на другую заметку: [[её название]]',
                  ),
                ),
              ),
              _suggestionBar(),
              AnimatedSize(
                duration: Motion.base,
                curve: Motion.out,
                alignment: Alignment.topLeft,
                child: _protected
                    ? const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 15,
                              color: AppColors.textDim,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Класс защищён: текст шифруется и открывается по отпечатку или PIN.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textDim,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              AnimatedSize(
                duration: Motion.base,
                curve: Motion.out,
                alignment: Alignment.topLeft,
                child: k.hasStatus
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _caption('СТАТУС'),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final s in NoteStatus.all)
                                ChoiceChip(
                                  label: Text(NoteStatus.label(s)),
                                  selected: _status == s,
                                  onSelected: (_) =>
                                      setState(() => _status = s),
                                ),
                            ],
                          ),
                        ],
                      )
                    : const SizedBox(width: double.infinity),
              ),
              if (k.fields.isNotEmpty) ...[
                _caption('ДАННЫЕ: ${k.name.toUpperCase()}'),
                for (final f in k.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (f.type == FieldType.choice ||
                            f.type == FieldType.rating)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              f.label,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textDim,
                              ),
                            ),
                          ),
                        _fieldWidget(f),
                      ],
                    ),
                  ),
              ],
              _caption('ОСНОВНОЙ КЛАСС'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _classes)
                    ChoiceChip(
                      label: Text(c.name),
                      selected: _primaryId == c.id,
                      onSelected: (_) => setState(() {
                        _primaryId = c.id;
                        _extraIds.remove(c.id);
                        _applyClassDefault();
                      }),
                    ),
                ],
              ),
              _caption('ЕЩЁ ОТНОСИТСЯ К'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _classes)
                    if (c.id != _primaryId)
                      FilterChip(
                        showCheckmark: false,
                        label: Text(c.name),
                        selected: _extraIds.contains(c.id),
                        onSelected: (v) => setState(
                          () =>
                              v ? _extraIds.add(c.id) : _extraIds.remove(c.id),
                        ),
                      ),
                ],
              ),
              _caption(
                k.hasDate ? k.dateLabel.toUpperCase() : 'ДАТА И НАПОМИНАНИЯ',
              ),
              Row(
                children: [
                  AppButton(
                    label: _eventAt == null
                        ? 'Добавить дату'
                        : fmtDateTime(_eventAt!),
                    icon: Icons.event_outlined,
                    onTap: _pickDate,
                  ),
                  if (_eventAt != null) ...[
                    const SizedBox(width: 8),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Убрать дату',
                      onTap: () => setState(() => _eventAt = null),
                    ),
                  ],
                ],
              ),
              AnimatedSize(
                duration: Motion.base,
                curve: Motion.out,
                alignment: Alignment.topLeft,
                child: _eventAt == null
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final e in _repeats.entries)
                                ChoiceChip(
                                  label: Text(e.value),
                                  selected: _repeat == e.key,
                                  onSelected: (_) =>
                                      setState(() => _repeat = e.key),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'НАПОМНИТЬ',
                            style: AppText.mono(
                              size: 10.5,
                              ls: 1.2,
                              color: AppColors.textFaint,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                label: const Text('как у класса'),
                                selected: lead == null,
                                onSelected: (_) => setState(() => _lead = null),
                              ),
                              for (final e in _leads.entries)
                                FilterChip(
                                  showCheckmark: false,
                                  label: Text(e.value),
                                  selected:
                                      lead != null && lead.contains(e.key),
                                  onSelected: (v) => setState(() {
                                    final cur = {...?_lead};
                                    v ? cur.add(e.key) : cur.remove(e.key);
                                    _lead = cur.toList()
                                      ..sort((a, b) => b.compareTo(a));
                                  }),
                                ),
                            ],
                          ),
                        ],
                      ),
              ),
              _caption('ДРУГИЕ СЛОВА ДЛЯ ПОИСКА'),
              TextField(
                controller: _keywords,
                decoration: const InputDecoration(
                  hintText: 'например: подъезд, вход, калитка',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// All note types, grouped. Tapping one closes the sheet with its id.
class _KindSheet extends StatelessWidget {
  const _KindSheet({required this.current});
  final String current;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: .7,
      minChildSize: .4,
      maxChildSize: .92,
      expand: false,
      builder: (ctx, scroll) => GlassSurface(
        radius: 26,
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            for (final g in KindGroup.values) ...[
              Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 10),
                child: Text(
                  g.title.toUpperCase(),
                  style: AppText.mono(
                    size: 10.5,
                    ls: 1.2,
                    color: AppColors.textFaint,
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in NoteKinds.inGroup(g))
                    Pressable(
                      onTap: () => Navigator.pop(context, k.id),
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: ShapeDecoration(
                          color: k.id == current
                              ? AppColors.accent
                              : const Color(0x0FFFFFFF),
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: k.id == current
                                  ? AppColors.accent
                                  : AppColors.line,
                              width: .8,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              NoteKindIcons.of(k.id),
                              size: 17,
                              color: k.id == current
                                  ? AppColors.space
                                  : AppColors.textDim,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              k.name,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: k.id == current
                                    ? AppColors.space
                                    : AppColors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
