import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/number_picker.dart';

import 'picker_helpers.dart';

const _db = MethodChannel('dev.sadhana.diary/database');
const _timer = MethodChannel('dev.sadhana.diary/timer');
const _sounds = MethodChannel('dev.sadhana.diary/sounds');
const _alarms = MethodChannel('dev.sadhana.diary/alarms');

class _Device {
  final saved = <String, Map>{};
  final catalog = <String, Map>{};
  final alarms = <Map>[];
  final active = ['kirtan'];
  final calls = <String>[];
  final previews = <Map>[];
  bool allowed = true;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_timer, (call) async {
      calls.add(call.method);
      return null;
    });
    messenger.setMockMethodCallHandler(_sounds, (call) async {
      if (call.method == 'preview') previews.add(call.arguments as Map);
      return null;
    });
    messenger.setMockMethodCallHandler(_alarms, (call) async {
      if (call.method == 'permissions') {
        return {'exact': allowed, 'notifications': false};
      }
      return false;
    });
    messenger.setMockMethodCallHandler(_db, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'preferences':
          return {
            'language': 'en',
            'active': active,
            'catalog': catalog.values.toList(),
            'reminders': saved.values.toList(),
          };
        case 'practiceAlarms':
          return alarms;
        case 'savePractice':
          final args = call.arguments as Map;
          final id = args['id'] as String? ?? 'new_id';
          final config = args['reminder'] as Map?;
          if (config == null) {
            saved.remove(id);
          } else {
            saved[id] = {
              ...config,
              'practiceId': id,
              'startedAt': saved[id]?['startedAt'] ?? 0,
            };
          }
          if (args['id'] == null) active.add(id);
          return catalog[id] = {...args, 'id': id, 'reminder': saved[id]};
        case 'progress':
          return {'entries': [], 'schedules': {}};
        case 'setPracticeReminder':
          final args = call.arguments as Map;
          if (!allowed && args['enabled'] == true) {
            throw PlatformException(code: 'alarm_permission');
          }
          final id = args['practiceId'] as String;
          return saved[id] = {
            ...saved[id]!,
            'startedAt': args['enabled'] == true ? 1000 : 0,
          };
      }
      fail('Unexpected call ${call.method}');
    });
    addTearDown(() {
      for (final channel in [_timer, _alarms, _db, _sounds]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
  }
}

extension on WidgetTester {
  Future<void> hit(Finder item) async {
    await ensureVisible(item);
    await pumpAndSettle();
    await tap(item);
    await pumpAndSettle();
  }
}

void main() {
  final off = find.byIcon(Icons.notifications_none_rounded);
  final on = find.byIcon(Icons.notifications_active_rounded);
  final back = find.byType(BackButton);
  final play = find.byTooltip('Open timer');

  Future<void> editKirtan(WidgetTester tester) async {
    await tester.hit(find.byTooltip('Edit list'));
    await tester.hit(find.text('My practices'));
    final card = find
        .ancestor(of: find.text('Kirtan'), matching: find.byType(Column))
        .first;
    await tester.hit(find.descendant(of: card, matching: find.text('Edit')));
  }

  Future<void> saveAndReturn(WidgetTester tester) async {
    await tester.hit(find.text('Save'));
    await tester.hit(back);
    await tester.hit(back);
  }

  testWidgets(
    'catalog configures a stopped bell, Today toggles it in one tap',
    (tester) async {
      final device = _Device();
      await device.start(tester);
      await tester.hit(play);
      expect(find.text('Reminder'), findsNothing);
      await tester.hit(back);
      await editKirtan(tester);
      await tester.hit(find.text('Reminder'));
      expect(find.text('Interval ticks'), findsNothing);
      final field = tester.widget<NumberPickerField>(numberField('Interval'));
      expect(field.minimum, 1);
      expect(field.maximum, 300);
      await pickNumber(tester, 'Interval', {'whole-2': 0, 'whole-1': 1});
      await tester.hit(find.text('Sound'));
      await tester.hit(find.byTooltip('Preview Wood tap'));
      expect(device.previews.single, {'id': 'wood', 'alarm': true});
      await tester.hit(find.text('Wood tap'));
      await saveAndReturn(tester);
      expect(device.saved['kirtan']?['minutes'], 1);
      expect(device.saved['kirtan']?['sound'], 'wood');
      expect(device.saved['kirtan']?['startedAt'], 0);
      expect(find.byTooltip('Practice reminder'), findsNothing);
      expect(play, findsNothing);
      final muted = tester.widget<Icon>(off).color;
      await tester.hit(off);
      expect(tester.widget<Icon>(on).color, isNot(muted));
      expect(device.saved['kirtan']?['startedAt'], 1000);
      expect(device.calls, isNot(contains('start')));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      await tester.hit(on);
      expect(device.saved['kirtan']?['startedAt'], 0);
      expect(off, findsOneWidget);
      expect(device.calls, isNot(contains('save')));
      await editKirtan(tester);
      await pickNumber(tester, 'Interval', {}, commit: false);
      await tester.hit(find.byTooltip('Add digit'));
      await setWheel(tester, 'whole-3', 3);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNull,
      );
      await setWheel(tester, 'whole-1', 0);
      await tester.hit(find.text('Done'));
      await tester.hit(find.text('Sound'));
      await tester.hit(find.byTooltip('Preview Kalimba'));
      expect(device.previews.last, {'id': 'kalimba', 'alarm': true});
      await tester.hit(find.text('Kalimba'));
      await saveAndReturn(tester);
      expect(device.saved['kirtan']?['sound'], 'kalimba');
      expect(find.byTooltip('Turn on reminder · 300 min'), findsOneWidget);
      await tester.hit(off);
      await editKirtan(tester);
      await tester.hit(find.text('No timer'));
      await saveAndReturn(tester);
      expect(device.saved, isEmpty);
      expect(off, findsNothing);
      expect(on, findsNothing);
      expect(play, findsNothing);
      expect(find.byTooltip('Log practice'), findsOneWidget);
      await editKirtan(tester);
      await tester.hit(find.text('Regular timer'));
      await saveAndReturn(tester);
      expect(play, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'an existing reminder is shared across schedules, with permission requested only on start',
    (tester) async {
      final device = _Device()..allowed = false;
      device.saved['kirtan'] = {
        'practiceId': 'kirtan',
        'minutes': 25,
        'sound': 'wood',
        'startedAt': 0,
      };
      for (final minute in [420, 1080]) {
        device.alarms.add({
          'id': 'alarm$minute',
          'minute': minute,
          'weekdays': 127,
          'enabled': true,
          'practiceIds': ['kirtan'],
        });
      }
      await device.start(tester);
      expect(off, findsNWidgets(2));
      expect(play, findsNothing);
      await tester.hit(off.first);
      await tester.hit(find.text('Settings'));
      expect(device.calls, contains('openAlarmSettings'));
      expect(device.saved['kirtan']?['startedAt'], 0);
      device.allowed = true;
      await tester.hit(off.first);
      expect(on, findsNWidgets(2));
      await tester.hit(on.last);
      expect(off, findsNWidgets(2));
      expect(device.calls, isNot(contains('start')));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a new practice is configured without starting an alarm and cancelling an edit keeps its mode',
    (tester) async {
      final device = _Device();
      await device.start(tester);
      await tester.hit(find.byTooltip('Edit list'));
      await tester.hit(find.text('My practices'));
      await tester.hit(find.text('Add practice'));
      await tester.enterText(find.byType(TextFormField).first, 'Posture');
      await tester.hit(find.text('Reminder'));
      await saveAndReturn(tester);
      expect(device.saved['new_id']?['minutes'], 30);
      expect(device.saved['new_id']?['startedAt'], 0);
      expect(device.calls, isNot(contains('setPracticeReminder')));
      expect(off, findsOneWidget);
      expect(play, findsOneWidget);
      await editKirtan(tester);
      await tester.hit(find.text('Reminder'));
      await tester.hit(back);
      await tester.hit(back);
      await tester.hit(back);
      expect(play, findsOneWidget);
      expect(off, findsOneWidget);
      expect(device.saved.containsKey('kirtan'), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
