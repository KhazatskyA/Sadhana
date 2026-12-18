import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/composite_practice.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/main.dart';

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
  bool paused = false;
  final timerCalls = <String>[];
  final savedAlarms = <Map>[];
  List<Object> alarmPractices = ['custom_plan'];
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
              'practiceIds': alarmPractices,
            },
          ];
        case 'savePracticeAlarm':
          savedAlarms.add(call.arguments as Map);
          alarmPractices = [
            for (final p in (call.arguments as Map)['practices'] as List)
              (p as Map)['id'] as String,
          ];
          return [
            {
              'id': 'alarm',
              'minute': 480,
              'weekdays': 127,
              'enabled': true,
              'practiceIds': alarmPractices,
            },
          ];
        case 'entries':
          return entries;
        case 'save':
          final row = entries.firstWhere(
            (e) => e['id'] == (call.arguments as Map)['id'],
          );
          row.addAll({...call.arguments as Map}..remove('id'));
          return null;
        case 'days':
          return [];
        case 'progress':
          return {'entries': entries, 'schedules': {}};
        case 'practiceEntries':
          return entries;
        case 'savePractice':
          final args = call.arguments as Map;
          final id = args['id'] as String? ?? 'custom_new';
          final saved = {...args, 'id': id};
          if (id == 'custom_plan') practice = saved;
          return saved;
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
          return 'one';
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
                  'paused': paused,
                  'startedWall': DateTime.now().millisecondsSinceEpoch,
                  'steps': [
                    for (final step in plan)
                      {'seconds': step.seconds, 'open': false},
                  ],
                };
        case 'start':
          start = call.arguments as Map;
          elapsed = 0;
          return null;
        case 'elapsed':
          return elapsed;
        case 'pause' || 'resume' || 'next':
          timerCalls.add(call.method);
          paused = call.method == 'pause';
          return null;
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
  testWidgets('repeated steps override intervals independently before start', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester, language: 'ru');
    await tester.tapVisible(find.byTooltip('Открыть занятие'));
    for (final (step, seconds) in [(1, 5), (2, 0), (3, 8)]) {
      await tester.tapVisible(find.byTooltip('Тики этапа $step'));
      await tester.tapVisible(find.text('Тики этапа'));
      if (seconds > 0) {
        await pickNumber(tester, 'Интервал тиков', {
          'whole-2': 0,
          'whole-1': seconds,
        }, done: 'Готово');
      }
      await tester.tapVisible(find.text('Сохранить'));
    }
    expect((diary.practice!['steps'] as List).map((s) => s['tickSeconds']), [
      5,
      0,
      8,
    ]);
    await tester.tapVisible(find.text('Начать'));
    expect((diary.start!['steps'] as List).map((s) => s['intervalSeconds']), [
      5,
      null,
      8,
    ]);
    expect(find.byTooltip('Тики этапа 1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('positions and performed time follow the clock, open steps wait', () {
    final steps = [for (final step in plan) SessionStep(step.seconds)];
    expect(sessionPosition(steps, 0), (index: 0, offset: 0));
    expect(sessionPosition(steps, 61), (index: 1, offset: 60));
    expect(sessionPosition(steps, 900), (index: 3, offset: 360));
    expect(performedSeconds(steps, 91), [60, 31, null]);
    expect(performedSeconds(steps, 900), [60, 180, 120]);
    expect(performedSeconds(steps, null), [60, 180, 120]);
    final open = [const SessionStep(60), const SessionStep(0, open: true)];
    expect(sessionPosition(open, 5000), (index: 1, offset: 60));
  });

  testWidgets('today shows the session and the schedule tab lists it', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester, mixed: true);
    expect(find.text('Schedule'), findsWidgets);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('Guru Sakash'), findsOneWidget);
    // Entries start folded.
    expect(
      find.text('No entries today. Tap “+” next to a practice to log it.'),
      findsNothing,
    );
    await tester.tapVisible(find.text('Today’s entries'));
    expect(
      find.text('No entries today. Tap “+” next to a practice to log it.'),
      findsOneWidget,
    );
    await tester.tapVisible(find.text('Schedule').last);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('New session'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('old reminders of single practices become a session', (
    tester,
  ) async {
    final diary = _Diary()..alarmPractices = ['guru_sakash'];
    await diary.open(tester, mixed: true);
    expect(diary.savedAlarms.single['practices'], [
      {'id': 'custom_new', 'ru': 'Занятие 8:00', 'en': 'Session 8:00'},
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a session runs, pauses, saves itself rated 5 and edits', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester, language: 'ru');
    await tester.tapVisible(find.byTooltip('Открыть занятие'));
    await tester.tapVisible(find.text('Начать'));
    expect(diary.start!['russian'], true);
    expect(diary.start!['steps'][1]['title'], 'Четвёртый урок');
    expect(diary.start!['steps'][1]['intervalSeconds'], 30);
    expect(find.text('01:00'), findsOneWidget);
    await tester.tapVisible(find.text('Пауза'));
    expect(diary.timerCalls, ['pause']);
    await tester.tapVisible(find.text('Продолжить'));
    expect(diary.timerCalls, ['pause', 'resume']);
    diary.elapsed = 62;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('02:58'), findsOneWidget);
    diary.elapsed = 360;
    diary.announced = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Итог занятия'), findsOneWidget);
    expect(diary.entries.map((e) => e['practice_id']), [
      'kirtan',
      'lesson_4',
      'kirtan',
    ]);
    final firstMinute = diary.entries.first['start_minute'] as int;
    expect(diary.entries.map((e) => e['start_minute']), [
      firstMinute,
      (firstMinute + 1) % 1440,
      (firstMinute + 4) % 1440,
    ]);
    expect(diary.entries.map((e) => e['rating']), [5, 5, 5]);
    expect(diary.entries.map((e) => e['duration_seconds']), [60, 180, 120]);
    await tester.tapVisible(find.text('Четвёртый урок'));
    await tester.tapVisible(find.text('Время начала'));
    Navigator.pop(
      tester.element(find.byType(TimePickerDialog)),
      const TimeOfDay(hour: 8, minute: 5),
    );
    await tester.pumpAndSettle();
    await tester.tapVisible(find.bySemanticsLabel(RegExp(r'^Оценка 9 из 9')));
    await tester.tapVisible(find.text('Готово').last);
    expect(diary.entries[1]['rating'], 9);
    expect(diary.entries[1]['start_minute'], 485);
    await tester.tapVisible(find.text('Готово'));
    expect(find.text('Итог занятия'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('logging without the timer saves the plan for yesterday', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester);
    await tester.tapVisible(find.byTooltip('Go to yesterday'));
    await tester.tapVisible(find.byTooltip('Log the session'));
    expect(find.text('Session summary'), findsOneWidget);
    expect(diary.entries.map((e) => e['duration_seconds']), [60, 180, 120]);
    expect(diary.entries.map((e) => e['day']).toSet(), {
      dayKey(previousDay(calendarDay(DateTime.now()))),
    });
    expect(diary.entries.every((e) => e['measured'] == 0), true);
    expect(diary.start, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
