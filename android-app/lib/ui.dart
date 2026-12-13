import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'diary.dart';

extension DiaryUi on BuildContext {
  String get language => Localizations.localeOf(this).languageCode;
  bool get russian => language == 'ru';
  String textFor(String russianText, String englishText) =>
      russian ? russianText : englishText;

  String fullDate(DateTime date) =>
      DateFormat.yMMMMEEEEd(language).format(date);

  /// "воскресенье, 13 декабря" — the date without the year.
  String dayDate(DateTime date) => DateFormat.MMMMEEEEd(language).format(date);
  String shortDate(DateTime date) => DateFormat.MMMd(language).format(date);
  String number(num value, {int decimals = 3}) => (NumberFormat.decimalPattern(
    language,
  )..maximumFractionDigits = decimals).format(value);
  String minutesText(int minutes) =>
      '${number(minutes)} ${textFor('мин', 'min')}';
  String practiceTitle(Practice practice) => practice.title(russian);

  /// Russian plural forms: one (1, 21), few (2–4, 22–24) and many (5–20, 25).
  String plural(int count, String one, String few, String many) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod10 == 1 && mod100 != 11) return one;
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return few;
    return many;
  }

  String entriesText(int count) => russian
      ? '$count ${plural(count, 'запись', 'записи', 'записей')}'
      : '$count ${count == 1 ? 'entry' : 'entries'}';

  String timesText(int count) => russian
      ? '$count ${plural(count, 'раз', 'раза', 'раз')}'
      : '$count ${count == 1 ? 'time' : 'times'}';

  String pointsWord(int count) => russian
      ? plural(count, 'очко', 'очка', 'очков')
      : (count == 1 ? 'point' : 'points');
}

String capitalized(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Spacing scale. Everything in the app sits on a 4 dp grid.
abstract final class Space {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// The standard screen padding for scrolling content.
  static const page = EdgeInsets.fromLTRB(l, s, l, xl);
}

const double cardRadius = 16;

ThemeData diaryTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF376351),
        brightness: brightness,
      ).copyWith(
        surface: dark ? const Color(0xFF131B17) : const Color(0xFFF6F7F1),
        surfaceContainerLow: dark
            ? const Color(0xFF1A251F)
            : const Color(0xFFFCFDF8),
        surfaceContainer: dark
            ? const Color(0xFF202B25)
            : const Color(0xFFEDF1E8),
        surfaceContainerHigh: dark
            ? const Color(0xFF27332C)
            : const Color(0xFFE5EBE0),
      );
  final base = ThemeData(colorScheme: colors, useMaterial3: true);

  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: Space.l,
      titleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        color: colors.onSurface,
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w600,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainer,
      indicatorColor: colors.secondaryContainer,
      height: 72,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Roboto',
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: Space.l),
      minLeadingWidth: 24,
      horizontalTitleGap: Space.l,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dividerTheme: DividerThemeData(color: colors.outlineVariant, space: 1),
  );
}

void showStorageError(BuildContext context, [Object? error]) {
  final message = error is PlatformException && error.code == 'past_day'
      ? context.textFor(
          'Записи можно добавлять и редактировать за сегодня и вчера.',
          'Entries can be added and edited for today and yesterday.',
        )
      : context.textFor(
          'Не удалось сохранить изменения. Попробуйте ещё раз.',
          'Could not save changes. Try again.',
        );
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// A confirmation dialog for an action that removes or replaces data.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(title),
          content: message == null ? null : Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.textFor('Отмена', 'Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
                minimumSize: const Size(64, 40),
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(confirm),
            ),
          ],
        );
      },
    ) ??
    false;

/// Built-in practices get their own glyph, custom ones one by their measure.
IconData practiceIcon(Practice practice) {
  switch (practice.id) {
    case 'guru_sakash':
      return Icons.wb_twilight_rounded;
    case 'kirtan':
      return Icons.music_note_rounded;
    case 'lesson_1':
      return Icons.looks_one_outlined;
    case 'lesson_2':
      return Icons.looks_two_outlined;
    case 'lesson_3':
      return Icons.looks_3_outlined;
    case 'lesson_4':
      return Icons.looks_4_outlined;
    case 'lesson_5':
      return Icons.looks_5_outlined;
    case 'lesson_6':
      return Icons.looks_6_outlined;
    case 'asanas':
      return Icons.self_improvement_rounded;
    case 'svadhyaya':
      return Icons.menu_book_rounded;
    case 'self_massage':
      return Icons.spa_outlined;
    case 'kaoshikii':
      return Icons.accessibility_new_rounded;
    case 'tandava':
      return Icons.sports_martial_arts_rounded;
    case 'guru_puja':
      return Icons.local_florist_outlined;
    case 'running':
      return Icons.directions_run_rounded;
    case 'swimming':
      return Icons.pool_rounded;
    case 'laughter':
      return Icons.sentiment_very_satisfied_rounded;
  }
  if (practice.timed) return Icons.timer_outlined;
  return switch (practice.metric) {
    PointsSource.kilometers => Icons.route_rounded,
    PointsSource.quantity => Icons.tag_rounded,
    PointsSource.minutes => Icons.timer_outlined,
    PointsSource.completion => Icons.check_circle_outline_rounded,
  };
}

/// The standard card: a tonal surface with a hairline border.
class Sheet extends StatelessWidget {
  const Sheet({
    required this.child,
    this.padding = const EdgeInsets.all(Space.l),
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(cardRadius),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class PracticeMark extends StatelessWidget {
  const PracticeMark(this.practice, {this.size = 40, super.key});
  final Practice practice;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(
        practiceIcon(practice),
        size: size * 0.55,
        color: colors.onSecondaryContainer,
      ),
    );
  }
}

/// The title of a screen's content, below the app bar.
class PageHeading extends StatelessWidget {
  const PageHeading(this.title, {this.detail, super.key});
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (detail case final detail?) ...[
          const SizedBox(height: Space.xs),
          Text(
            detail,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// A small heading that starts a group of content.
class SectionLabel extends StatelessWidget {
  const SectionLabel(
    this.text, {
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(0, Space.xl, 0, Space.s),
    super.key,
  });

  final String text;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                text,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Primary actions pinned to the bottom of a screen.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({required this.children, this.above, super.key});

  final List<Widget> children;
  final Widget? above;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.l),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (above case final above?) ...[
          above,
          const SizedBox(height: Space.s),
        ],
        Row(
          spacing: Space.s,
          children: [for (final child in children) Expanded(child: child)],
        ),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    this.detail,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Sheet(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.xl,
        vertical: Space.xl,
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 28,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: Space.l),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (detail case final detail?) ...[
            const SizedBox(height: Space.s),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (action case final action?) ...[
            const SizedBox(height: Space.l),
            action,
          ],
        ],
      ),
    );
  }
}

class BusyIndicator extends StatelessWidget {
  const BusyIndicator({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

class LoadError extends StatelessWidget {
  const LoadError({required this.onRetry, this.message, super.key});
  final VoidCallback onRetry;
  final String? message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Space.l),
      child: EmptyState(
        icon: Icons.error_outline_rounded,
        title:
            message ??
            context.textFor(
              'Не удалось открыть дневник',
              'Could not open the diary',
            ),
        action: FilledButton.tonal(
          onPressed: onRetry,
          child: Text(context.textFor('Повторить', 'Retry')),
        ),
      ),
    ),
  );
}

class AsyncContent<T> extends StatelessWidget {
  const AsyncContent({
    required this.future,
    required this.onRetry,
    required this.builder,
    super.key,
  });

  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(T) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasData) return builder(snapshot.data as T);
      if (snapshot.hasError) return LoadError(onRetry: onRetry);
      return const BusyIndicator();
    },
  );
}
