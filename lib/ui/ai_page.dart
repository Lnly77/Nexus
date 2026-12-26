import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../services/ai_tools.dart';
import 'format.dart';
import 'theme.dart';

/// Connecting an AI: how to, proposals waiting for a decision, and the log of
/// what an AI did (with undo).
class AiPage extends StatefulWidget {
  const AiPage({super.key, required this.repo});
  final Repository repo;

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  late List<AiProposal> _pending;
  late List<AiLogEntry> _log;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _pending = widget.repo.proposals();
    _log = widget.repo.aiLog();
  }

  void _toast(String t) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(t)));

  void _accept(AiProposal p) {
    try {
      AiTools(widget.repo, AiPolicy(mode: AiMode.write, client: p.client))
          .applyProposal(p);
    } on AiToolError catch (e) {
      _toast(e.message);
    }
    setState(_load);
  }

  void _reject(AiProposal p) {
    widget.repo.setProposalStatus(p.id, 'rejected');
    setState(_load);
  }

  void _undo(AiLogEntry e) {
    try {
      AiTools(widget.repo, const AiPolicy(mode: AiMode.write)).undo(e);
      _toast('Откатили');
    } on AiToolError catch (x) {
      _toast(x.message);
    }
    setState(_load);
  }

  Widget _caption(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
        child: Text(t,
            style: AppText.mono(size: 11, ls: 1.2, color: AppColors.textFaint)),
      );

  Widget _card({required Widget child}) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        decoration: BoxDecoration(
          color: const Color(0x0DFFFFFF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.line, width: .8),
        ),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final path = widget.repo.dbPath ?? '(в памяти)';
    final command =
        'dart run bin/nexus_mcp.dart --db "$path" --mode propose --client Claude';
    return Scaffold(
      appBar: AppBar(title: const Text('Нейросеть')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          const Text(
            'Nexus не встраивает нейросеть. Вместо этого твоя нейросеть (например Claude) подключается к Nexus по протоколу MCP: '
            'ищет в базе, читает, предлагает или вносит заметки. Режим по умолчанию: только чтение; правки идут как предложения, '
            'которые принимаешь ты.',
            style: TextStyle(
                fontSize: 13.5, color: AppColors.textDim, height: 1.5),
          ),
          _caption('ПОДКЛЮЧЕНИЕ'),
          _card(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  Platform.isAndroid || Platform.isIOS
                      ? 'Сервер запускается на компьютере. AI-клиент телефона может подключиться к нему через закрытую сеть Tailscale, но база приложения на телефоне пока не синхронизируется с компьютером.'
                      : 'Команда для локального подключения (stdio). Для телефона запусти HTTP-режим за Tailscale Serve; инструкция: docs/AI.ru.md.',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textDim, height: 1.4)),
              const SizedBox(height: 10),
              SelectableText(command,
                  style:
                      AppText.mono(size: 11.5, ls: 0, color: AppColors.text)),
              const SizedBox(height: 10),
              AppButton(
                label: 'Скопировать команду',
                icon: Icons.copy_rounded,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: command));
                  _toast('Скопировано');
                },
              ),
              const SizedBox(height: 6),
              const Text(
                  'Режимы: read (только чтение), propose (правки ждут тебя здесь), write (правки сразу, с журналом и откатом). '
                  '--classes "Учёба,Проекты" ограничивает доступ классами.',
                  style: TextStyle(
                      fontSize: 12.5, color: AppColors.textDim, height: 1.4)),
            ]),
          ),
          _caption('ЖДУТ РЕШЕНИЯ · ${_pending.length}'),
          if (_pending.isEmpty)
            const Text('Предложений нет.',
                style: TextStyle(color: AppColors.textDim)),
          for (var i = 0; i < _pending.length; i++)
            Reveal(
              key: ValueKey('p${_pending[i].id}'),
              delay: Duration(milliseconds: 30 * (i < 8 ? i : 8)),
              dy: 8,
              child: _card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_pending[i].summary,
                          style: const TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                          '${_pending[i].client} · ${fmtDateTime(_pending[i].at)}',
                          style: const TextStyle(
                              fontSize: 12.5, color: AppColors.textDim)),
                      const SizedBox(height: 8),
                      Row(children: [
                        AppButton(
                            label: 'Принять',
                            icon: Icons.check_rounded,
                            style: AppButtonStyle.filled,
                            onTap: () => _accept(_pending[i])),
                        const SizedBox(width: 8),
                        AppButton(
                            label: 'Отклонить',
                            style: AppButtonStyle.ghost,
                            onTap: () => _reject(_pending[i])),
                      ]),
                    ]),
              ),
            ),
          _caption('ЖУРНАЛ'),
          if (_log.isEmpty)
            const Text('Нейросеть пока ничего не меняла.',
                style: TextStyle(color: AppColors.textDim)),
          for (var i = 0; i < _log.length; i++)
            Reveal(
              key: ValueKey('l${_log[i].id}'),
              delay: Duration(milliseconds: 20 * (i < 10 ? i : 10)),
              dy: 6,
              child: _card(
                child: Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_log[i].summary,
                              style: TextStyle(
                                  fontSize: 14,
                                  decoration: _log[i].undone
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: _log[i].undone
                                      ? AppColors.textFaint
                                      : AppColors.text)),
                          Text('${_log[i].client} · ${fmtDateTime(_log[i].at)}',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.textDim)),
                        ]),
                  ),
                  if (AiTools.canUndo(_log[i]))
                    AppButton(
                        label: 'Откатить',
                        style: AppButtonStyle.ghost,
                        onTap: () => _undo(_log[i])),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
