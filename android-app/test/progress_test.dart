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
}) => DiaryEntry({
  'id': 1,
  'practice_id': practice,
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

void main() {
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
      PointsChartPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('progress-plot')),
                  )
                  .painter!
              as PointsChartPainter;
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
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Второй урок').last);
      await tester.pumpAndSettle();
      expect(find.text('9 очков'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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
