import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/repository.dart';
import '../services/ics_import.dart';
import '../services/markdown_mirror.dart';
import '../services/reminder_service.dart';
import '../services/vault.dart';
import 'ai_page.dart';
import 'classes_page.dart';
import 'theme.dart';
import 'upcoming_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.repo});

  final Repository repo;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _busy = false;

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _toast('Не получилось: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run(() async {
        final path = await FilePicker.platform
            .getDirectoryPath(dialogTitle: 'Папка для экспорта');
        if (path == null) return;
        final r = await MarkdownMirror.exportTo(Directory(path), widget.repo);
        if (mounted)
          _toast('Экспортировано: заметок ${r.notes}, классов ${r.classes}');
      });

  Future<void> _import() => _run(() async {
        final path = await FilePicker.platform
            .getDirectoryPath(dialogTitle: 'Папка с экспортом');
        if (path == null) return;
        widget.repo.snapshot('before-import');
        final r = await MarkdownMirror.importFrom(Directory(path), widget.repo);
        await ReminderService.instance.sync(widget.repo);
        if (!mounted) return;
        _toast(
            'Импорт: заметок ${r.notes}, классов ${r.classes}, пропущено ${r.skipped}'
            '${r.errors.isEmpty ? '' : ', ошибок ${r.errors.length}'}');
      });

  Future<void> _importIcs() => _run(() async {
        final pick = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['ics'],
          withData: true,
        );
        final bytes = pick?.files.single.bytes;
        if (bytes == null) return;
        widget.repo.snapshot('before-import');
        final r = IcsImport.run(
            widget.repo, utf8.decode(bytes, allowMalformed: true));
        await ReminderService.instance.sync(widget.repo);
        if (!mounted) return;
        _toast('Календарь: добавлено ${r.imported}, пропущено ${r.skipped}'
            '${r.approximate == 0 ? '' : ', повторы упрощены у ${r.approximate}'}');
      });

  Future<void> _clearAll() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_sweep_outlined, color: AppColors.danger),
        title: const Text('Удалить все заметки и классы?'),
        content: const Text(
          'Все заметки, классы и связанные с ними данные будут удалены без возможности восстановления.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.space,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить всё'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() async {
      widget.repo.clearAllNotesAndClasses();
      await ReminderService.instance.sync(widget.repo);
      if (mounted) _toast('Все заметки и классы удалены');
    });
  }

  Widget _caption(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 26, 4, 10),
        child: Text(t,
            style: AppText.mono(size: 11, ls: 1.2, color: AppColors.textFaint)),
      );

  Widget _tile(
      IconData icon, String title, String subtitle, VoidCallback? onTap) {
    return Pressable(
      scale: .98,
      onTap: onTap,
      child: GlassSurface(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        radius: 18,
        child: Row(
          children: [
            Icon(icon, size: 22, color: AppColors.textDim),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textDim,
                          height: 1.35)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: AnimatedOpacity(
        opacity: _busy ? .5 : 1,
        duration: Motion.base,
        child: IgnorePointer(
          ignoring: _busy,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 40),
            children: [
              _caption('СТРУКТУРА'),
              _tile(
                  Icons.account_tree_outlined,
                  'Классы',
                  'Переименовать, перенести, защитить, удалить',
                  () => _open(ClassesPage(repo: widget.repo))),
              _caption('НАПОМИНАНИЯ'),
              _tile(
                  Icons.event_outlined,
                  'Скоро',
                  'Ближайшие события и повторы',
                  () => _open(UpcomingPage(repo: widget.repo))),
              _tile(
                Icons.notifications_active_outlined,
                'Разрешить уведомления',
                ReminderService.instance.supported
                    ? 'Нужно один раз, чтобы напоминания приходили'
                    : 'На этой платформе недоступно',
                ReminderService.instance.supported
                    ? () async {
                        final ok =
                            await ReminderService.instance.requestPermission();
                        if (mounted)
                          _toast(ok
                              ? 'Уведомления разрешены'
                              : 'Уведомления не разрешены');
                      }
                    : null,
              ),
              _caption('ДАННЫЕ И СИНХРОНИЗАЦИЯ'),
              _tile(
                  Icons.upload_file_outlined,
                  'Экспорт в папку',
                  'Заметки как Markdown-файлы, классы в classes.json. '
                      'Папку можно отдать Syncthing или облаку, так данные попадут на другое устройство.',
                  _export),
              _tile(
                  Icons.download_outlined,
                  'Импорт из папки',
                  'Читает такую же папку. Побеждает более новая копия.',
                  _import),
              _tile(
                Icons.delete_sweep_outlined,
                'Удалить все заметки и классы',
                'Безвозвратно очистить содержимое Nexus',
                _clearAll,
              ),
              _caption('ИМПОРТ'),
              _tile(
                  Icons.calendar_month_outlined,
                  'Google Календарь (.ics)',
                  'В Google Календаре: Настройки, Импорт и экспорт, Экспорт. Распакуй архив и выбери файл. '
                      'Повторный импорт ничего не дублирует.',
                  _importIcs),
              _caption('НЕЙРОСЕТЬ'),
              _tile(
                Icons.smart_toy_outlined,
                'Подключить нейросеть (MCP)',
                widget.repo.proposals().isEmpty
                    ? 'Твоя нейросеть ищет, читает и предлагает заметки. Журнал и откат.'
                    : 'Ждут решения: ${widget.repo.proposals().length}',
                () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => AiPage(repo: widget.repo)));
                  if (mounted) setState(() {});
                },
              ),
              _caption('БЕЗОПАСНОСТЬ'),
              _tile(Icons.lock_outline_rounded, 'Закрыть защищённые заметки',
                  'Снова потребовать отпечаток или PIN', () {
                Vault.instance.lock();
                _toast('Защищённые заметки закрыты');
              }),
            ],
          ),
        ),
      ),
    );
  }
}
