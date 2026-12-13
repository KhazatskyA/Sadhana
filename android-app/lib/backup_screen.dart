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

  Future<bool> _confirmImport() => confirmDestructive(
    context,
    title: context.textFor('Заменить историю?', 'Replace diary history?'),
    message: context.textFor(
      'Текущая история будет удалена. Из выбранного файла загрузятся '
          'совместимые записи и настройки. Несовместимые данные будут пропущены.',
      'Your current history will be deleted. Compatible entries and '
          'settings will be restored from the selected file. '
          'Incompatible data will be skipped.',
    ),
    confirm: context.textFor('Заменить историю', 'Replace history'),
  );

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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget action({
      required Doodle icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      bool danger = false,
    }) => ListTile(
      enabled: !_busy,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Space.l,
        vertical: Space.xs,
      ),
      leading: Material(
        color: danger ? colors.primary : colors.surfaceContainerHighest,
        shape: SketchBorder(side: inkLine(colors, width: 1.1), radius: 20),
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: DoodleIcon(
              icon,
              size: 26,
              color: danger
                  ? colors.onPrimary
                  : colors.brightness == Brightness.dark
                  ? colors.onSecondaryContainer
                  : colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
      title: OneLine(Text(title)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(Text(context.textFor('Резервная копия', 'Backup'))),
          leading: IconButton(
            icon: const BackButtonIcon(),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _busy ? null : () => Navigator.maybePop(context),
          ),
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: Space.page,
            children: [
              Text(
                context.textFor(
                  'Дневник хранится только на телефоне. Сохраняйте копию в файл, '
                      'чтобы не потерять записи при смене или сбросе устройства.',
                  'The diary lives only on this phone. Save a copy to a file '
                      'so you don’t lose entries when you change or reset the device.',
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Space.l),
              Sheet(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Column(
                  children: [
                    action(
                      icon: Doodle.box,
                      title: context.textFor(
                        'Сохранить копию',
                        'Save a backup',
                      ),
                      subtitle: context.textFor(
                        'Все записи и настройки в один файл',
                        'All entries and settings in one file',
                      ),
                      onTap: () => _run(export: true),
                    ),
                    // Starts under the text: tile padding 16 + icon box 44 + gap 16.
                    const SketchDivider(indent: 76, endIndent: Space.l),
                    action(
                      icon: Doodle.restore,
                      title: context.textFor(
                        'Восстановить из копии',
                        'Restore from backup',
                      ),
                      subtitle: context.textFor(
                        'Заменит текущий дневник содержимым файла',
                        'Replaces the current diary with the file',
                      ),
                      onTap: () => _run(export: false),
                      danger: true,
                    ),
                  ],
                ),
              ),
              if (_processing) ...[
                const SizedBox(height: Space.l),
                const LinearProgressIndicator(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
