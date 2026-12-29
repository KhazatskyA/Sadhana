import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'craft.dart';
import 'diary.dart';
import 'ui_sounds.dart';

export 'craft.dart';
export 'ui_sounds.dart';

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
  String timerDescription(Practice practice) => switch (practice.timerMode) {
    PracticeTimerMode.reminder =>
      "${textFor('Напоминание', 'Reminder')} · ${minutesText(practice.reminder!.minutes)}",
    PracticeTimerMode.timer => textFor('С таймером', 'Timed practice'),
    PracticeTimerMode.none => textFor('Без таймера', 'No timer'),
  };
  String get personalSetName =>
      textFor('Личные составные', 'Personal composites');
  String setTitle(String id, Map<String, PracticeSet> sets) =>
      id == scheduleSetId
      ? personalSetName
      : sets[id]?.name ?? textFor('Мои практики', 'My practices');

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

/// Handwritten font for headings, a warm rounded sans for everything else.
const handFont = 'Caveat';
const bodyFont = 'Nunito';

/// The ink stroke around cards and controls.
BorderSide inkLine(ColorScheme colors, {double width = 1.3}) =>
    BorderSide(color: colors.outline.withValues(alpha: 0.85), width: width);

SketchBorder sketch(
  ColorScheme colors, {
  double radius = cardRadius,
  int seed = 0,
  bool line = true,
}) => SketchBorder(
  side: line ? inkLine(colors) : BorderSide.none,
  radius: radius,
  seed: seed,
);

// This also reaches the flexible text inside Material's .icon buttons.
Widget _buttonForeground(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) => DefaultTextStyle.merge(
  maxLines: 1,
  softWrap: false,
  overflow: TextOverflow.ellipsis,
  child: child ?? const SizedBox.shrink(),
);

/// For controls that do not inherit a Material button theme.
class ButtonLabel extends StatelessWidget {
  const ButtonLabel(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );
}

ThemeData diaryTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = dark
      ? const ColorScheme(
          brightness: Brightness.dark,
          primary: Kraft.terracotta,
          onPrimary: Color(0xFFFFF8EE),
          primaryContainer: Kraft.terracottaDeep,
          onPrimaryContainer: Color(0xFFFFDCC9),
          secondary: Kraft.oliveDark,
          onSecondary: Color(0xFF262B0C),
          secondaryContainer: Kraft.oliveDeep,
          onSecondaryContainer: Color(0xFFFFF8EE),
          tertiary: Kraft.indigoDark,
          onTertiary: Color(0xFF14203F),
          tertiaryContainer: Kraft.indigoDeep,
          onTertiaryContainer: Color(0xFFDCE3FA),
          error: Color(0xFFFFB4A6),
          onError: Color(0xFF5C1408),
          errorContainer: Color(0xFF7A2A1B),
          onErrorContainer: Color(0xFFFFDAD3),
          surface: Kraft.paperDark,
          onSurface: Kraft.inkDark,
          onSurfaceVariant: Kraft.inkSoftDark,
          surfaceContainerLowest: Color(0xFF1C1611),
          surfaceContainerLow: Kraft.cardDark,
          surfaceContainer: Color(0xFF2C241B),
          surfaceContainerHigh: Kraft.cardDeepDark,
          surfaceContainerHighest: Color(0xFF453A2D),
          outline: Color(0xFFB09B7E),
          outlineVariant: Kraft.pencilDark,
          inverseSurface: Kraft.inkDark,
          onInverseSurface: Kraft.paperDark,
          inversePrimary: Kraft.terracotta,
          shadow: Colors.black,
          scrim: Colors.black,
          surfaceTint: Colors.transparent,
        )
      : const ColorScheme(
          brightness: Brightness.light,
          primary: Kraft.terracotta,
          onPrimary: Color(0xFFFFF6EC),
          primaryContainer: Kraft.terracottaPale,
          onPrimaryContainer: Color(0xFF4A1A06),
          secondary: Kraft.olive,
          onSecondary: Color(0xFFFBF8E6),
          secondaryContainer: Kraft.olivePale,
          onSecondaryContainer: Color(0xFF2B3110),
          tertiary: Kraft.indigo,
          onTertiary: Color(0xFFF4F5FC),
          tertiaryContainer: Kraft.indigoPale,
          onTertiaryContainer: Color(0xFF16224A),
          error: Color(0xFFA8321F),
          onError: Color(0xFFFFF4F1),
          errorContainer: Color(0xFFF7D3C9),
          onErrorContainer: Color(0xFF4F0F04),
          surface: Kraft.paper,
          onSurface: Kraft.ink,
          onSurfaceVariant: Kraft.inkSoft,
          surfaceContainerLowest: Color(0xFFFFFBF2),
          surfaceContainerLow: Kraft.card,
          surfaceContainer: Color(0xFFF6ECD8),
          surfaceContainerHigh: Kraft.cardDeep,
          surfaceContainerHighest: Color(0xFFEADBBE),
          outline: Color(0xFF6E5843),
          outlineVariant: Kraft.pencil,
          inverseSurface: Kraft.ink,
          onInverseSurface: Kraft.card,
          inversePrimary: Kraft.terracottaDark,
          shadow: Color(0xFF3B2C20),
          scrim: Colors.black,
          surfaceTint: Colors.transparent,
        );

  final typography = Typography.material2021(platform: TargetPlatform.android);
  final body = (dark ? typography.white : typography.black).apply(
    fontFamily: bodyFont,
    bodyColor: colors.onSurface,
    displayColor: colors.onSurface,
  );
  // Nunito is drawn with open spacing of its own: Material's extra tracking
  // makes it look loose.
  const flat = TextStyle(letterSpacing: 0);
  TextStyle hand(double size, {double height = 1.1}) => TextStyle(
    fontFamily: handFont,
    fontSize: size,
    height: height,
    fontWeight: FontWeight.w700,
    color: colors.onSurface,
    letterSpacing: 0,
  );
  final text = body
      .merge(
        const TextTheme(
          bodyLarge: flat,
          bodyMedium: flat,
          bodySmall: flat,
          labelLarge: flat,
          labelMedium: flat,
          labelSmall: flat,
          titleMedium: flat,
          titleSmall: flat,
        ),
      )
      .copyWith(
        displayLarge: hand(64),
        displayMedium: hand(52),
        displaySmall: hand(42),
        headlineLarge: hand(40),
        headlineMedium: hand(34),
        headlineSmall: hand(30),
        titleLarge: hand(28),
        titleMedium: body.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        titleSmall: body.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        labelLarge: body.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      );
  final buttonText = TextStyle(
    fontFamily: bodyFont,
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  final base = ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    fontFamily: bodyFont,
    textTheme: text,
  );

  return base.copyWith(
    splashFactory: UiSounds.splashFactory(base.splashFactory),
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: colors.surfaceContainerLow,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PaperPageTransitionsBuilder(),
        TargetPlatform.iOS: PaperPageTransitionsBuilder(),
        TargetPlatform.linux: PaperPageTransitionsBuilder(),
        TargetPlatform.macOS: PaperPageTransitionsBuilder(),
        TargetPlatform.windows: PaperPageTransitionsBuilder(),
        TargetPlatform.fuchsia: PaperPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: Space.l,
      titleTextStyle: hand(32, height: 1.0),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainer.withValues(
        alpha: dark ? 1 : 0.92,
      ),
      // Solid terracotta with a white icon on kraft; deep terracotta at night.
      indicatorColor: dark ? colors.primaryContainer : colors.primary,
      indicatorShape: SketchBorder(
        side: inkLine(colors, width: 1.1),
        radius: 18,
        wobble: 1.2,
        seed: 3,
      ),
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      height: 76,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 28,
          color: states.contains(WidgetState.selected)
              ? (dark ? colors.onPrimaryContainer : colors.onPrimary)
              : colors.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => hand(18, height: 1).copyWith(
          color: states.contains(WidgetState.selected)
              ? colors.onSurface
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: sketch(colors),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
      minLeadingWidth: 24,
      horizontalTitleGap: Space.l,
      iconColor: colors.onSurfaceVariant,
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLowest.withValues(
        alpha: dark ? 0.4 : 0.7,
      ),
      border: InkInputBorder(borderSide: inkLine(colors, width: 1), seed: 6),
      enabledBorder: InkInputBorder(
        borderSide: inkLine(colors, width: 1),
        seed: 6,
      ),
      disabledBorder: InkInputBorder(
        borderSide: inkLine(
          colors,
          width: 1,
        ).copyWith(color: colors.outline.withValues(alpha: 0.35)),
        seed: 6,
      ),
      focusedBorder: InkInputBorder(
        borderSide: BorderSide(color: colors.accentInk, width: 2),
        seed: 6,
      ),
      errorBorder: InkInputBorder(
        borderSide: BorderSide(color: colors.error, width: 1.3),
        seed: 6,
      ),
      focusedErrorBorder: InkInputBorder(
        borderSide: BorderSide(color: colors.error, width: 2),
        seed: 6,
      ),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          fontFamily: bodyFont,
          color: states.contains(WidgetState.focused)
              ? colors.accentInk
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: buttonText,
        foregroundBuilder: _buttonForeground,
        shape: SketchBorder(
          side: BorderSide(
            color: colors.onSurface.withValues(alpha: 0.55),
            width: 1.2,
          ),
          radius: 14,
          seed: 5,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: buttonText,
        foregroundBuilder: _buttonForeground,
        foregroundColor: colors.onSurface,
        // The same note paper as the cards and plaques beside it.
        backgroundColor: colors.surfaceContainerLow,
        side: inkLine(colors),
        shape: SketchBorder(side: inkLine(colors), radius: 14, seed: 9),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: buttonText,
        foregroundBuilder: _buttonForeground,
        foregroundColor: colors.accentInk,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        shape: const SketchBorder(radius: 20, wobble: 1.2, seed: 2),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      elevation: 1,
      shape: SketchBorder(
        side: BorderSide(
          color: colors.onSurface.withValues(alpha: 0.6),
          width: 1.3,
        ),
        radius: 18,
        seed: 11,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surfaceContainerLow,
      selectedColor: colors.secondaryContainer,
      side: inkLine(colors, width: 1),
      shape: SketchBorder(side: inkLine(colors, width: 1), radius: 10, seed: 4),
      labelStyle: text.labelLarge,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        // Solid terracotta with white words on kraft.
        selectedBackgroundColor: dark
            ? colors.primaryContainer
            : colors.primary,
        selectedForegroundColor: dark
            ? colors.onPrimaryContainer
            : colors.onPrimary,
        foregroundColor: colors.onSurface,
        backgroundColor: colors.surfaceContainerLow.withValues(alpha: 0.6),
        side: inkLine(colors, width: 1.1),
        textStyle: buttonText,
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStatePropertyAll(colors.outline),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: sketch(colors, radius: 22, seed: 17),
      titleTextStyle: hand(30),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: sketch(colors, radius: 12, seed: 23),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: colors.inverseSurface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: text.bodySmall?.copyWith(color: colors.onInverseSurface),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: colors.primary,
      textColor: colors.onPrimary,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.primary,
      linearTrackColor: colors.outlineVariant.withValues(alpha: 0.4),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.inverseSurface,
      contentTextStyle: text.bodyMedium?.copyWith(
        color: colors.onInverseSurface,
      ),
      shape: const SketchBorder(radius: 12, seed: 29),
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant.withValues(alpha: 0.7),
      space: 1,
      thickness: 1,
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
          'Не удалось сохранить изменения. Попробуйте ещё раз.',
          'Could not save changes. Try again.',
        );
  UiSounds.play(UiSound.error);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// A confirmation dialog for an action that removes or replaces data.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
  String? cancel,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: OneLine(Text(title)),
          content: message == null ? null : Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(cancel ?? context.textFor('Отмена', 'Cancel')),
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

/// Built-in practices get their own doodle, custom ones one by their measure.
/// Lessons have none: they are drawn as their number.
Doodle? practiceDoodle(Practice practice) {
  switch (practice.id) {
    case 'guru_sakash':
      return Doodle.sunrise;
    case 'kirtan':
      return Doodle.music;
    case 'lesson_1' ||
        'lesson_2' ||
        'lesson_3' ||
        'lesson_4' ||
        'lesson_5' ||
        'lesson_6':
      return null;
    case 'asanas':
      return Doodle.asanas;
    case 'svadhyaya':
      return Doodle.book;
    case 'self_massage':
      return Doodle.hands;
    case 'kaoshikii':
      return Doodle.kaoshikii;
    case 'tandava':
      return Doodle.tandava;
    case 'guru_puja':
      return Doodle.diya;
    case 'running':
      return Doodle.running;
    case 'swimming':
      return Doodle.swim;
    case 'laughter':
      return Doodle.laugh;
  }
  if (practice.hasTimer) return Doodle.hourglass;
  return switch (practice.metric) {
    PointsSource.kilometers => Doodle.route,
    PointsSource.quantity => Doodle.tally,
    PointsSource.minutes => Doodle.hourglass,
    PointsSource.completion => Doodle.check,
  };
}

/// The practice's doodle, or for a lesson its number written by hand.
class PracticeGlyph extends StatelessWidget {
  const PracticeGlyph(this.practice, {this.size = 24, this.color, super.key});
  final Practice practice;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final doodle = practiceDoodle(practice);
    final tint = color ?? IconTheme.of(context).color;
    if (doodle != null) return DoodleIcon(doodle, size: size, color: tint);
    final number = practice.id.startsWith('lesson_')
        ? practice.id.substring(7)
        : '•';
    // The line box of a handwritten number is taller than the glyph square,
    // so let it overflow instead of being clipped.
    return SizedBox.square(
      dimension: size,
      child: OverflowBox(
        maxWidth: size * 3,
        maxHeight: size * 3,
        child: HandNumber(
          number,
          size: size * 1.25,
          color: tint,
          scaled: false,
        ),
      ),
    );
  }
}

/// A number written in [handFont], centred by its ink rather than its box:
/// Caveat's digits sit to the right of and below the middle of their line.
class HandNumber extends StatelessWidget {
  const HandNumber(
    this.text, {
    required this.size,
    this.color,
    this.scaled = true,
    super.key,
  });

  final String text;
  final double size;
  final Color? color;
  final bool scaled;

  // Measured on Caveat Bold digits, in ems.
  static const _dx = -0.115;
  static const _dy = -0.07;

  @override
  Widget build(BuildContext context) {
    final actual = scaled ? MediaQuery.textScalerOf(context).scale(size) : size;
    return Transform.translate(
      offset: Offset(_dx * actual, _dy * actual),
      child: Text(
        text,
        textAlign: TextAlign.center,
        textScaler: scaled ? null : TextScaler.noScaling,
        style: TextStyle(
          fontFamily: handFont,
          fontWeight: FontWeight.w700,
          fontSize: size,
          height: 1,
          leadingDistribution: TextLeadingDistribution.even,
          color: color,
        ),
      ),
    );
  }
}

/// The standard card: a cream note on kraft paper, traced with ink.
class Sheet extends StatelessWidget {
  const Sheet({
    required this.child,
    this.padding = const EdgeInsets.all(Space.l),
    this.color,
    this.seed = 0,
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: color ?? colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: sketch(colors, seed: seed),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A practice's doodle stamped in a hand-drawn ring.
class PracticeMark extends StatelessWidget {
  const PracticeMark(this.practice, {this.size = 40, super.key});
  final Practice practice;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    // The same neutral stamp as an unlogged practice on Today.
    return Material(
      color: colors.surfaceContainerHighest,
      shape: SketchBorder(
        side: inkLine(colors, width: 1.1),
        radius: size / 2,
        wobble: 1,
        seed: practice.id.hashCode % 50,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: PracticeGlyph(
            practice,
            size: size * 0.62,
            color: dark ? colors.onSecondaryContainer : colors.onSurfaceVariant,
          ),
        ),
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
        // Practice names may run to several lines; the lines sit close.
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(height: 0.95),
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
          // On a small screen with large text both shrink to one line
          // rather than breaking a word.
          Expanded(
            child: Semantics(
              header: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: handFont,
                    fontWeight: FontWeight.w700,
                    fontSize: 23,
                    height: 1.1,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
          if (trailing case final trailing?)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: trailing,
              ),
            ),
        ],
      ),
    );
  }
}

/// Primary actions pinned to the bottom of a screen.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({
    required this.children,
    this.above,
    this.leading,
    super.key,
  });

  final List<Widget> children;
  final Widget? above;
  final Widget? leading;

  // The bar keeps a gap of its own above the phone's navigation bar (the
  // two add up, so the buttons never sit right on it), and a Scaffold leaves
  // it under the keyboard, so it is lifted by the keyboard's height to keep
  // Save reachable while a field is edited.
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.l + media.padding.left,
        Space.s,
        Space.l + media.padding.right,
        media.viewInsets.bottom + media.padding.bottom + Space.l,
      ),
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
            children: [
              ?leading,
              for (final child in children) Expanded(child: child),
            ],
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.doodle,
    required this.title,
    this.detail,
    this.action,
    super.key,
  });

  final Doodle doodle;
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
          DoodleIcon(doodle, size: 72, color: theme.colorScheme.accentInk),
          const SizedBox(height: Space.m),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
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
        doodle: Doodle.speech,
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

/// The colour of a regularity coefficient (1–10): terracotta red for many
/// missed days, through ochre, to olive green for an unbroken run. Inks of
/// the kraft palette, lighter on the dark paper.
Color regularityColor(int coefficient, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final red = dark ? const Color(0xFFE27A5C) : const Color(0xFFB8432B);
  final ochre = dark ? const Color(0xFFE3B85C) : const Color(0xFFC4922A);
  final green = dark ? const Color(0xFFA7BF63) : const Color(0xFF6B8A2C);
  final t = ((coefficient - 1) / 9).clamp(0.0, 1.0);
  return t < 0.5
      ? Color.lerp(red, ochre, t * 2)!
      : Color.lerp(ochre, green, (t - 0.5) * 2)!;
}

/// A heading kept to one line: on a small screen or with large text it
/// shrinks a little instead of wrapping or being cut.
class OneLine extends StatelessWidget {
  const OneLine(
    this.child, {
    this.alignment = AlignmentDirectional.centerStart,
    super.key,
  });

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child);
}
