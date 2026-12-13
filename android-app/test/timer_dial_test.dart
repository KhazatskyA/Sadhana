import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_editor.dart';
import 'package:sadhana/ui.dart';

Widget _app(TimerScreen screen) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: const [Locale('ru'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  theme: diaryTheme(Brightness.light),
  home: screen,
);

/// A point on the dial's ring at [minutes] past twelve. The dial shrinks
/// once the alarm field appears under it, so it is measured afresh.
Offset _at(WidgetTester tester, double minutes) {
  final dial = tester.getRect(find.bySemanticsLabel(RegExp('Timer time')));
  final a = minutes / 60 * 2 * math.pi - math.pi / 2;
  return dial.center +
      Offset(math.cos(a), math.sin(a)) * dial.shortestSide / 2 * 0.75;
}

void main() {
  testWidgets('turning the dial sets the countdown before the start', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        TimerScreen(
          practice: practicesById['kirtan']!,
          store: const DiaryStore(),
          settings: const TimerSettings(),
          onSettingsChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('Sound alarm after'), findsNothing);

    // Touching the ring at three o'clock sets a quarter of an hour and
    // switches the alarm on.
    await tester.tapAt(_at(tester, 15));
    await tester.pumpAndSettle();
    expect(find.text('15:00'), findsOneWidget);
    expect(find.text('Sound alarm after'), findsOneWidget);

    Future<void> turn(double from, double to) async {
      final gesture = await tester.startGesture(_at(tester, from));
      for (var m = from; m <= to; m += 2.5) {
        await gesture.moveTo(_at(tester, m));
        await tester.pump();
      }
      await gesture.moveTo(_at(tester, to));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await turn(15, 30);
    expect(find.text('30:00'), findsOneWidget);

    // Past twelve the dial goes on into the next hour.
    await turn(45, 75);
    // Minutes run on past the hour, so the time keeps its two parts and
    // the swap to seconds still works.
    expect(find.text('75:00'), findsOneWidget);
    await tester.tap(find.text('75:00'));
    await tester.pumpAndSettle();
    await tester.tapAt(_at(tester, 20));
    await tester.pumpAndSettle();
    expect(find.text('75:20'), findsOneWidget);
  });

  testWidgets('the dial counts down and turning it moves the alarm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const timer = MethodChannel('dev.sadhana.diary/timer');
    final messenger = tester.binding.defaultBinaryMessenger;
    final moved = <int?>[];
    var elapsed = 5 * 60 + 3;
    messenger.setMockMethodCallHandler(timer, (call) async {
      switch (call.method) {
        case 'elapsed':
          return elapsed;
        case 'setWake':
          moved.add(call.arguments['seconds'] as int?);
          return null;
      }
      throw MissingPluginException(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(timer, null));
    // The screen reads the time from Android only while the app is in front.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await tester.pumpWidget(
      _app(
        TimerScreen(
          practice: practicesById['kirtan']!,
          store: const DiaryStore(),
          // The practice's settings say ten minutes; the session was moved
          // to end twenty minutes after the start.
          settings: const TimerSettings(wakeEnabled: true),
          onSettingsChanged: (_) {},
          resuming: true,
          initialElapsed: elapsed,
          sessionWake: (seconds: 20 * 60),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('14:57'), findsOneWidget);
    expect(find.text('Time left'), findsOneWidget);

    // Touching the ring at half past sets thirty minutes from now.
    await tester.tapAt(_at(tester, 30));
    await tester.pump(const Duration(milliseconds: 300));
    expect(moved, [elapsed + 30 * 60]);
    expect(find.text('30:00'), findsOneWidget);

    await tester.tapAt(_at(tester, 2));
    await tester.pump(const Duration(milliseconds: 300));
    expect(moved.last, elapsed + 2 * 60);
    expect(find.text('02:00'), findsOneWidget);

    // Once the time is up the alarm has rung and the dial counts on.
    elapsed += 2 * 60 + 41;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('+00:41'), findsOneWidget);
    expect(find.text('Alarm has rung'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with seconds inked in full the dial turns seconds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const database = MethodChannel('dev.sadhana.diary/database');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(database, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(database, null));

    await tester.pumpWidget(
      _app(
        TimerScreen(
          practice: practicesById['kirtan']!,
          store: const DiaryStore(),
          settings: const TimerSettings(wakeEnabled: true, wakeMinutes: 20),
          onSettingsChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('20:00'), findsOneWidget);

    // Minutes first: a touch at three o'clock is a quarter of an hour.
    await tester.tapAt(_at(tester, 15));
    await tester.pumpAndSettle();
    expect(find.text('15:00'), findsOneWidget);

    // Seconds next: the same touch is fifteen seconds, the minutes stay.
    await tester.tap(find.text('15:00'));
    await tester.pumpAndSettle();
    await tester.tapAt(_at(tester, 15));
    await tester.pumpAndSettle();
    expect(find.text('15:15'), findsOneWidget);

    // A turn past twelve carries the seconds into the next minute.
    final gesture = await tester.startGesture(_at(tester, 15));
    for (var s = 15.0; s <= 75; s += 2.5) {
      await gesture.moveTo(_at(tester, s));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('16:15'), findsOneWidget);

    // Back to minutes, the seconds are kept.
    await tester.tap(find.text('16:15'));
    await tester.pumpAndSettle();
    await tester.tapAt(_at(tester, 30));
    await tester.pumpAndSettle();
    expect(find.text('30:15'), findsOneWidget);
  });
}
