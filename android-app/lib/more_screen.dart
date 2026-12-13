import 'package:flutter/material.dart';

import 'ui.dart';

/// Everything that is not part of the daily diary: catalog, reminders,
/// sounds, language, theme and backups.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    required this.onCatalog,
    required this.onAlarms,
    required this.onSounds,
    required this.onLanguage,
    required this.onBackup,
    this.themeMode = ThemeMode.system,
    this.onThemeMode,
    super.key,
  });

  final VoidCallback onCatalog;
  final VoidCallback onAlarms;
  final VoidCallback onSounds;
  final ValueChanged<String> onLanguage;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeMode;
  final VoidCallback onBackup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String themeName(ThemeMode mode) => switch (mode) {
      ThemeMode.system => context.textFor('Как в системе', 'System default'),
      ThemeMode.light => context.textFor('Светлая', 'Light'),
      ThemeMode.dark => context.textFor('Тёмная', 'Dark'),
    };
    Widget group(List<Widget> tiles) => Sheet(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Column(
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            // Starts under the text: tile padding 16 + icon 30 + gap 16.
            if (index > 0) const SketchDivider(indent: 62, endIndent: Space.l),
            tile,
          ],
        ],
      ),
    );
    Widget tile({
      required Doodle icon,
      required String title,
      required String subtitle,
      VoidCallback? onTap,
    }) => ListTile(
      leading: DoodleIcon(icon, size: 30, color: theme.colorScheme.accentInk),
      title: OneLine(Text(title)),
      subtitle: Text(subtitle),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );

    return ListView(
      key: const PageStorageKey('more'),
      padding: Space.page,
      children: [
        SectionLabel(
          context.textFor('Практики', 'Practices'),
          padding: const EdgeInsets.only(bottom: Space.s),
        ),
        group([
          tile(
            icon: Doodle.checklist,
            title: context.textFor('Каталог практик', 'Practice catalog'),
            subtitle: context.textFor(
              'Что показывать на «Сегодня», расчёт очков',
              'What Today shows, points formulas',
            ),
            onTap: onCatalog,
          ),
          tile(
            icon: Doodle.alarm,
            title: context.textFor('Будильники', 'Alarms'),
            subtitle: context.textFor(
              'Напоминания и расписание практик',
              'Reminders and practice schedule',
            ),
            onTap: onAlarms,
          ),
        ]),
        SectionLabel(context.textFor('Приложение', 'App')),
        group([
          tile(
            icon: Doodle.bell,
            title: context.textFor('Звуки', 'Sounds'),
            subtitle: context.textFor(
              'Нажатия, окончание практики, тики',
              'Taps, practice end, ticks',
            ),
            onTap: onSounds,
          ),
          PopupMenuButton<String>(
            tooltip: context.textFor('Язык приложения', 'App language'),
            position: PopupMenuPosition.under,
            offset: const Offset(72, 0),
            onSelected: onLanguage,
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'ru',
                checked: context.russian,
                child: const Text('Русский'),
              ),
              CheckedPopupMenuItem(
                value: 'en',
                checked: !context.russian,
                child: const Text('English'),
              ),
            ],
            child: tile(
              icon: Doodle.speech,
              title: context.textFor('Язык', 'Language'),
              subtitle: context.russian ? 'Русский' : 'English',
            ),
          ),
          PopupMenuButton<ThemeMode>(
            tooltip: context.textFor('Тема оформления', 'App theme'),
            position: PopupMenuPosition.under,
            offset: const Offset(72, 0),
            onSelected: onThemeMode,
            itemBuilder: (_) => [
              for (final mode in ThemeMode.values)
                CheckedPopupMenuItem(
                  value: mode,
                  checked: mode == themeMode,
                  child: Text(themeName(mode)),
                ),
            ],
            child: tile(
              icon: Doodle.moon,
              title: context.textFor('Тема', 'Theme'),
              subtitle: themeName(themeMode),
            ),
          ),
        ]),
        SectionLabel(context.textFor('Данные', 'Data')),
        group([
          tile(
            icon: Doodle.box,
            title: context.textFor('Резервная копия', 'Backup'),
            subtitle: context.textFor(
              'Сохранить или восстановить дневник',
              'Save or restore the diary',
            ),
            onTap: onBackup,
          ),
        ]),
        const SizedBox(height: Space.xl),
        Text(
          context.textFor(
            'Sadhana хранит записи только на этом устройстве.',
            'Sadhana keeps entries on this device only.',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
