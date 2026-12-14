import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/composite_practice.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/rating_picker.dart';

import 'picker_helpers.dart';

const plan = [
  PracticeStep('kirtan', 60),
  PracticeStep('lesson_4', 180),
  PracticeStep('kirtan', 120),
];

class _Diary {
  final entries = <Map>[];
  Map? start;
  int? elapsed;
  bool announced = false;
  Map? practice = {
    'id': 'custom_plan',
    'ru': 'Утро',
    'en': 'Morning',
    'timed': true,
    'supportsTicks': false,
    'ticksByDefault': false,
    'source': 'completion',
    'coefficient': 0.0,
    'archived': false,
    'steps': plan.map((step) => step.toMap()).toList(),
  };

  Future<void> open(
    WidgetTester tester, {
    String language = 'en',
    bool mixed = false,
  }) async {
    tester.view.physicalSize = const Size(390, 870);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    const alarms = MethodChannel('dev.sadhana.diary/alarms');
    messenger.setMockMethodCallHandler(
      alarms,
      (call) async => call.method == 'permissions'
          ? {'exact': true, 'notifications': true}
          : false,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(alarms, null));
    const db = MethodChannel('dev.sadhana.diary/database');
    const timer = MethodChannel('dev.sadhana.diary/timer');
    messenger.setMockMethodCallHandler(db, (call) async {
      switch (call.method) {
        case 'preferences':
          return {
            'active': [
              if (mixed) 'guru_sakash',
              if (practice != null) 'custom_plan',
            ],
            'catalog': [?practice],
            'language': language,
          };
        case 'practiceAlarms':
          return [
            {
              'id': 'alarm',
              'minute': 480,
              'weekdays': 127,
              'enabled': true,
              'practiceIds': ['guru_sakash', 'custom_plan'],
            },
          ];
        case 'days':
          return [];
        case 'progress':
          return {'entries': entries, 'schedules': {}};
        case 'practiceEntries':
          return entries;
        case 'savePractice':
          return practice = {...call.arguments as Map, 'id': 'custom_plan'};
        case 'saveComposite':
          expect(call.arguments['practiceId'], 'custom_plan');
          for (final row in call.arguments['entries'] as List) {
            entries.add({
              ...row as Map,
              'id': entries.length + 1,
              'day': row['day'] ?? dayKey(calendarDay(DateTime.now())),
              'saved_at': 0,
              'offset_minutes': 0,
              'measured': row['measured'] == true ? 1 : 0,
              'composite_id': 'custom_plan',
              'run_id': 'one',
            });
          }
          return null;
      }
      throw UnimplementedError(call.method);
    });
    messenger.setMockMethodCallHandler(timer, (call) async {
      switch (call.method) {
        case 'session':
          return elapsed == null
              ? null
              : {
                  'practiceId': 'custom_plan',
                  'elapsed': elapsed,
                  'announced': announced,
                };
        case 'start':
          start = call.arguments as Map;
          elapsed = 0;
          return null;
        case 'elapsed':
          return elapsed;
        case 'finish':
          final result = elapsed;
          elapsed = null;
          return result;
      }
      throw UnimplementedError(call.method);
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(db, null);
      messenger.setMockMethodCallHandler(timer, null);
    });
    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
  }
}

extension on WidgetTester {
  Future<void> tapVisible(Finder finder) async {
    await ensureVisible(finder);
    await pumpAndSettle();
    await tap(finder);
    await pumpAndSettle();
  }
}

void main() {
  test('stopping at a boundary never adds a future step', () {
    expect(performedSteps(plan, 60).single.seconds, 60);
    expect(performedSteps(plan, 91).last.seconds, 31);
    expect(performedSteps(plan, 900).map((s) => s.seconds), [60, 180, 120]);
    expect(performedSteps(plan, null), plan);
  });

  testWidgets(
    'sets come first on both days, in the catalog, progress and alarms',
    (tester) async {
      await _Diary().open(tester, mixed: true);
      void expectSetFirst() {
        expect(
          tester.getTopLeft(find.text('Morning')).dy,
          lessThan(tester.getTopLeft(find.text('Guru Sakash')).dy),
        );
      }

      expectSetFirst();
      await tester.tapVisible(find.byTooltip('Go to yesterday'));
      expectSetFirst();
      await tester.tapVisible(find.text('Edit list'));
      expectSetFirst();
      await tester.tapVisible(find.byType(BackButton));
      await tester.tapVisible(find.text('Progress'));
      await tester.tapVisible(find.text('All practices'));
      expectSetFirst();
      await tester.tapVisible(find.text('Morning'));
      await tester.tapVisible(find.text('More'));
      await tester.tapVisible(find.text('Alarms'));
      await tester.tapVisible(find.text('Every day\nMorning, Guru Sakash'));
      await tester.scrollUntilVisible(
        find.text('Morning'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expectSetFirst();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'catalog creates numbered, reorderable timed steps with repeats',
    (tester) async {
      final diary = _Diary()..practice = null;
      await diary.open(tester);
      await tester.tapVisible(find.text('Choose practices'));
      await tester.tapVisible(find.text('Add practice'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'English name'),
        'Morning',
      );
      await tester.tapVisible(find.text('Composite practice'));
      for (final title in ['Kirtan', 'Guru Sakash', 'Kirtan']) {
        await tester.tapVisible(find.text('Add step'));
        expect(find.text('Second Lesson'), findsNothing);
        await tester.tapVisible(find.text(title));
        if (find.text('1. Kirtan').evaluate().isNotEmpty &&
            numberField('Duration').evaluate().length == 1) {
          await pickNumber(tester, 'Duration', {'whole-1': 2});
        }
      }
      await tester.tapVisible(find.byTooltip('Move down').first);
      expect(find.text('1. Guru Sakash'), findsOneWidget);
      await tester.tapVisible(find.text('Save'));
      expect(diary.practice!['steps'], [
        {'practiceId': 'guru_sakash', 'seconds': 300},
        {'practiceId': 'kirtan', 'seconds': 120},
        {'practiceId': 'kirtan', 'seconds': 300},
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Russian timer waits for speech and saves the adjusted steps once',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester, language: 'ru');
      await tester.tapVisible(find.byTooltip('Открыть таймер'));
      await tester.tapVisible(find.text('Старт'));
      expect(diary.start!['russian'], true);
      expect(diary.start!['steps'][1]['title'], 'Четвёртый урок');
      expect(diary.start!['steps'][1]['intervalSeconds'], 30);
      expect(find.text('01:00'), findsOneWidget);
      diary.elapsed = 62;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('02:58'), findsOneWidget);
      diary.elapsed = 360;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Сохранить'), findsNothing);
      diary.announced = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(RatingPicker), findsNWidgets(3));
      for (final label in [
        'Ужасно',
        'Плохо',
        'Нормально',
        'Хорошо',
        'Отлично',
      ]) {
        expect(find.text(label), findsNWidgets(3));
      }
      await tester.tapVisible(find.text('Отлично').first);
      await tester.tapVisible(find.text('Плохо').last);
      await tester.tapVisible(numberField('Длительность').first);
      await setWheel(tester, 'whole-1', 4);
      await tester.tapVisible(find.text('Готово'));
      await tester.tapVisible(find.text('Сохранить'));
      expect(diary.entries.map((e) => e['practice_id']), [
        'kirtan',
        'lesson_4',
        'kirtan',
      ]);
      expect(diary.entries.map((e) => e['rating']), [9, 5, 3]);
      expect(diary.entries.map((e) => e['duration_seconds']), [240, 180, 120]);
      expect(find.bySemanticsLabel('Выполнений сегодня — 1'), findsOneWidget);
      final entries = diary.entries.map((row) => DiaryEntry(row));
      expect(
        dailyPoints(entries, {}),
        dailyPoints(entries, {}, practiceId: 'custom_plan'),
      );
      await tester.tapVisible(find.byTooltip('Записи практики'));
      await tester.tapVisible(find.byKey(const ValueKey(2)));
      expect(find.text('Четвёртый урок'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'restored timer stops early, back requires confirmation, keeps draft',
    (tester) async {
      final diary = _Diary()..elapsed = 96;
      await diary.open(tester);
      expect(find.text('02:24'), findsOneWidget);
      await tester.tapVisible(find.text('Stop'));
      expect(find.byType(RatingPicker), findsNWidgets(2));
      await tester.tapVisible(find.text('Bad').last);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard this session?'), findsOneWidget);
      await tester.tapVisible(find.widgetWithText(TextButton, 'Cancel'));
      await tester.tapVisible(find.text('Save'));
      expect(diary.entries.map((e) => e['duration_seconds']), [60, 60]);
      expect(diary.entries.map((e) => e['rating']), [5, 3]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'manual logging and cancellation respect yesterday and never start a timer',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester);
      await tester.tapVisible(find.byTooltip('Go to yesterday'));
      await tester.tapVisible(find.byTooltip('Log practice'));
      await tester.tapVisible(find.text('Cancel'));
      await tester.tapVisible(find.text('Discard'));
      expect(diary.entries, isEmpty);
      await tester.tapVisible(find.byTooltip('Log practice'));
      await tester.tapVisible(find.text('Save'));
      expect(diary.entries.map((e) => e['duration_seconds']), [60, 180, 120]);
      expect(diary.entries.map((e) => e['day']).toSet(), {
        dayKey(previousDay(calendarDay(DateTime.now()))),
      });
      expect(diary.entries.every((e) => e['measured'] == 0), true);
      expect(diary.start, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'cancelling a running timer requires confirmation on a narrow phone',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester);
      tester.view.physicalSize = const Size(350, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.tapVisible(find.byTooltip('Open timer'));
      await tester.tapVisible(find.text('Start'));
      expect(diary.start!['russian'], false);
      expect(diary.start!['steps'][1]['title'], 'Fourth Lesson');
      await tester.tapVisible(find.text('Cancel'));
      await tester.tapVisible(find.widgetWithText(TextButton, 'Cancel'));
      expect(diary.elapsed, isNotNull);
      await tester.tapVisible(find.text('Cancel'));
      await tester.tapVisible(find.text('Discard'));
      expect(diary.elapsed, isNull);
      expect(diary.entries, isEmpty);
      await tester.tapVisible(find.byTooltip('Log practice'));
      await tester.tapVisible(find.text('Excellent').first);
      await tester.tapVisible(find.text('Save'));
      expect(diary.entries.first['rating'], 9);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
