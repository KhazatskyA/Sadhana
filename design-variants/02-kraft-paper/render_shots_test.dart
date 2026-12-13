import 'dart:math' as math;
// Renders screens of the app to PNG for the design comparison page.
// Run: flutter test test/zz_shots_test.dart --update-goldens
// Not a regular test: delete or skip in CI.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_editor.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/ui.dart';

const _flutter = 'C:/Users/Saayroky/flutter/bin/cache/artifacts/material_fonts';

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    final bytes = File(file).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dark = Platform.environment['SHOTS_DARK'] == '1';
  final prefix = dark ? 'dark-' : '';

  setUpAll(() async {
    await _font('Lora', ['assets/fonts/Lora.ttf']);
    await _font('Caveat', ['assets/fonts/Caveat.ttf']);
    await _font('Roboto', [
      '$_flutter/roboto-regular.ttf',
      '$_flutter/roboto-medium.ttf',
    ]);
    await _font('MaterialIcons', ['$_flutter/materialicons-regular.otf']);
  });

  testWidgets('shots', (tester) async {
    // Real soft shadows instead of the test default black outline.
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.view.reset);

    final messenger = tester.binding.defaultBinaryMessenger;
    final day = calendarDay(DateTime.now());
    String key(int back) => dayKey(day.subtract(Duration(days: back)));
    var nextId = 1;
    Map<Object?, Object?> row(
      String practice,
      int back,
      int rating, {
      int? minutes,
      String? comment,
      int hour = 7,
    }) => {
      'id': nextId++,
      'practice_id': practice,
      'day': key(back),
      'saved_at': day
          .subtract(Duration(days: back))
          .add(Duration(hours: hour))
          .millisecondsSinceEpoch,
      'offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
      'rating': rating,
      'duration_seconds': minutes == null ? null : minutes * 60,
      'comment': comment,
      'measured': 0,
    };
    final rows = <Map<Object?, Object?>>[
      row('guru_sakash', 0, 8, minutes: 10, hour: 6),
      row('asanas', 0, 7, minutes: 25, comment: 'Мягко, без спешки'),
      row('lesson_1', 0, 9, minutes: 20, hour: 7),
      for (var back = 1; back < 21; back++) ...[
        row('guru_sakash', back, 5 + back % 5, minutes: 10, hour: 6),
        if (back % 2 == 0) row('asanas', back, 6 + back % 4, minutes: 20),
        if (back % 3 != 0) row('lesson_1', back, 7, minutes: 15),
        if (back % 4 == 0) row('kirtan', back, 8, minutes: 30, hour: 19),
      ],
    ];
    const active = [
      'guru_sakash',
      'lesson_1',
      'asanas',
      'kirtan',
      'svadhyaya',
      'running',
    ];
    const database = MethodChannel('dev.sadhana.diary/database');
    messenger.setMockMethodCallHandler(database, (call) async {
      switch (call.method) {
        case 'preferences':
          return {'active': active, 'language': 'ru', 'interval': 30};
        case 'days':
          final counts = <String, int>{};
          for (final r in rows) {
            counts.update(r['day'] as String, (c) => c + 1, ifAbsent: () => 1);
          }
          return [
            for (final e in counts.entries) {'day': e.key, 'count': e.value},
          ];
        case 'progress':
          return {'entries': rows, 'schedules': {}};
        case 'entries':
          final first = call.arguments['first'] as String;
          final last = call.arguments['last'] as String;
          return rows.where((r) {
            final d = r['day'] as String;
            return d.compareTo(first) >= 0 && d.compareTo(last) <= 0;
          }).toList();
        case 'practiceEntries':
          return rows
              .where((r) => r['practice_id'] == call.arguments['id'])
              .toList();
        case 'practiceAlarms':
          return [
            {
              'id': 'a1',
              'minute': 6 * 60,
              'weekdays': 127,
              'enabled': true,
              'practiceIds': ['guru_sakash', 'asanas'],
            },
            {
              'id': 'a2',
              'minute': 19 * 60 + 30,
              'weekdays': 31,
              'enabled': false,
              'practiceIds': ['kirtan'],
            },
          ];
      }
      return null;
    });
    for (final name in [
      'dev.sadhana.diary/timer',
      'dev.sadhana.diary/sounds',
      'dev.sadhana.diary/alarms',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'elapsed') return 0;
        if (call.method == 'selections') {
          return {'finish': 'singing_bowl', 'tick': 'bell'};
        }
        if (call.method == 'permissions') {
          return {'exact': true, 'notifications': true};
        }
        return null;
      });
    }

    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(() async {
      for (final doodle in Doodle.values) {
        final loader = SvgAssetLoader(doodle.asset);
        await svg.cache.putIfAbsent(
          loader.cacheKey(null),
          () => loader.loadBytes(null),
        );
      }
      await precacheImage(const AssetImage('assets/paper.jpg'), context);
      await precacheImage(const AssetImage('assets/paper_dark.jpg'), context);
      await precacheImage(const AssetImage('assets/grain.png'), context);
    });
    await tester.pumpAndSettle();

    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/$prefix$name.png'),
      );
    }

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.pop();
      await tester.pumpAndSettle();
    }

    await shot('today');
    await tap(find.byTooltip('Добавить выполнение'));
    await shot('entry');
    await back();
    await tap(find.byTooltip('Открыть таймер'));
    await shot('timer');
    // Turning the dial to twenty minutes sets the wake-up alarm.
    final dial = tester.getRect(find.bySemanticsLabel(RegExp('Время таймера')));
    final ring = dial.shortestSide / 2 * 0.75;
    final a = 20 / 60 * 2 * math.pi - math.pi / 2;
    await tester.tapAt(dial.center + Offset(math.cos(a), math.sin(a)) * ring);
    await tester.pumpAndSettle();
    await shot('timer-set');
    await back();
    await tap(find.text('Асаны'));
    await shot('entries');
    await back();
    await tap(find.text('История'));
    await shot('history');
    await tap(find.text('Прогресс'));
    await shot('progress');
    await tap(find.text('Ещё'));
    await shot('more');
    await tap(find.text('Каталог практик'));
    await shot('catalog');
    await back();
    await tap(find.text('Будильники'));
    await shot('alarms');
    await tap(find.text('Добавить'));
    await shot('alarm-edit');
    await back();
    await back();
    await tap(find.text('Звуки'));
    await shot('sounds');
    await back();
    await tap(find.text('Резервная копия'));
    await shot('backup');
    await back();

    // A timer in the middle of a session, with ticks and a wake-up alarm.
    await tester.pumpWidget(
      MaterialApp(
        theme: diaryTheme(Brightness.light),
        darkTheme: diaryTheme(Brightness.dark),
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        home: TimerScreen(
          practice: practicesById['lesson_3']!,
          store: const DiaryStore(),
          resuming: true,
          initialElapsed: 23 * 60 + 17,
          settings: const TimerSettings(
            ticksEnabled: true,
            wakeEnabled: true,
            wakeMinutes: 40,
          ),
          onSettingsChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shot('timer-running');
    await tester.tap(find.text('Тики каждые 30 с'));
    await shot('timer-signals');
    await tester.pumpWidget(const SizedBox());
  });
}
