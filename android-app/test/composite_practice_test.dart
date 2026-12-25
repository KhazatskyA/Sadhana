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
  List<Map> timerSteps = [];
  int? elapsed;
  bool announced = false;
  bool failSave = false;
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
          if (alarmPractices.isEmpty) return [];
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
          if (failSave) throw PlatformException(code: 'storage');
          if (call.arguments['updatedPlan'] case final Map updated) {
            practice = updated;
          }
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
                  'steps': timerSteps,
                };
        case 'start':
          start = call.arguments as Map;
          timerSteps = [
            for (final row in start!['steps']) {...row as Map},
          ];
          elapsed = 0;
          return null;
        case 'elapsed':
          return elapsed;
        case 'next' || 'completeStep':
          final index = call.arguments['step'] as int;
          final offset = timerSteps
              .take(index)
              .fold<int>(0, (total, step) => total + (step['seconds'] as int));
          timerSteps[index].addAll({
            'seconds': elapsed! - offset,
            'open': false,
            'skipped': call.method == 'next',
          });
          return null;
        case 'pause' || 'resume':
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
  Future<void> changePlannedDuration() async {
    await tapVisible(find.text('Четвёртый урок'));
    await pickNumber(this, 'Длительность', {'whole-1': 6}, commit: false);
    await tapVisible(find.text('Готово').last);
    await tapVisible(find.byType(CheckboxListTile));
  }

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

  testWidgets('a completed timer waits for edits and explicit save', (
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
    expect(diary.elapsed, isNull);
    expect(diary.entries, isEmpty);
    expect(find.text('Отмена'), findsOneWidget);
    expect(find.byTooltip('Ещё действия'), findsNothing);
    await tester.tapVisible(find.text('Четвёртый урок'));
    await tester.tapVisible(find.text('Время начала'));
    Navigator.pop(
      tester.element(find.byType(TimePickerDialog)),
      const TimeOfDay(hour: 8, minute: 5),
    );
    await tester.pumpAndSettle();
    await tester.tapVisible(find.bySemanticsLabel(RegExp(r'^Оценка 9 из 9')));
    await tester.tapVisible(find.text('Готово'));
    expect(diary.entries, isEmpty);
    await tester.tapVisible(find.text('Сохранить'));
    expect(diary.entries.every((e) => e['measured'] == 1), isTrue);
    expect(diary.entries.map((e) => e['practice_id']), [
      'kirtan',
      'lesson_4',
      'kirtan',
    ]);
    final firstMinute = diary.entries.first['start_minute'] as int;
    expect(diary.entries.map((e) => e['start_minute']), [
      firstMinute,
      485,
      (firstMinute + 4) % 1440,
    ]);
    expect(diary.entries.map((e) => e['rating']), [5, 9, 5]);
    expect(diary.entries.map((e) => e['duration_seconds']), [60, 180, 120]);
    expect(find.text('Итог занятия'), findsNothing);
    await tester.tapVisible(find.text('Утро'));
    expect(find.byTooltip('Записи занятия'), findsOneWidget);
    await tester.tapVisible(find.byTooltip('Записи занятия'));
    expect(find.textContaining('Четвёртый урок · '), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Next can finish timed steps early, including a very short step',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester, language: 'ru');
      await tester.tapVisible(find.byTooltip('Открыть занятие'));
      await tester.tapVisible(find.text('Начать'));
      diary.elapsed = 12;
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Отмена'));
      expect(find.text('00:48'), findsOneWidget);
      expect(diary.timerSteps.first['seconds'], 60);
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Завершить досрочно'));
      expect(find.text('03:00'), findsOneWidget);
      diary.elapsed = 112;
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Завершить досрочно'));
      expect(find.text('02:00'), findsOneWidget);
      diary.elapsed = 150;
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Пропустить'));
      diary.announced = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .map((box) => box.value),
        [true, true, false],
      );
      expect(diary.entries, isEmpty);
      await tester.tapVisible(find.text('Сохранить'));
      expect(diary.entries.map((e) => e['practice_id']), [
        'kirtan',
        'lesson_4',
      ]);
      expect(diary.entries.map((e) => e['duration_seconds']), [0, 120]);
      expect(diary.entries.map((e) => e['measured']), [1, 1]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the Next menu closes when the timer moves to the next step', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester);
    await tester.tapVisible(find.byTooltip('Open session'));
    await tester.tapVisible(find.text('Start'));
    await tester.tapVisible(find.text('Next'));
    expect(find.text('Finish early'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    diary.elapsed = 60;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Skip'), findsNothing);
    expect(find.text('03:00'), findsOneWidget);
    expect(diary.timerSteps[1]['seconds'], 180);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'immediate and later skips survive reopening and leave the last repeat checked',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester, language: 'ru');
      await tester.tapVisible(find.byTooltip('Открыть занятие'));
      await tester.tapVisible(find.text('Начать'));
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Пропустить'));
      expect(find.text('Пропущено'), findsOneWidget);
      expect(find.text('03:00'), findsOneWidget);
      diary.elapsed = 75;
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Пропустить'));
      expect(find.text('Пропущено'), findsNWidgets(2));
      expect(find.text('02:00'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tapVisible(find.byTooltip('Открыть занятие'));
      expect(find.text('Пропущено'), findsNWidgets(2));
      diary.elapsed = 195;
      diary.announced = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final boxes = find.byType(Checkbox);
      expect(tester.widgetList<Checkbox>(boxes).map((box) => box.value), [
        false,
        false,
        true,
      ]);
      expect(find.text('2 мин'), findsOneWidget);
      await tester.tapVisible(find.text('Сохранить'));
      expect(diary.entries.single['practice_id'], 'kirtan');
      expect(diary.entries.single['duration_seconds'], 120);
      expect(diary.entries.single['measured'], 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'open steps can be completed and a skipped last step can be restored',
    (tester) async {
      final diary = _Diary();
      diary.practice!['steps'] = [
        for (final step in plan) step.withSeconds(0).toMap(),
      ];
      await diary.open(tester, language: 'ru');
      await tester.tapVisible(find.byTooltip('Открыть занятие'));
      await tester.tapVisible(find.text('Начать'));
      diary.elapsed = 10;
      expect(find.text('Выполнено'), findsOneWidget);
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Завершить этап'));
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Пропустить'));
      diary.elapsed = 100;
      await tester.tapVisible(find.text('Дальше'));
      await tester.tapVisible(find.text('Пропустить'));
      diary.announced = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final boxes = find.byType(Checkbox);
      expect(tester.widgetList<Checkbox>(boxes).map((box) => box.value), [
        true,
        false,
        false,
      ]);
      await tester.tapVisible(boxes.last);
      await tester.tapVisible(find.text('Сохранить'));
      expect(diary.entries.map((e) => e['practice_id']), ['kirtan', 'kirtan']);
      expect(diary.entries.map((e) => e['duration_seconds']), [0, 120]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('each repeat can be unchecked separately after the timer', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester, language: 'ru');
    await tester.tapVisible(find.byTooltip('Открыть занятие'));
    await tester.tapVisible(find.text('Начать'));
    diary.elapsed = 360;
    diary.announced = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final boxes = find.byType(Checkbox);
    expect(tester.widgetList<Checkbox>(boxes).map((box) => box.value), [
      true,
      true,
      true,
    ]);
    expect(find.text('6 мин'), findsOneWidget);
    await tester.tapVisible(boxes.first);
    expect(find.text('5 мин'), findsOneWidget);
    expect(tester.widget<Checkbox>(boxes.last).value, isTrue);
    expect(diary.entries, isEmpty);
    await tester.tapVisible(find.text('Сохранить'));
    expect(diary.entries.map((e) => e['practice_id']), ['lesson_4', 'kirtan']);
    expect(diary.entries.map((e) => e['duration_seconds']), [180, 120]);
    expect(diary.entries.map((e) => e['measured']), [1, 1]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'unchecked steps do not change the plan and an empty selection cannot save',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester, language: 'ru');
      await tester.tapVisible(find.byTooltip('Открыть занятие'));
      await tester.tapVisible(find.text('Без таймера'));
      await tester.changePlannedDuration();
      await tester.tapVisible(find.text('Готово'));
      final boxes = find.byType(Checkbox);
      final save = find.widgetWithText(FilledButton, 'Сохранить');
      for (var i = 0; i < plan.length; i++) {
        await tester.tapVisible(boxes.at(i));
      }
      expect(find.text('0 мин'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).enabled, isFalse);
      expect(diary.entries, isEmpty);
      await tester.tapVisible(boxes.at(1));
      expect(find.text('6 мин'), findsOneWidget);
      await tester.tapVisible(boxes.at(1));
      await tester.tapVisible(boxes.first);
      await tester.tapVisible(boxes.last);
      expect(find.text('3 мин'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).enabled, isTrue);
      await tester.tapVisible(save);
      expect(diary.practice!['steps'][1]['seconds'], 180);
      expect(diary.entries.map((e) => e['practice_id']), ['kirtan', 'kirtan']);
      expect(diary.entries.map((e) => e['duration_seconds']), [60, 120]);
      expect(diary.entries.map((e) => e['measured']), [0, 0]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('cancel after the last announcement discards all edits', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester, language: 'ru');
    await tester.tapVisible(find.byTooltip('Открыть занятие'));
    await tester.tapVisible(find.text('Начать'));
    diary.elapsed = 360;
    diary.announced = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.changePlannedDuration();
    await tester.tapVisible(find.text('Готово'));
    expect(diary.entries, isEmpty);
    await tester.tapVisible(find.text('Отмена'));
    expect(diary.entries, isEmpty);
    expect(diary.practice!['steps'][1]['seconds'], 180);
    expect(diary.elapsed, isNull);
    expect(find.byTooltip('Открыть занятие'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'finishing early lets you discard or save only the measured steps',
    (tester) async {
      final diary = _Diary();
      await diary.open(tester);
      for (final elapsed in [20, 91, 150]) {
        await tester.tapVisible(find.byTooltip('Open session'));
        await tester.tapVisible(find.text('Start'));
        diary.elapsed = elapsed;
        await tester.tapVisible(find.text('Finish'));
        await tester.tapVisible(find.widgetWithText(FilledButton, 'Finish'));
        expect(find.text('Session summary'), findsOneWidget);
        expect(diary.elapsed, isNull);
        expect(diary.entries, isEmpty);
        final save = find.widgetWithText(FilledButton, 'Save');
        expect(tester.widget<FilledButton>(save).enabled, elapsed >= 30);
        if (elapsed < 150) {
          await tester.tapVisible(find.text('Cancel'));
          expect(diary.entries, isEmpty);
        } else {
          await tester.tapVisible(save);
        }
      }
      expect(diary.entries.map((e) => e['practice_id']), [
        'kirtan',
        'lesson_4',
      ]);
      expect(diary.entries.map((e) => e['duration_seconds']), [60, 120]);
      expect(diary.entries.map((e) => e['measured']), [1, 1]);
      expect(diary.entries.map((e) => e['rating']), [5, 5]);
      expect(
        diary.entries.last['start_minute'],
        (diary.entries.first['start_minute'] + 1) % 1440,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('plus lets you discard edits to entries and the plan', (
    tester,
  ) async {
    final diary = _Diary()..alarmPractices = [];
    await diary.open(tester, language: 'ru');
    await tester.tapVisible(find.byTooltip('Добавить выполнение'));
    expect(find.text('Итог занятия'), findsOneWidget);
    expect(find.byTooltip('Ещё действия'), findsNothing);
    expect(diary.entries, isEmpty);
    await tester.changePlannedDuration();
    await tester.tapVisible(find.text('Готово'));
    expect(diary.entries, isEmpty);
    expect(diary.practice!['steps'][1]['seconds'], 180);
    await tester.tapVisible(find.text('Отмена'));
    expect(find.text('Итог занятия'), findsNothing);
    expect(diary.entries, isEmpty);
    expect(diary.practice!['steps'][1]['seconds'], 180);
    await tester.tapVisible(find.byTooltip('Добавить выполнение'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Итог занятия'), findsNothing);
    expect(diary.entries, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no timer can be cancelled or saved and refreshes Today', (
    tester,
  ) async {
    final diary = _Diary();
    await diary.open(tester, language: 'ru');
    await tester.tapVisible(find.byTooltip('Открыть занятие'));
    await tester.tapVisible(find.text('Без таймера'));
    expect(diary.entries, isEmpty);
    await tester.tapVisible(find.text('Отмена'));
    expect(diary.entries, isEmpty);
    await tester.tapVisible(find.byTooltip('Открыть занятие'));
    await tester.tapVisible(find.text('Без таймера'));
    await tester.changePlannedDuration();
    await tester.tapVisible(find.bySemanticsLabel(RegExp(r'^Оценка 9 из 9')));
    await tester.enterText(find.byType(TextField), 'Утром');
    await tester.tapVisible(find.text('Готово'));
    expect(diary.entries, isEmpty);
    expect(diary.practice!['steps'][1]['seconds'], 180);
    await tester.tapVisible(find.text('Сохранить'));
    expect(diary.entries.map((e) => e['rating']), [5, 9, 5]);
    expect(diary.entries.map((e) => e['duration_seconds']), [60, 360, 120]);
    expect(diary.entries[1]['comment'], 'Утром');
    expect(diary.practice!['steps'][1]['seconds'], 360);
    expect(diary.start, isNull);
    expect(find.byTooltip('Записи занятия'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed manual save keeps the draft for retry', (tester) async {
    final diary = _Diary()..failSave = true;
    await diary.open(tester);
    await tester.tapVisible(find.byTooltip('Open session'));
    await tester.tapVisible(find.text('No timer'));
    tester.view.physicalSize = const Size(320, 720);
    await tester.pumpAndSettle();
    final checkbox = find.byType(Checkbox).first;
    await tester.tapVisible(checkbox);
    await tester.tapVisible(find.text('Save'));
    expect(find.text('Session summary'), findsOneWidget);
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);
    expect(diary.entries, isEmpty);
    diary.failSave = false;
    await tester.tapVisible(find.text('Save'));
    expect(diary.entries.map((e) => e['duration_seconds']), [180, 120]);
    expect(find.text('Session summary'), findsNothing);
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
    expect(diary.entries, isEmpty);
    await tester.tapVisible(find.text('Save'));
    expect(diary.entries.map((e) => e['duration_seconds']), [60, 180, 120]);
    expect(diary.entries.map((e) => e['day']).toSet(), {
      dayKey(previousDay(calendarDay(DateTime.now()))),
    });
    expect(diary.entries.every((e) => e['measured'] == 0), true);
    expect(diary.start, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
