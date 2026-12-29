import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/points_settings.dart';
import 'package:sadhana/progress_screen.dart';

import 'picker_helpers.dart';

DiaryEntry entry(
  String practice, {
  String day = '2026-11-20',
  int rating = 9,
  int? seconds,
  double? km,
  String? compositeId,
}) => DiaryEntry({
  'id': 1,
  'practice_id': practice,
  'composite_id': compositeId,
  'day': day,
  'saved_at': 0,
  'offset_minutes': 0,
  'rating': rating,
  'duration_seconds': seconds,
  'distance_km': km,
});

Widget app(Widget child) => MaterialApp(
  locale: const Locale('ru'),
  supportedLocales: const [Locale('ru'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: child),
);

ProgressChartPainter chart(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(find.byKey(const ValueKey('progress-plot')))
            .painter!
        as ProgressChartPainter;

void main() {
  test(
    'daily minutes include each recorded step once and skip missing time',
    () {
      final entries = [
        entry('kirtan', seconds: 600),
        entry('kirtan', seconds: 900, compositeId: 'morning'),
        entry('lesson_2', seconds: 1200, compositeId: 'morning'),
        entry('running', km: 5, day: '2026-11-19'),
        entry('asanas', seconds: 1800, day: '2026-11-18', rating: 1),
      ];
      expect(dailyMinutes(entries), {'2026-11-20': 45, '2026-11-18': 30});
      expect(dailyMinutes(entries, practiceId: 'kirtan'), {'2026-11-20': 25});
      expect(dailyMinutes(entries, practiceId: 'morning'), {'2026-11-20': 35});
    },
  );

  test('default formulas use rounded inputs and round points per entry', () {
    int points(DiaryEntry e) =>
        practicesById[e.practiceId]!.defaultFormula.points(e);
    expect(points(entry('lesson_2', rating: 8)), 8);
    expect(points(entry('kirtan', seconds: 29)), 0);
    expect(points(entry('kirtan', seconds: 30)), 1);
    expect(points(entry('kirtan', seconds: 90)), 2);
    expect(points(entry('lesson_4', seconds: 600)), 9);
    expect(points(entry('running', km: 2.5, rating: 8)), 12);
    expect(points(entry('swimming', km: 0.5, rating: 8)), 16);
    expect(points(entry('kirtan')), 0);
    expect(points(entry('running')), 0);
    expect(points(entry('lesson_2', rating: 0)), 0);
    expect(
      dailyPoints([
        entry('kirtan', seconds: 40),
        entry('kirtan', seconds: 40),
        entry('running', km: 2.5, rating: 8),
        entry('lesson_2', day: '2026-11-19'),
      ], const {}),
      {'2026-11-20': 14, '2026-11-19': 9},
    );
    expect(
      dailyPoints(
        [entry('lesson_2'), entry('running', km: 2)],
        {
          'lesson_2': const PointsFormula(
            source: PointsSource.completion,
            coefficient: 2.5,
          ),
        },
        practiceId: 'lesson_2',
      ),
      {'2026-11-20': 23},
    );
  });

  test('formula preferences remain compatible with existing installations', () {
    expect(DiaryPreferences({'active': [], 'interval': 30}).formulas, isEmpty);
    final preferences = DiaryPreferences({
      'active': [],
      'interval': 30,
      'formulas': {
        'running': {'source': 'kilometers', 'coefficient': 3.25},
      },
    });
    expect(
      preferences.formulas['running']!.points(entry('running', km: 2)),
      59,
    );
  });

  test(
    'regularity counts past misses and one completion per scheduled day',
    () {
      final entries = [
        entry('lesson_2', day: '2026-11-01'),
        entry('lesson_2', day: '2026-11-16'),
        entry('lesson_2', day: '2026-11-16'),
        entry('laughter', day: '2026-11-16'),
      ];
      final regularity = PracticeRegularity(
        DateTime.utc(2026, 11, 17),
        entries,
        {
          '2026-11-02': {'lesson_2': 127, 'laughter': 4},
        },
      );
      expect(regularity.current, {'lesson_2': 2, 'laughter': 3});
      expect(regularity.forEntries, {('lesson_2', '2026-11-16'): 2});
      expect(dailyPoints(entries, {}, regularity: regularity.forEntries), {
        '2026-11-01': 9,
        '2026-11-16': 13,
      });

      final beforeCompletion = PracticeRegularity(
        DateTime.utc(2026, 11, 16),
        [],
        {
          '2026-11-02': {'lesson_2': 127},
        },
      );
      expect(beforeCompletion.current, {'lesson_2': 1});
    },
  );

  test('pausing a schedule preserves its past and stops counting misses', () {
    final schedules = {
      '2026-12-01': {'lesson_2': 127},
      '2026-12-03': <String, int>{},
      '2026-12-07': {'lesson_2': 1},
    };
    final entries = [
      entry('lesson_2', day: '2026-12-05'),
      entry('lesson_2', day: '2026-12-07'),
      entry('lesson_2', day: '2026-12-08'),
      entry('lesson_2', day: '2026-12-14', rating: 0),
      entry('lesson_2', day: '2026-12-21'),
    ];
    final regularity = PracticeRegularity(
      DateTime.utc(2026, 12, 21),
      entries,
      schedules,
    );
    expect(regularity.current, {'lesson_2': 6});
    expect(regularity.forEntries, {
      ('lesson_2', '2026-12-07'): 4,
      ('lesson_2', '2026-12-14'): 5,
      ('lesson_2', '2026-12-21'): 6,
    });
    final paused = PracticeRegularity(
      DateTime.utc(2026, 12, 5),
      entries,
      schedules,
    );
    expect(paused.current, isEmpty);
    expect(paused.forEntries, isEmpty);
  });

  test('regularity starts in the middle and stops rising at one', () {
    final schedules = {
      '2026-12-01': {'lesson_2': 127},
    };
    final firstDay = DateTime.utc(2026, 12, 1);
    final nextDay = DateTime.utc(2026, 12, 2);
    expect(PracticeRegularity(firstDay, [], schedules).current, {
      'lesson_2': 5,
    });
    expect(PracticeRegularity(nextDay, [], schedules).current, {'lesson_2': 4});

    final entries = [
      for (var day = 0; day < 7; day++)
        entry('lesson_2', day: dayKey(firstDay.add(Duration(days: day)))),
    ];
    final streak = PracticeRegularity(
      DateTime.utc(2026, 12, 7),
      entries,
      schedules,
    );
    expect(streak.forEntries.values, [6, 7, 8, 9, 10, 10, 10]);
    expect(streak.current, {'lesson_2': 10});
  });

  test('regularity multiplies raw points before rounding', () {
    const formula = PointsFormula(
      source: PointsSource.completion,
      coefficient: 0.5,
    );
    expect(formula.points(entry('lesson_2', rating: 3), regularity: 3), 0);
    const larger = PointsFormula(
      source: PointsSource.completion,
      coefficient: 5,
    );
    expect(larger.points(entry('lesson_2'), regularity: 7), 32);
  });

  test('horizontal viewport anchors pinch and clamps history', () {
    final viewport = ProgressViewport(100);
    expect(viewport.start, 93);
    expect(viewport.span, 7);
    viewport.transform(
      initialStart: 93,
      initialSpan: 7,
      initialFocal: 0.5,
      focal: 0.5,
      horizontalScale: 2,
    );
    expect(viewport.span, 3.5);
    expect(viewport.start, 94.75);
    viewport.transform(
      initialStart: 93,
      initialSpan: 7,
      initialFocal: 0.5,
      focal: 100,
      horizontalScale: 0.01,
    );
    expect(viewport.span, 100);
    expect(viewport.start, 0);
    viewport.reset();
    expect(viewport.start, 93);
  });

  testWidgets(
    'all practices initially, filters, pinch and fixed vertical scale',
    (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          ProgressScreen(
            day: DateTime.utc(2026, 11, 20),
            entries: [
              entry('lesson_2'),
              entry('running', km: 2),
              entry('running', day: '2026-10-01', km: 20),
            ],
            formulas: const {},
          ),
        ),
      );
      expect(find.text('Все практики'), findsOneWidget);
      expect(find.text('18 очков'), findsOneWidget);
      ProgressChartPainter painter() => chart(tester);
      expect(painter().span, 7);
      final ceiling = painter().ceiling;
      final center = tester.getCenter(
        find.byKey(const ValueKey('progress-chart')),
      );
      final left = await tester.startGesture(
        center - const Offset(60, 0),
        pointer: 1,
      );
      final right = await tester.startGesture(
        center + const Offset(60, 0),
        pointer: 2,
      );
      await tester.pump();
      await left.moveBy(const Offset(40, 0));
      await right.moveBy(const Offset(-40, 0));
      await tester.pump();
      expect(painter().span, greaterThan(7));
      expect(painter().ceiling, ceiling);
      await left.up();
      await right.up();
      await tester.tap(find.text('7 дней'));
      await tester.pump();
      expect(painter().span, 7);
      await tester.tap(find.text('Все практики'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Второй урок').last);
      await tester.pumpAndSettle();
      expect(find.text('9 очков'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('time chart shows daily durations and the visible period total', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ProgressScreen(
          day: DateTime.utc(2026, 11, 20),
          entries: [
            entry('kirtan', seconds: 45 * 60),
            entry('asanas', seconds: 30 * 60),
            entry('lesson_2'),
            entry('kirtan', seconds: 15 * 60, day: '2026-11-18'),
            entry('kirtan', seconds: 60 * 60, day: '2026-11-10'),
          ],
          formulas: const {},
        ),
      ),
    );
    await tester.tap(find.text('Время'));
    await tester.pumpAndSettle();
    expect(find.text('1 ч 30 мин'), findsOneWidget);
    expect(chart(tester).values, [60, 0, 0, 0, 0, 0, 0, 0, 15, 0, 75]);
    expect(chart(tester).numberLabel(75), '1:15');
    expect(chart(tester).numberLabel(5), '0:05');
    await tester.tap(find.text('Всё время'));
    await tester.pumpAndSettle();
    expect(find.text('2 ч 30 мин'), findsOneWidget);
    await tester.tap(find.text('Все практики'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Второй урок').last);
    await tester.pumpAndSettle();
    expect(find.text('0 ч 0 мин'), findsOneWidget);
    expect(chart(tester).emptyLabel, 'Время пока не записано');
    await tester.tap(find.text('Очки'));
    await tester.pumpAndSettle();
    expect(find.text('9 очков'), findsOneWidget);
    expect(chart(tester).span, 11);
  });

  testWidgets('coefficient is chosen with decimal wheels and restores source', (
    tester,
  ) async {
    PointsFormula? saved;
    await tester.pumpWidget(
      app(
        PointsSettingsScreen(
          practice: practicesById['kirtan']!,
          initial: const PointsFormula(
            source: PointsSource.completion,
            coefficient: 5,
          ),
          onSave: (formula) async => saved = formula,
        ),
      ),
    );
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('По умолчанию'));
    await tester.pump();
    expect(find.text('Минуты'), findsOneWidget);
    await pickNumber(tester, 'Коэффициент', {
      'decimal-fraction': 3,
    }, done: 'Готово');
    await tester.ensureVisible(find.text('Сохранить'));
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(saved?.source, PointsSource.minutes);
    expect(saved?.coefficient, 0.3);
  });
}
