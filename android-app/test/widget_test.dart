import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_editor.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/number_picker.dart';
import 'package:sadhana/ui.dart';

import 'picker_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'comparison includes zero ratings and treats missing duration as missing',
    () {
      DiaryEntry entry(String day, int rating, int? duration) => DiaryEntry({
        'id': rating,
        'practice_id': 'kirtan',
        'day': day,
        'saved_at': 0,
        'offset_minutes': 0,
        'rating': rating,
        'duration_seconds': duration,
      });

      final week = ComparisonPeriod(
        DateTime.utc(2026, 11, 11),
        DateTime.utc(2026, 11, 17),
      );
      final stats = PeriodStats.from(
        week.select([
          entry('2026-11-10', 9, 70),
          entry('2026-11-11', 0, null),
          entry('2026-11-17', 8, 31),
          entry('2026-11-18', 2, 100),
        ]),
      );
      expect(stats.count, 2);
      expect(stats.average, 4);
      expect(stats.minutes, 1);
      expect(stats.distance, isNull);
      expect(PeriodStats.from([]).average, isNull);
    },
  );

  testWidgets('Today expands one active set and keeps its header in view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const database = MethodChannel('dev.sadhana.diary/database');
    const timer = MethodChannel('dev.sadhana.diary/timer');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? lastPracticeSet;
    final evening = [
      for (var i = 1; i <= 12; i++)
        Practice(
          'p$i',
          'Практика $i',
          'Practice $i',
          setId: 'evening',
          timed: true,
        ),
    ];
    messenger.setMockMethodCallHandler(timer, (_) async => null);
    messenger.setMockMethodCallHandler(database, (call) async {
      switch (call.method) {
        case 'setLastPracticeSet':
          lastPracticeSet = call.arguments['id'] as String;
          return null;
        case 'preferences':
          return {
            'language': 'en',
            'lastPracticeSet': lastPracticeSet,
            'active': [
              for (final p in [...practices, ...evening]) p.id,
            ],
            'sets': [
              {'id': 'evening', 'name': 'Evening set'},
              {'id': 'unused', 'name': 'Unused set'},
            ],
            'catalog': [for (final p in evening) p.toMap()],
          };
        case 'progress':
          return {
            'schedules': {},
            'entries': [
              for (final id in [1, 2])
                {
                  'id': id,
                  'practice_id': 'p1',
                  'day': call.arguments['through'],
                  'saved_at': 0,
                  'offset_minutes': 0,
                  'rating': 5,
                },
            ],
          };
        case 'practiceAlarms':
          return [];
      }
      fail('Unexpected database call: ${call.method}');
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(database, null);
      messenger.setMockMethodCallHandler(timer, null);
    });

    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
    expect(find.text('Guru Sakash'), findsOneWidget);
    expect(find.text('Practice 1'), findsNothing);
    expect(find.text('Unused set'), findsNothing);
    expect(find.text('1/12'), findsOneWidget);

    Future<void> tap(String title) async {
      final target = find.text(title);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Evening set');
    expect(find.text('Evening set').hitTestable(), findsOneWidget);
    expect(find.text('Practice 1').hitTestable(), findsOneWidget);
    expect(find.text('Guru Sakash'), findsNothing);
    await tap('Practices');
    expect(find.text('Evening set'), findsNothing);
    await tap('Practices');
    expect(find.text('Practice 1'), findsOneWidget);
    await tap('Evening set');
    expect(find.text('Practice 1'), findsNothing);
    expect(find.text('Guru Sakash'), findsNothing);
    expect(lastPracticeSet, 'evening');

    Future<void> restart() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
    }

    await restart();
    expect(find.text('Practice 1'), findsOneWidget);
    expect(find.text('Guru Sakash'), findsNothing);
    await tap('My practices');
    expect(lastPracticeSet, defaultSetId);
    await restart();
    expect(find.text('Guru Sakash'), findsOneWidget);
    expect(find.text('Practice 1'), findsNothing);

    lastPracticeSet = 'deleted';
    await restart();
    expect(find.text('Guru Sakash'), findsOneWidget);
    expect(find.text('Practice 1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('catalog selection and editing entries for today and yesterday', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const channel = MethodChannel('dev.sadhana.diary/database');
    final messenger = tester.binding.defaultBinaryMessenger;
    final day = calendarDay(DateTime.now());
    final today = dayKey(day);
    final yesterdayKey = dayKey(day.subtract(const Duration(days: 1)));
    final active = <String>[];
    final rows = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'preferences':
          return {'active': active, 'language': 'en', 'interval': 30};
        case 'setActive':
          active.add(call.arguments['id'] as String);
          return null;
        case 'setLanguage':
          return null;
        case 'days':
          return [
            if (rows.isNotEmpty) {'day': today, 'count': rows.length},
          ];
        case 'progress':
          return {'entries': rows, 'schedules': {}};
        case 'entries':
          final first = call.arguments['first'] as String;
          final last = call.arguments['last'] as String;
          return rows.where((row) {
            final day = row['day'] as String;
            return day.compareTo(first) >= 0 && day.compareTo(last) <= 0;
          }).toList();
        case 'practiceEntries':
          return rows
              .where((row) => row['practice_id'] == call.arguments['id'])
              .toList();
        case 'save':
          final values = Map<Object?, Object?>.from(call.arguments as Map);
          final id = values['id'] as int?;
          if (id == null) {
            rows.add({
              ...values,
              'id': rows.length + 1,
              'day': values['day'] ?? today,
              'saved_at': DateTime.now().millisecondsSinceEpoch,
              'offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
              'measured': values['measured'] == true ? 1 : 0,
            });
          } else {
            rows.firstWhere((row) => row['id'] == id).addAll({
              ...values,
              'measured': values['measured'] == true ? 1 : 0,
            });
          }
          return null;
        case 'delete':
          rows.removeWhere((row) => row['id'] == call.arguments['id']);
          return null;
      }
      throw UnimplementedError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const timerChannel = MethodChannel('dev.sadhana.diary/timer');
    messenger.setMockMethodCallHandler(timerChannel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(timerChannel, null));

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
    expect(find.text('Sadhana'), findsNothing);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    await tap(find.text('More'));
    expect(
      tester.getCenter(find.text('Practice sets')).dy,
      lessThan(tester.getCenter(find.text('History')).dy),
    );
    for (final label in [
      'Practice sets',
      'History',
      'Sounds',
      'Language',
      'Backup',
    ]) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tap(find.text('Today'));
    await tap(find.text('Choose practices'));
    await tap(find.text('My practices'));
    await tap(find.widgetWithText(SwitchListTile, 'Guru Sakash'));
    expect(active, ['guru_sakash']);
    await tap(find.byType(BackButton));
    await tap(find.byType(BackButton));
    await tap(find.text('Guru Sakash'));
    await tap(find.text('Not logged yet'));
    expect(find.text('No entries yet'), findsNothing);
    await tap(find.byTooltip('Practice entries'));
    expect(find.text('No entries yet'), findsOneWidget);
    await tap(find.byType(BackButton));
    await tap(find.byTooltip('Log practice'));
    expect(find.widgetWithText(PickerFieldRow, 'Start time'), findsOneWidget);
    await tap(find.text('Start time'));
    Navigator.pop(
      tester.element(find.byType(TimePickerDialog)),
      const TimeOfDay(hour: 6, minute: 17),
    );
    await tester.pumpAndSettle();
    await tap(find.bySemanticsLabel(RegExp(r'^Rating 1 of 9')));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(rows.single['rating'], 1);
    expect(rows.single['start_minute'], 377);
    expect(rows.single['duration_seconds'], isNull);

    final saved = rows.single;
    rows.addAll([
      {
        ...saved,
        'id': 2,
        'day': yesterdayKey,
        'comment': 'Past entry',
        'rating': 4,
        'duration_seconds': 7500,
        'measured': 1,
        'distance_km': 3,
      },
      {
        ...saved,
        'id': 3,
        'practice_id': 'kirtan',
        'comment': 'Different practice',
      },
      {
        ...saved,
        'id': 4,
        'day': dayKey(day.subtract(const Duration(days: 2))),
        'comment': 'Older entry',
      },
    ]);

    await tap(find.byTooltip('Practice entries'));
    expect(find.text('Past entry'), findsOneWidget);
    expect(find.text('Different practice'), findsNothing);
    expect(find.byTooltip('Delete entry'), findsNWidgets(2));
    await tap(find.byKey(const ValueKey(4)));
    expect(find.text('Practice entry'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await tap(find.byType(BackButton));
    await tap(find.byKey(const ValueKey(1)));
    await tap(find.bySemanticsLabel(RegExp(r'^Rating 9 of 9')));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(saved['rating'], 9);
    expect(saved['start_minute'], 377);
    expect(find.bySemanticsLabel(RegExp('Rating 9 of 9')), findsOneWidget);

    await tap(find.byType(BackButton));
    await tap(find.byTooltip('Go to yesterday'));
    expect(find.text('Yesterday’s entries'), findsOneWidget);
    expect(find.bySemanticsLabel('Completions yesterday — 1'), findsOneWidget);
    await tap(find.text('Yesterday’s entries'));
    expect(find.widgetWithText(ListTile, 'Kirtan'), findsNothing);
    await tap(find.widgetWithText(ListTile, 'Guru Sakash'));
    await pickNumber(tester, 'Duration', {'whole-1': 6});
    await pickNumber(tester, 'Distance', {'whole-1': 4});
    await tap(find.widgetWithText(FilledButton, 'Save'));
    final yesterday = rows.firstWhere((row) => row['id'] == 2);
    expect(yesterday['day'], yesterdayKey);
    expect(yesterday['rating'], 4);
    expect(yesterday['duration_seconds'], 7560);
    expect(yesterday['measured'], 1);
    expect(yesterday['distance_km'], 4);
    expect(find.text('Yesterday’s entries'), findsOneWidget);

    await tap(find.byTooltip('Log practice'));
    expect(find.text('New entry'), findsOneWidget);
    expect(
      tester.widget<PageHeading>(find.byType(PageHeading)).detail,
      tester.element(find.byType(PageHeading)).fullDate(previousDay(day)),
    );
    await tap(find.bySemanticsLabel(RegExp(r'^Rating 7 of 9')));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(rows.last['day'], yesterdayKey);
    expect(rows.last['rating'], 7);
    expect(rows.last['practice_id'], 'guru_sakash');
    expect(find.bySemanticsLabel('Completions yesterday — 2'), findsOneWidget);

    await tap(find.byTooltip('Return to today'));
    expect(find.text('Today’s entries'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Kirtan'), findsOneWidget);
    expect(find.bySemanticsLabel('Completions today — 1'), findsOneWidget);

    await tap(find.text('More'));
    await tap(find.byTooltip('App language'));
    await tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Русский'));
    await tap(find.text('Сегодня').last);
    expect(find.byTooltip('Добавить выполнение'), findsOneWidget);
    await tap(find.byTooltip('Записи практики'));
    final deleteToday = find.descendant(
      of: find.byKey(const ValueKey(1)),
      matching: find.byTooltip('Удалить запись'),
    );
    await tap(deleteToday);
    await tap(find.text('Отмена'));
    expect(rows, hasLength(5));
    await tap(deleteToday);
    await tap(find.widgetWithText(FilledButton, 'Удалить'));
    expect(rows.map((row) => row['id']), [2, 3, 4, 5]);
    expect(find.bySemanticsLabel(RegExp('Рейтинг 9 из 9')), findsNothing);
    expect(find.text('Past entry'), findsOneWidget);
    await tap(find.byType(BackButton));
    expect(find.widgetWithText(ListTile, 'Гуру сакаш'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Cancel next to Save discards a completed practice without writing',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const database = MethodChannel('dev.sadhana.diary/database');
      final messenger = tester.binding.defaultBinaryMessenger;
      final writes = <MethodCall>[];
      messenger.setMockMethodCallHandler(database, (call) async {
        writes.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(database, null));
      await tester.pumpWidget(
        MaterialApp(
          theme: diaryTheme(Brightness.light),
          home: const Scaffold(body: Text('Today')),
        ),
      );
      final result = editEntry(
        tester.element(find.text('Today')),
        const DiaryStore(),
        practicesById['lesson_4']!,
        measuredMinutes: 12,
      );
      await tester.pumpAndSettle();
      final cancel = find.widgetWithText(OutlinedButton, 'Cancel');
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.getCenter(cancel).dy, tester.getCenter(save).dy);
      expect(tester.getCenter(cancel).dx, lessThan(tester.getCenter(save).dx));
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(writes, isEmpty);
      expect(find.text('Today'), findsOneWidget);
    },
  );

  testWidgets(
    'restores running practice and lets the user correct rounded minutes',
    (tester) async {
      const database = MethodChannel('dev.sadhana.diary/database');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      const alarms = MethodChannel('dev.sadhana.diary/alarms');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(alarms, (call) async => false);
      var elapsed = 7229;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Map<Object?, Object?>? saved;
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'active': ['lesson_4'],
              'language': 'en',
              'interval': 5,
            };
          case 'days':
          case 'entries':
            return [];
          case 'progress':
            return {'entries': [], 'schedules': {}};
          case 'save':
            saved = Map<Object?, Object?>.from(call.arguments as Map);
            return null;
        }
        fail('Unexpected database call: ${call.method}');
      });
      messenger.setMockMethodCallHandler(timer, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'session':
            final now = DateTime.now();
            return {
              'practiceId': 'lesson_4',
              'elapsed': elapsed,
              'startedWall': DateTime(
                now.year,
                now.month,
                now.day,
                7,
                45,
              ).millisecondsSinceEpoch,
            };
          case 'elapsed':
          case 'finish':
            return elapsed;
        }
        fail('A restored timer must not be started again: ${call.method}');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(database, null);
        messenger.setMockMethodCallHandler(timer, null);
        messenger.setMockMethodCallHandler(alarms, null);
      });
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      expect(find.text('02:00:29'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      elapsed += 3601;
      await tester.pump(const Duration(hours: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('03:00:30'), findsOneWidget);
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      int minutes() =>
          tester.widget<NumberPickerField>(numberField('Duration')).value
              as int;
      expect(minutes(), 181);
      await pickNumber(tester, 'Duration', {'whole-2': 2}, commit: false);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(minutes(), 181);
      await pickNumber(tester, 'Duration', {'whole-2': 2, 'whole-1': 5});
      expect(minutes(), 125);
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved?['duration_seconds'], 7500);
      expect(saved?['rating'], 5);
      expect(saved?['measured'], true);
      expect(saved?['start_minute'], 465);
      expect(calls.where((call) => call == 'finish'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final (language, alarm, interval, delay, start, cancel) in [
    (
      'en',
      'Wake-up alarm',
      'Sound interval',
      'Sound alarm after',
      'Start',
      'Cancel',
    ),
    (
      'ru',
      'Сигнал пробуждения',
      'Интервал сигнала',
      'Подать сигнал через',
      'Старт',
      'Отмена',
    ),
  ]) {
    testWidgets('timer controls fit a compact portrait screen in $language', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: const [Locale('ru'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: diaryTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.15)),
            child: child!,
          ),
          home: TimerScreen(
            practice: practicesById['lesson_4']!,
            store: const DiaryStore(),
            settings: const TimerSettings(ticksEnabled: true),
            onSettingsChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SwitchListTile, alarm));
      await tester.pumpAndSettle();

      // With the alarm on the dial counts down from it.
      expect(find.text('10:00'), findsOneWidget);
      expect(numberField(interval).hitTestable(), findsOneWidget);
      expect(numberField(delay).hitTestable(), findsOneWidget);
      expect(find.text(start).hitTestable(), findsOneWidget);
      expect(find.text(cancel).hitTestable(), findsOneWidget);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent,
        0,
      );
    });
  }

  testWidgets('a practice can add, keep, and remove individual audio files', (
    tester,
  ) async {
    const database = MethodChannel('dev.sadhana.diary/database');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    List<String>? picked = ['content://audio/1', 'content://audio/2'];
    List<String> selected = ['Original.mp3'];
    messenger.setMockMethodCallHandler(database, (call) async {
      calls.add(call);
      return switch (call.method) {
        'pickAudioFile' => picked,
        'addPracticeAudio' => ['Original.mp3', 'First.mp3', 'Second.mp3'],
        'removePracticeAudio' => ['Original.mp3', 'Second.mp3'],
        _ => fail('Unexpected database call: ${call.method}'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(database, null));

    await tester.pumpWidget(
      MaterialApp(
        home: TimerScreen(
          practice: practicesById['lesson_4']!,
          store: const DiaryStore(),
          settings: const TimerSettings(),
          onSettingsChanged: (_) {},
          audioNames: selected,
          onAudioChanged: (names) => selected = names,
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final audioMenu = find.byTooltip('Practice audio');
    final add = find.text('Add files');
    await tap(audioMenu);
    expect(find.text('Original.mp3'), findsOneWidget);
    await tap(add);
    expect(selected, ['Original.mp3', 'First.mp3', 'Second.mp3']);
    expect(calls[1].arguments, {'id': 'lesson_4', 'uris': picked});
    expect(
      tester.getTopLeft(find.text('First.mp3')).dy,
      lessThan(tester.getTopLeft(find.text('Second.mp3')).dy),
    );

    picked = null;
    await tap(add);
    expect(selected, ['Original.mp3', 'First.mp3', 'Second.mp3']);

    await tap(find.byTooltip('Remove First.mp3'));
    expect(selected, ['Original.mp3', 'Second.mp3']);
    expect(find.text('First.mp3'), findsNothing);
    await tap(find.text('Done'));
    await tap(audioMenu);
    expect(find.text('Second.mp3'), findsOneWidget);
    expect(calls.last.arguments, {'id': 'lesson_4', 'index': 1});
    expect(calls.map((call) => call.method), [
      'pickAudioFile',
      'addPracticeAudio',
      'pickAudioFile',
      'removePracticeAudio',
    ]);
  });

  testWidgets('practices remember independent timer settings after restart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const database = MethodChannel('dev.sadhana.diary/database');
    const timer = MethodChannel('dev.sadhana.diary/timer');
    final messenger = tester.binding.defaultBinaryMessenger;
    final saved = <String, Map<Object?, Object?>>{};
    messenger.setMockMethodCallHandler(database, (call) async {
      switch (call.method) {
        case 'preferences':
          return {
            'active': ['lesson_3', 'lesson_4'],
            'language': 'en',
            'interval': 5,
            'wakeMinutes': {'lesson_3': 4, 'lesson_4': 6},
            'timerSettings': saved,
          };
        case 'days':
        case 'entries':
          return [];
        case 'progress':
          return {'entries': [], 'schedules': {}};
        case 'setTimerSettings':
          saved[call.arguments['id'] as String] = Map.of(
            call.arguments['settings'] as Map,
          );
          return null;
      }
      fail('Unexpected database call: ${call.method}');
    });
    messenger.setMockMethodCallHandler(timer, (call) async {
      switch (call.method) {
        case 'session':
        case 'start':
          return null;
        case 'elapsed':
        case 'finish':
          return 0;
      }
      fail('Unexpected timer call: ${call.method}');
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(database, null);
      messenger.setMockMethodCallHandler(timer, null);
    });

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> openTimer(String practice) => tap(
      find.descendant(
        of: find
            .ancestor(of: find.text(practice), matching: find.byType(Row))
            .first,
        matching: find.byTooltip('Open timer'),
      ),
    );

    final ticks = find.widgetWithText(SwitchListTile, 'Interval ticks');
    final wake = find.widgetWithText(SwitchListTile, 'Wake-up alarm');
    final cancel = find.text('Cancel');
    bool checked(Finder finder) => tester.widget<SwitchListTile>(finder).value;
    num? number(String label) =>
        tester.widget<NumberPickerField>(numberField(label)).value;

    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
    await openTimer('Third Lesson');
    expect(checked(ticks), isFalse);
    await tap(ticks);
    await tap(wake);
    expect(number('Sound alarm after'), 4);
    await pickNumber(tester, 'Sound interval', {'whole-1': 7});
    await pickNumber(tester, 'Sound alarm after', {'whole-1': 8});
    await tap(find.text('Start'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this session?'), findsOneWidget);
    await tap(find.text('Stay'));
    expect(find.text('Stop'), findsOneWidget);
    await tap(cancel);
    await tap(find.text('Discard'));

    await openTimer('Third Lesson');
    expect(checked(wake), isTrue);
    expect(number('Sound interval'), 7);
    await tap(cancel);

    await openTimer('Fourth Lesson');
    expect(checked(ticks), isTrue);
    expect(number('Sound interval'), 5);
    expect(checked(wake), isFalse);
    await pickNumber(tester, 'Sound interval', {'whole-1': 3});
    await tap(ticks);
    await tap(wake);
    expect(number('Sound alarm after'), 6);
    await pickNumber(tester, 'Sound alarm after', {'whole-1': 9});
    await tap(wake);
    await tap(find.text('Start'));
    await tap(find.byType(BackButton));
    await tap(find.text('Discard'));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();

    await openTimer('Fourth Lesson');
    expect(checked(ticks), isFalse);
    expect(checked(wake), isFalse);
    await tap(ticks);
    await tap(wake);
    expect(number('Sound interval'), 3);
    expect(number('Sound alarm after'), 9);
    await tap(cancel);

    await openTimer('Third Lesson');
    expect(checked(ticks), isTrue);
    expect(checked(wake), isTrue);
    expect(number('Sound interval'), 7);
    expect(number('Sound alarm after'), 8);
    await tap(cancel);
  });

  for (final (practiceId, useTicks) in [
    ('lesson_3', true),
    ('lesson_3', false),
    ('lesson_4', true),
    ('lesson_4', false),
  ]) {
    testWidgets(
      '$practiceId with ticks enabled=$useTicks resumes and cleans up',
      (tester) async {
        const database = MethodChannel('dev.sadhana.diary/database');
        const timer = MethodChannel('dev.sadhana.diary/timer');
        final messenger = tester.binding.defaultBinaryMessenger;
        final timerCalls = <MethodCall>[];
        final databaseCalls = <MethodCall>[];
        var elapsed = 0;
        var allowAlarm = false;
        ({int minutes, DateTime started})? measured;
        messenger.setMockMethodCallHandler(database, (call) async {
          databaseCalls.add(call);
          return null;
        });
        messenger.setMockMethodCallHandler(timer, (call) async {
          timerCalls.add(call);
          switch (call.method) {
            case 'start':
              if (!allowAlarm) {
                throw PlatformException(code: 'alarm_permission');
              }
              return null;
            case 'session':
              return null;
            case 'openAlarmSettings':
              allowAlarm = true;
              return null;
            case 'elapsed':
            case 'finish':
              return elapsed;
          }
          fail('Unexpected timer call: ${call.method}');
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(database, null);
          messenger.setMockMethodCallHandler(timer, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    measured = await Navigator.of(context)
                        .push<({int minutes, DateTime started})>(
                          MaterialPageRoute(
                            builder: (_) => TimerScreen(
                              practice: practicesById[practiceId]!,
                              store: const DiaryStore(),
                              settings: TimerSettings(
                                ticksEnabled: practiceId == 'lesson_4',
                                intervalSeconds: 5,
                                wakeMinutes: 12,
                              ),
                              onSettingsChanged: (_) {},
                            ),
                          ),
                        );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tap(find.text('Open'));
        final ticks = find.widgetWithText(SwitchListTile, 'Interval ticks');
        final defaultTicks = practiceId == 'lesson_4';
        expect(tester.widget<SwitchListTile>(ticks).value, defaultTicks);
        if (useTicks != defaultTicks) await tap(ticks);
        await tap(find.text('Wake-up alarm'));
        expect(
          tester
              .widget<NumberPickerField>(numberField('Sound alarm after'))
              .value,
          12,
        );
        await pickNumber(tester, 'Sound alarm after', {
          'whole-2': 0,
          'whole-1': 0,
        }, commit: false);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
              .onPressed,
          isNull,
        );
        expect(timerCalls, isEmpty);
        await setWheel(tester, 'whole-1', 7);
        await tap(find.text('Done'));
        await tap(find.text('Start'));
        await tap(find.text('Settings'));
        expect(timerCalls.map((call) => call.method), [
          'start',
          'openAlarmSettings',
        ]);

        await tap(find.text('Start'));
        expect(
          timerCalls.lastWhere((call) => call.method == 'start').arguments,
          {
            'practiceId': practiceId,
            'intervalSeconds': useTicks ? 5 : null,
            'wakeSeconds': 7 * 60,
            'russian': false,
          },
        );
        expect(databaseCalls.map((call) => call.method), [
          'setTimerSettings',
          'setTimerSettings',
        ]);
        expect(databaseCalls.last.arguments, {
          'id': practiceId,
          'settings': {
            'ticksEnabled': useTicks,
            'intervalSeconds': 5,
            'wakeEnabled': true,
            'wakeMinutes': 7,
            'wakeSeconds': 0,
          },
        });
        // The dial counts down from the seven minutes set.
        expect(find.text('07:00'), findsOneWidget);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        elapsed = 31;
        final callsBeforeSleep = timerCalls.length;
        await tester.pump(const Duration(seconds: 16));
        expect(timerCalls, hasLength(callsBeforeSleep));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(find.text('06:29'), findsOneWidget);
        elapsed = 59;
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('06:01'), findsOneWidget);
        elapsed = 60;
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('06:00'), findsOneWidget);

        elapsed = 90;
        await tap(find.text(useTicks ? 'Stop' : 'Cancel'));
        if (!useTicks) {
          expect(find.text('Discard this session?'), findsOneWidget);
          await tap(find.text('Discard'));
        }
        expect(measured?.minutes, useTicks ? 2 : null);
        final finish = timerCalls.singleWhere(
          (call) => call.method == 'finish',
        );
        expect(finish.arguments, isNull);
        final callsAfterFinish = timerCalls.length;
        await tester.pump(const Duration(seconds: 3));
        expect(timerCalls, hasLength(callsAfterFinish));
      },
    );
  }
}
