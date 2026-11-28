import 'package:flutter/material.dart';

import 'diary.dart';
import 'ui.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({required this.store, super.key});

  final DiaryStore store;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  bool _processing = false;

  Future<bool> _confirmImport() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              context.textFor('Заменить историю?', 'Replace diary history?'),
            ),
            content: Text(
              context.textFor(
                'Текущая история будет удалена. Из выбранного файла загрузятся '
                    'совместимые записи и настройки. Несовместимые данные будут пропущены.',
                'Your current history will be deleted. Compatible entries and '
                    'settings will be restored from the selected file. '
                    'Incompatible data will be skipped.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(context.textFor('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  context.textFor('Заменить историю', 'Replace history'),
                ),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _notify(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _run({required bool export}) async {
    setState(() => _busy = true);
    try {
      final uri = await widget.store.pickBackupFile(export: export);
      if (!mounted || uri == null) return;
      if (export) {
        setState(() => _processing = true);
        await widget.store.exportBackup(uri);
        if (mounted) {
          _notify(context.textFor('Копия сохранена.', 'Backup saved.'));
        }
      } else if (await _confirmImport() && mounted) {
        setState(() => _processing = true);
        final result = await widget.store.importBackup(uri);
        if (mounted) Navigator.pop(context, result);
      }
    } catch (_) {
      if (!mounted) return;
      _notify(
        export
            ? context.textFor(
                'Не удалось сохранить резервную копию.',
                'Could not save the backup.',
              )
            : context.textFor(
                'Не удалось импортировать файл. История сохранена.',
                'Could not import the file. Your history was kept.',
              ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _processing = false;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(context.textFor('Резервная копия', 'Backup')),
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: _busy ? null : () => Navigator.maybePop(context),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Sheet(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  ListTile(
                    enabled: !_busy,
                    leading: const Icon(Icons.upload_file_outlined),
                    title: Text(
                      context.textFor('Экспорт БД', 'Export database'),
                    ),
                    subtitle: Text(
                      context.textFor(
                        'Сохранить историю и настройки в файл SQLite',
                        'Save history and settings to a SQLite file',
                      ),
                    ),
                    onTap: () => _run(export: true),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    enabled: !_busy,
                    leading: const Icon(Icons.file_download_outlined),
                    title: Text(
                      context.textFor('Импорт БД', 'Import database'),
                    ),
                    subtitle: Text(
                      context.textFor(
                        'Восстановить данные из файла SQLite',
                        'Restore data from a SQLite file',
                      ),
                    ),
                    onTap: () => _run(export: false),
                  ),
                ],
              ),
            ),
            if (_processing) const LinearProgressIndicator(),
          ],
        ),
      ),
    ),
  );
}
