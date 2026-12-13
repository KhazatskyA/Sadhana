import 'package:flutter/material.dart';

import 'ui.dart';

/// Everything that is not part of the daily diary: catalog, reminders,
/// sounds, language and backups.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    required this.onCatalog,
    required this.onAlarms,
    required this.onSounds,
    required this.onLanguage,
    required this.onBackup,
    super.key,
  });

  final VoidCallback onCatalog;
  final VoidCallback onAlarms;
  final VoidCallback onSounds;
  final ValueChanged<String> onLanguage;
  final VoidCallback onBackup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget group(List<Widget> tiles) => Sheet(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Column(
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) const Divider(indent: 72),
            tile,
          ],
        ],
      ),
    );
    Widget tile({
      required IconData icon,
      required String title,
      required String subtitle,
      VoidCallback? onTap,
    }) => ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title),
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
            icon: Icons.checklist_rounded,
            title: context.textFor('Каталог практик', 'Practice catalog'),
            subtitle: context.textFor(
              'Что показывать на «Сегодня», расчёт очков',
              'What Today shows, points formulas',
            ),
            onTap: onCatalog,
          ),
          tile(
            icon: Icons.notifications_active_outlined,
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
            icon: Icons.music_note_outlined,
            title: context.textFor('Звуки', 'Sounds'),
            subtitle: context.textFor(
              'Окончание практики и интервальные тики',
              'Practice end and interval ticks',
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
              icon: Icons.translate_rounded,
              title: context.textFor('Язык', 'Language'),
              subtitle: context.russian ? 'Русский' : 'English',
            ),
          ),
        ]),
        SectionLabel(context.textFor('Данные', 'Data')),
        group([
          tile(
            icon: Icons.save_alt_rounded,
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
