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
  String shortDate(DateTime date) => DateFormat.MMMd(language).format(date);
  String number(num value, {int decimals = 3}) => (NumberFormat.decimalPattern(
    language,
  )..maximumFractionDigits = decimals).format(value);
  String minutesText(int minutes) =>
      '${number(minutes)} ${textFor('мин', 'min')}';
  String practiceTitle(Practice practice) => practice.title(russian);
}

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
            ? const Color(0xFF232F28)
            : const Color(0xFFEBEFE6),
      );

  return ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

void showStorageError(BuildContext context, [Object? error]) {
  final message = error is PlatformException && error.code == 'past_day'
      ? context.textFor(
          'Записи можно добавлять и редактировать за сегодня и вчера.',
          'Entries can be added and edited for today and yesterday.',
        )
      : context.textFor(
          'Не удалось сохранить изменения.',
          'Could not save changes.',
        );
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

IconData practiceIcon(Practice practice) {
  if (practice.ticksByDefault) return Icons.graphic_eq_rounded;
  if (practice.timed) return Icons.timer_outlined;
  if (practice.metric == PointsSource.kilometers) {
    return practice.id == 'swimming'
        ? Icons.pool_rounded
        : Icons.directions_run_rounded;
  }
  if (practice.metric == PointsSource.quantity) return Icons.numbers_rounded;
  return Icons.spa_outlined;
}

class Sheet extends StatelessWidget {
  const Sheet({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class PracticeMark extends StatelessWidget {
  const PracticeMark(this.practice, {super.key});
  final Practice practice;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final distance = practice.metric == PointsSource.kilometers;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: distance ? colors.tertiaryContainer : colors.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        practiceIcon(practice),
        size: 22,
        color: distance
            ? colors.onTertiaryContainer
            : colors.onSecondaryContainer,
      ),
    );
  }
}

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
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.7,
          ),
        ),
        if (detail case final detail?) ...[
          const SizedBox(height: 6),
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
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        children: [
          Icon(icon, size: 34, color: theme.colorScheme.primary),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (detail case final detail?) ...[
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
          if (action case final action?) ...[
            const SizedBox(height: 14),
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
      padding: const EdgeInsets.all(20),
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
