import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sadhana/dial.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_screens.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/practice_alarms.dart';
import 'package:sadhana/ui.dart';

CustomPainter? ringPainter(WidgetTester tester, Finder status) => tester
    .widget<CustomPaint>(
      find.descendant(of: status, matching: find.byType(CustomPaint)).first,
    )
    .painter;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('regularity segments and completion fills in $brightness', (
      tester,
    ) async {
      final status = find.byType(PracticeStatus);
      Future<void> show(int? level, int count) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: diaryTheme(brightness),
            home: Center(
              child: PracticeStatus(
                practice: practicesById['lesson_2']!,
                regularity: level,
                count: count,
                isYesterday: false,
              ),
            ),
          ),
        );
      }

      Color? fill() {
        final box = find.descendant(
          of: status,
          matching: find.byType(DecoratedBox),
        );
        final decoration = tester.widget<DecoratedBox>(box.first).decoration;
        return (decoration as ShapeDecoration).color;
      }

      await show(null, 0);
      expect(ringPainter(tester, status), isNull);
      expect(find.byType(PracticeGlyph), findsOneWidget);
      final empty = fill();
      final colors = <Color>[];
      for (var level = 1; level <= 10; level++) {
        await show(level, 1);
        final canvas = TestRecordingCanvas();
        ringPainter(tester, status)!.paint(canvas, const Size.square(48));
        final calls = canvas.invocations.map((c) => c.invocation);
        final active = regularityColor(level, brightness);
        colors.add(active);
        if (level == 10) {
          expect(calls.single.memberName, #drawOval);
          expect(
            (calls.single.positionalArguments.last as Paint).color,
            isSameColorAs(active),
          );
        } else {
          final segments = calls
              .where((c) => c.memberName == #drawArc)
              .map((c) => (c.positionalArguments.last as Paint).color);
          expect(segments, hasLength(10));
          expect(segments.take(level), everyElement(isSameColorAs(active)));
          expect(
            segments.skip(level),
            everyElement(isNot(isSameColorAs(active))),
          );
        }
      }
      expect(colors.toSet(), hasLength(4));
      for (final start in [0, 3, 6]) {
        expect(colors.skip(start).take(3), everyElement(colors[start]));
      }
      final once = fill();
      expect(find.text('1'), findsOneWidget);
      expect(find.byType(DoodleIcon), findsNothing);
      await show(10, 2);
      expect({empty, once, fill()}, hasLength(3));
      expect(find.text('2'), findsOneWidget);
      expect(find.byType(DoodleIcon), findsNothing);
      final twice = fill();
      await show(10, 12);
      expect(fill(), twice);
      expect(find.text('12'), findsOneWidget);
    });
  }

  testWidgets(
    'choosing another practice replaces the previous schedule selection',
    (tester) async {
      await initializeDateFormatting();
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const sets = {
        'other': PracticeSet('other', 'Evening practices'),
        'empty': PracticeSet('empty', 'Empty set'),
      };
      const catalog = {
        'first': Practice.timed('first', 'Асаны', 'Asanas'),
        'second': Practice('second', 'Чтение', 'Reading', setId: 'other'),
        'hidden': Practice(
          'hidden',
          'Архив',
          'Archived',
          setId: 'empty',
          archived: true,
        ),
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: diaryTheme(Brightness.light),
          home: SessionEditor(
            session: null,
            catalog: catalog,
            sets: sets,
            onPracticeSaved: const DiaryStore().savePractice,
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final add = find.text('Choose practice');
      Finder choice(String title) => find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(title),
      );
      await tap(add);
      expect(choice('Asanas'), findsOneWidget);
      expect(choice('Reading'), findsNothing);
      await tap(find.text('My practices'));
      expect(find.text('Empty set'), findsNothing);
      await tap(find.text('Evening practices').last);
      expect(choice('Asanas'), findsNothing);
      await tap(choice('Reading'));
      await tap(find.text('Reading'));
      expect(choice('Reading'), findsOneWidget);
      expect(choice('Asanas'), findsNothing);
      await tap(find.text('Evening practices'));
      await tap(find.text('My practices').last);
      await tap(choice('Asanas'));
      expect(find.text('Reading'), findsNothing);
      expect(find.text('Asanas'), findsOneWidget);
    },
  );

  testWidgets(
    'creates a personal composite and links its schedule for selected days',
    (tester) async {
      // Tall enough for the whole alarm form under its dial.
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const database = MethodChannel('dev.sadhana.diary/database');
      const alarms = MethodChannel('dev.sadhana.diary/alarms');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      const sounds = MethodChannel('dev.sadhana.diary/sounds');
      final messenger = tester.binding.defaultBinaryMessenger;
      Map<Object?, Object?>? saved;
      Map<Object?, Object?>? practice;
      MethodCall? preview;
      var pendingOpen = false;
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'active': ['kirtan'],
              'language': 'en',
            };
          case 'progress':
            return {
              'entries': [],
              'schedules': {
                if (saved != null) call.arguments['through']: {'kirtan': 5},
              },
            };
          case 'days':
          case 'entries':
          case 'practiceAlarms':
            return [];
          case 'savePractice':
            return practice = {
              ...call.arguments as Map<Object?, Object?>,
              'id': 'custom_session',
            };
          case 'savePracticeAlarm':
            saved = call.arguments as Map<Object?, Object?>;
            return [
              {
                ...saved!,
                'id': 'alarm-id',
                'practiceIds': [
                  for (final practice in saved!['practices'] as List)
                    (practice as Map)['id'],
                ],
              },
            ];
        }
        fail('Unexpected database call: ${call.method}');
      });
      messenger.setMockMethodCallHandler(timer, (call) async => null);
      messenger.setMockMethodCallHandler(sounds, (call) async {
        preview = call;
        return null;
      });
      messenger.setMockMethodCallHandler(alarms, (call) async {
        if (call.method == 'permissions') {
          return {'exact': true, 'notifications': true};
        }
        if (call.method == 'consumeStartSession') return null;
        final open = pendingOpen;
        pendingOpen = false;
        return open;
      });
      addTearDown(() {
        for (final channel in [database, alarms, timer, sounds]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Schedule').last);
      await tap(find.text('New session'));
      await tap(find.bySemanticsLabel(RegExp('^Session time')));

      // The time is turned on the dial: hours first, a turn being the day.
      Offset ring(double turns) {
        final dial = tester.getRect(
          find.bySemanticsLabel(RegExp('Alarm time')),
        );
        final a = turns * 2 * math.pi - math.pi / 2;
        return dial.center +
            Offset(math.cos(a), math.sin(a)) * dial.shortestSide / 2 * 0.75;
      }

      await tester.tapAt(ring(0.25));
      await tester.pumpAndSettle();
      expect(find.text('Hours'), findsOneWidget);
      await tap(find.byType(FocusedTime));
      expect(find.text('Minutes'), findsOneWidget);
      await tester.tapAt(ring(0.5));
      await tester.pumpAndSettle();
      expect(find.text('06:30'), findsWidgets);

      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tap(find.text('Create composite practice'));
      await tester.enterText(
        find.byType(TextFormField).first,
        'Morning session',
      );
      await tap(find.text('Add step'));
      expect(find.text('Practice set'), findsNothing);
      await tap(find.text('Kirtan').last);
      await tap(find.text('Add step'));
      await tap(find.text('Svadhyaya').last);
      await tap(find.text('Step ticks').last);
      await tap(save);
      expect(find.text('Morning session'), findsOneWidget);
      expect(saved, isNull);
      for (final day in ['Tue', 'Thu', 'Fri', 'Sat', 'Sun']) {
        await tap(find.text(day));
      }
      await tap(find.text('Ring duration'));
      expect(find.byType(SimpleDialogOption), findsNWidgets(5));
      await tap(find.text('3 min'));
      await tap(find.text('Alarm sound'));
      expect(find.byType(SimpleDialogOption), findsNWidgets(5));
      await tap(find.text('Kalimba'));
      await tap(find.byTooltip('Preview sound'));
      expect(preview?.method, 'preview');
      expect(preview?.arguments['id'], 'kalimba');
      expect(preview?.arguments['alarm'], isTrue);
      await tap(save);
      expect(practice?['setId'], scheduleSetId);
      expect(practice?['steps'], [
        {'practiceId': 'kirtan', 'seconds': 600},
        {'practiceId': 'svadhyaya', 'seconds': 0, 'tickSeconds': 30},
      ]);
      expect(practice?['ru'], 'Morning session');
      expect(saved?['minute'], 6 * 60 + 30);
      expect(saved?['weekdays'], 5);
      expect(saved?['enabled'], isTrue);
      expect(saved?['ringMinutes'], 3);
      expect(saved?['sound'], 'kalimba');
      expect(saved?['practices'], [
        {
          'id': 'custom_session',
          'ru': 'Morning session',
          'en': 'Morning session',
        },
      ]);
      expect(find.text('Morning session'), findsOneWidget);
      expect(find.text('Kirtan 10 · Svadhyaya'), findsOneWidget);

      pendingOpen = true;
      await messenger.handlePlatformMessage(
        alarms.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('openToday'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.text('New session').hitTestable(), findsNothing);
      expect(
        find.byTooltip('Practice entries\nRegularity coefficient — 0.5'),
        findsOneWidget,
      );
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('only the first completion advances the regularity ring', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const database = MethodChannel('dev.sadhana.diary/database');
    const timer = MethodChannel('dev.sadhana.diary/timer');
    final messenger = tester.binding.defaultBinaryMessenger;
    final today = dayKey(calendarDay(DateTime.now()));
    final entries = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(timer, (_) async => null);
    messenger.setMockMethodCallHandler(database, (call) async {
      switch (call.method) {
        case 'preferences':
          return {
            'active': ['lesson_2'],
            'language': 'en',
          };
        case 'days':
          return [
            if (entries.isNotEmpty) {'day': today, 'count': entries.length},
          ];
        case 'progress':
          return {
            'entries': entries,
            'schedules': {
              today: {'lesson_2': 127},
            },
          };
        case 'save':
          entries.add({
            ...Map<Object?, Object?>.from(call.arguments as Map),
            'id': entries.length + 1,
            'day': today,
            'saved_at': 0,
            'offset_minutes': 0,
          });
          return null;
      }
      fail('Unexpected database call: ${call.method}');
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(database, null);
      messenger.setMockMethodCallHandler(timer, null);
    });

    Future<void> logCompletion() async {
      await tester.tap(find.byTooltip('Log practice'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
    CustomPainter ring(String value) => ringPainter(
      tester,
      find.byTooltip('Practice entries\nRegularity coefficient — $value'),
    )!;
    final before = ring('0.5');
    await logCompletion();
    final after = ring('0.6');
    expect(after.shouldRepaint(before), isTrue);
    await logCompletion();
    expect(entries, hasLength(2));
    expect(ring('0.6').shouldRepaint(after), isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
