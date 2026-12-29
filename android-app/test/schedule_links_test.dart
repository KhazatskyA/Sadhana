import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/practice_alarms.dart';

const _plan = Practice(
  'custom_plan',
  'Вечер',
  'Evening',
  timed: true,
  setId: scheduleSetId,
  steps: [PracticeStep('kirtan', 120), PracticeStep('lesson_2', 0)],
);

Map<String, Object?> _alarm(String id, int minute, String practice) => {
  'id': id,
  'minute': minute,
  'weekdays': 127,
  'enabled': true,
  'practiceIds': [practice],
  'ringMinutes': 3,
  'sound': 'kalimba',
};

class _Schedule {
  final rows = <Map<String, Object?>>[];
  final log = <Map>[];
  final timerCalls = <MethodCall>[];
  final edits = <Map>[];
  final practicesSaved = <Map>[];
  String? notification;
  String? lastSet;
  final active = {'kirtan', 'lesson_2'};
  final catalog = <Practice>[_plan];
  Map? running;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 870);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger = tester.binding.defaultBinaryMessenger;
    const db = MethodChannel('dev.sadhana.diary/database');
    const alarms = MethodChannel('dev.sadhana.diary/alarms');
    const timer = MethodChannel('dev.sadhana.diary/timer');
    messenger.setMockMethodCallHandler(alarms, (call) async {
      if (call.method == 'permissions') {
        return {'exact': true, 'notifications': true};
      }
      if (call.method == 'consumeStartSession' && notification != null) {
        return {'practiceId': 'kirtan', 'alarmId': notification};
      }
      return false;
    });
    messenger.setMockMethodCallHandler(timer, (call) async {
      timerCalls.add(call);
      switch (call.method) {
        case 'start':
          running = {...call.arguments as Map, 'elapsed': 120};
          return null;
        case 'elapsed':
          return running?['elapsed'];
        case 'session':
          return running;
        case 'finish':
          running = null;
          return 120;
        default:
          throw UnimplementedError(call.method);
      }
    });
    messenger.setMockMethodCallHandler(db, (call) async {
      final args = call.arguments as Map?;
      switch (call.method) {
        case 'preferences':
          return {
            'language': 'en',
            'active': active.toList(),
            'lastPracticeSet': lastSet,
            'catalog': [for (final p in catalog) p.toMap()],
            'sets': [
              if (catalog.any((p) => p.setId == 'extra'))
                {'id': 'extra', 'name': 'Yoga'},
            ],
          };
        case 'progress':
          return {'entries': log, 'schedules': {}};
        case 'practiceAlarms':
          return rows;
        case 'savePracticeAlarm':
          final id = args!['id'] ?? 'new-${edits.length}';
          edits.add(args);
          rows.removeWhere((r) => r['id'] == id);
          rows.add({
            ...args.cast<String, Object?>(),
            'id': id,
            'practiceIds': [(args['practices'] as List).single['id']],
          });
          return rows;
        case 'deletePracticeAlarm':
          rows.removeWhere((r) => r['id'] == args!['id']);
          return rows;
        case 'setPracticeAlarmEnabled':
          rows.singleWhere((r) => r['id'] == args!['id'])['enabled'] =
              args!['enabled'];
          return rows;
        case 'savePractice':
          practicesSaved.add(args!);
          final id = args['id'] ?? 'custom_new';
          if (args['id'] == null) active.add(id as String);
          if (args['archived'] == true) active.remove(id);
          final saved = {...args, 'id': id};
          catalog.removeWhere((p) => p.id == id);
          catalog.add(Practice.from(saved));
          return saved;
        case 'setLastPracticeSet':
          lastSet = args!['id'] as String;
          return null;
        case 'setActive':
          final id = args!['id'] as String;
          if (args['active'] as bool) {
            active.add(id);
          } else {
            active.remove(id);
          }
          return null;
        case 'saveComposite':
          for (final entry in args!['entries'] as List) {
            log.add({
              ...entry as Map,
              'id': log.length + 1,
              'alarm_id': args['alarm_id'],
              'composite_id': args['practiceId'],
              'run_id': 'run',
              'saved_at': 0,
              'offset_minutes': 0,
              'measured': 0,
            });
          }
          return 'run';
        case 'save':
          log.add({
            ...args!,
            'id': log.length + 1,
            'saved_at': 0,
            'offset_minutes': 0,
            'measured': 0,
          });
          return null;
        case 'setTimerSettings':
          return null;
        default:
          throw UnimplementedError(call.method);
      }
    });
    addTearDown(() {
      for (final channel in [db, alarms, timer]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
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
  testWidgets(
    'a personal composite created in the catalog is available on Today and in the schedule',
    (tester) async {
      final schedule = _Schedule();
      schedule.catalog
        ..clear()
        ..add(const Practice('custom_rest', 'Отдых', 'Rest', setId: 'extra'));
      await schedule.open(tester);
      final back = find.byType(BackButton);
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.tapVisible(find.byTooltip('Edit list'));
      await tester.tapVisible(find.text('Personal composites'));
      expect(find.byType(SwitchListTile), findsNothing);
      await tester.tapVisible(find.text('Create composite practice'));
      expect(find.text('New composite practice'), findsOneWidget);
      expect(find.text('Composite practice'), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, 'Sunrise');
      await tester.tapVisible(find.text('Add step'));
      await tester.tapVisible(find.text('Kirtan'));
      await tester.tapVisible(find.text('Add step'));
      await tester.tapVisible(find.text('My practices'));
      await tester.tapVisible(find.text('Yoga').last);
      await tester.tapVisible(find.text('Rest'));
      await tester.tapVisible(save);
      final saved = schedule.practicesSaved.single;
      expect(saved['setId'], scheduleSetId);
      expect(saved['steps'], [
        {'practiceId': 'kirtan', 'seconds': 600},
        {'practiceId': 'custom_rest', 'seconds': 0},
      ]);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      await tester.tapVisible(find.byTooltip('Open timer'));
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Rest'), findsOneWidget);
      await tester.tapVisible(back);
      await tester.tapVisible(back);
      await tester.tapVisible(back);
      await tester.tapVisible(find.text('Personal composites'));
      expect(schedule.lastSet, scheduleSetId);
      await tester.tapVisible(find.byTooltip('Open timer'));
      expect(find.text('Sunrise'), findsOneWidget);
      await tester.tapVisible(back);
      await tester.tapVisible(find.text('Schedule').last);
      await tester.tapVisible(find.text('New session'));
      await tester.tapVisible(find.text('Choose practice'));
      await tester.tapVisible(find.text('Sunrise'));
      await tester.tapVisible(save);
      expect(schedule.rows.single['practiceIds'], ['custom_new']);
      await tester.tapVisible(find.text('Today').last);
      expect(find.text('Sunrise'), findsOneWidget);
      expect(find.byTooltip('Open session'), findsOneWidget);
      expect(find.text('Personal composites'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'saving from the schedule activates the practice even when the alarm is cancelled',
    (tester) async {
      final schedule = _Schedule();
      schedule.catalog.clear();
      await schedule.open(tester);
      final back = find.byType(BackButton);
      await tester.tapVisible(find.text('Schedule').last);
      await tester.tapVisible(find.text('New session'));
      await tester.tapVisible(find.text('Create composite practice'));
      await tester.enterText(find.byType(TextFormField).first, 'Sunset');
      await tester.tapVisible(find.text('Add step'));
      await tester.tapVisible(find.text('Second Lesson'));
      await tester.tapVisible(find.text('Save'));
      await tester.tapVisible(back);
      expect(schedule.rows, isEmpty);
      await tester.tapVisible(find.text('Today').last);
      await tester.tapVisible(find.text('Personal composites'));
      expect(find.text('Sunset'), findsOneWidget);
      await tester.tapVisible(find.byTooltip('Edit list'));
      await tester.tapVisible(find.text('Personal composites'));
      await tester.tapVisible(find.text('Edit'));
      expect(find.text('1. Second Lesson'), findsOneWidget);
      expect(find.text('Until done'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(1), 'Evening');
      await tester.tapVisible(find.text('Save'));
      expect(schedule.practicesSaved.last['id'], 'custom_new');
      expect(schedule.catalog.single.en, 'Evening');
      await tester.tapVisible(find.byType(SwitchListTile));
      await tester.tapVisible(back);
      await tester.tapVisible(back);
      expect(find.text('Personal composites'), findsNothing);
      await tester.tapVisible(find.text('Schedule').last);
      await tester.tapVisible(find.text('New session'));
      await tester.tapVisible(find.text('Choose practice'));
      await tester.tapVisible(find.text('Evening'));
      await tester.tapVisible(find.text('Save'));
      expect(schedule.rows.single['practiceIds'], ['custom_new']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a schedule reuses a personal composite and can be copied, toggled and removed independently',
    (tester) async {
      final schedule = _Schedule()..rows.add(_alarm('first', 390, _plan.id));
      await schedule.open(tester);
      await tester.tapVisible(find.text('Schedule').last);
      await tester.tapVisible(find.text('Evening'));
      await tester.tapVisible(find.byTooltip('More actions'));
      await tester.tapVisible(find.text('Duplicate'));
      await tester.tapVisible(find.text('Mon'));
      await tester.tapVisible(find.text('Save'));
      expect(schedule.edits.single['id'], isNull);
      expect(schedule.rows.map((r) => r['weekdays']), [127, 126]);
      expect(schedule.rows.last['ringMinutes'], 3);
      expect(schedule.rows.last['sound'], 'kalimba');
      expect(schedule.rows.last['practiceIds'], [_plan.id]);
      expect(find.text('Evening'), findsNWidgets(2));
      await tester.tapVisible(find.byType(Switch).first);
      expect(schedule.rows.map((r) => r['enabled']), [false, true]);
      await tester.tapVisible(find.text('Evening').first);
      await tester.tapVisible(find.byTooltip('More actions'));
      await tester.tapVisible(find.text('Delete'));
      await tester.tapVisible(find.widgetWithText(FilledButton, 'Delete'));
      expect(schedule.rows.single['id'], 'new-0');
      expect(find.text('Evening'), findsOneWidget);
      await tester.tapVisible(find.text('New session'));
      await tester.tapVisible(find.text('Choose practice'));
      await tester.tapVisible(find.text('Evening'));
      await tester.tapVisible(find.text('Save'));
      expect(schedule.rows.last['practiceIds'], [_plan.id]);
      expect(find.text('Evening'), findsNWidgets(2));
      expect(schedule.practicesSaved, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'editing a personal composite updates both schedules and preserves open steps',
    (tester) async {
      final schedule = _Schedule()
        ..rows.addAll([
          _alarm('am', 390, _plan.id),
          _alarm('pm', 1140, _plan.id),
        ]);
      await schedule.open(tester);
      await tester.tapVisible(find.text('Schedule').last);
      await tester.tapVisible(find.text('Evening').first);
      await tester.tapVisible(find.text('Edit composite practice'));
      await tester.enterText(find.byType(TextFormField).at(1), 'Stretching');
      await tester.tapVisible(find.text('Save'));
      await tester.tapVisible(find.byType(BackButton));
      expect(schedule.edits, isEmpty);
      expect(schedule.practicesSaved.single['id'], _plan.id);
      expect(schedule.practicesSaved.single['steps'], _plan.toMap()['steps']);
      expect(find.text('Stretching'), findsNWidgets(2));

      await tester.tapVisible(find.text('Today').last);
      await tester.tapVisible(find.byTooltip('Edit list'));
      await tester.tapVisible(find.text('Personal composites'));
      expect(find.text('Stretching'), findsOneWidget);
      await tester.tapVisible(find.text('Edit'));
      await tester.enterText(find.byType(TextFormField).at(1), 'Morning');
      await tester.tapVisible(find.byTooltip('Move down').first);
      await tester.tapVisible(find.text('Save'));
      await tester.tapVisible(find.byType(BackButton));
      await tester.tapVisible(find.byType(BackButton));
      expect(find.text('Morning'), findsNWidgets(2));
      await tester.tapVisible(find.text('Schedule').last);
      expect(find.text('Morning'), findsNWidgets(2));
      expect(find.text('Second Lesson · Kirtan 2'), findsNWidgets(2));
      expect(schedule.practicesSaved.last['id'], _plan.id);
      expect(schedule.edits, isEmpty);
      expect(schedule.active.contains(_plan.id), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a composite run completes only its own schedule, not a separately scheduled step',
    (tester) async {
      final schedule = _Schedule()
        ..rows.addAll([
          _alarm('am', 390, _plan.id),
          _alarm('noon', 720, 'kirtan'),
          _alarm('pm', 1140, _plan.id),
        ]);
      await schedule.open(tester);
      await tester.tapVisible(find.byTooltip('Open session').last);
      await tester.tapVisible(find.text('No timer'));
      await tester.tapVisible(find.widgetWithText(FilledButton, 'Save'));
      expect(schedule.log.map((e) => e['alarm_id']), ['pm', 'pm']);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.byTooltip('Open timer'), findsOneWidget);
      expect(find.byTooltip('Open session'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('two times for one practice are logged separately on Today', (
    tester,
  ) async {
    final schedule = _Schedule()
      ..rows.addAll([
        _alarm('pm', 1140, 'kirtan'),
        _alarm('am', 390, 'kirtan'),
      ]);
    await schedule.open(tester);
    expect(find.text('Kirtan'), findsNWidgets(2));
    expect(find.byTooltip('Open timer'), findsNWidgets(2));
    await tester.tapVisible(find.byTooltip('Log practice').at(1));
    await tester.tapVisible(find.widgetWithText(FilledButton, 'Save'));
    expect(schedule.log.single['alarm_id'], 'pm');
    expect(find.byTooltip('Session entries'), findsOneWidget);
    expect(find.byTooltip('Open timer'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await tester.tapVisible(find.byTooltip('Open timer'));
    await tester.tapVisible(find.text('Start'));
    expect(schedule.running!['alarmId'], 'am');
    await tester.tapVisible(find.text('Stop'));
    await tester.tapVisible(find.widgetWithText(FilledButton, 'Save'));
    expect(schedule.log.last['alarm_id'], 'am');
    expect(find.text('2/2'), findsOneWidget);
    expect(find.byTooltip('Open timer'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'selecting an untimed practice logs it without starting a timer',
    (tester) async {
      final schedule = _Schedule();
      await schedule.open(tester);
      await tester.tapVisible(find.text('Schedule').last);
      await tester.tapVisible(find.text('New session'));
      await tester.tapVisible(find.text('Choose practice'));
      await tester.tapVisible(find.text('Personal composites'));
      await tester.tapVisible(find.text('My practices').last);
      await tester.tapVisible(find.text('Second Lesson'));
      await tester.tapVisible(find.text('Save'));
      expect(schedule.rows.single['practiceIds'], ['lesson_2']);
      await tester.tapVisible(find.text('Today').last);
      expect(find.text('Second Lesson'), findsOneWidget);
      await tester.tapVisible(find.text('Second Lesson'));
      await tester.tapVisible(find.widgetWithText(FilledButton, 'Save'));
      expect(schedule.log.single['practice_id'], 'lesson_2');
      expect(schedule.log.single['alarm_id'], 'new-0');
      expect(schedule.timerCalls.any((c) => c.method == 'start'), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Start from a notification opens the right regular timer', (
    tester,
  ) async {
    final schedule = _Schedule()
      ..rows.add(_alarm('pm', 1140, 'kirtan'))
      ..notification = 'pm';
    await schedule.open(tester);
    expect(schedule.running!['practiceId'], 'kirtan');
    expect(schedule.running!['alarmId'], 'pm');
    expect(find.text('Stop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('unlinked composites stay selectable but are not scheduled', () {
    final catalog = {...practicesById, _plan.id: _plan};
    expect(scheduledSessions(catalog, []), isEmpty);
    final sessions = scheduledSessions(catalog, [
      PracticeAlarm.from(_alarm('pm', 1200, _plan.id)),
      PracticeAlarm.from(_alarm('am', 420, _plan.id)),
    ]);
    expect(sessions.map((s) => s.alarm.id), ['am', 'pm']);
    expect(sessions.every((s) => identical(s.practice, _plan)), isTrue);
  });
}
