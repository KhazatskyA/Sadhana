import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/practice_sets.dart';

void main() {
  final example = File('../examples/strength.json').readAsStringSync();

  test('legacy definitions keep IDs; export is scoped and anonymizes IDs', () {
    final prefs = DiaryPreferences({
      'active': ['running'],
    });
    expect(prefs.catalog['running']!.setId, defaultSetId);
    final data = exportSet(const PracticeSet('private-id', 'Yoga'), [
      ...prefs.catalog.values,
      const Practice('local', 'Шаг', 'Step', setId: 'private-id', timed: true),
      const Practice(
        'plan',
        'План',
        'Plan',
        setId: 'private-id',
        timed: true,
        steps: [PracticeStep('local', 60), PracticeStep('local', 120)],
      ),
      const Practice('hidden', 'Х', 'X', setId: 'private-id', archived: true),
    ]);
    for (final value in [
      'local',
      'private-id',
      'running',
      'hidden',
      'active',
      'entries',
      'alarm',
      'audio',
    ]) {
      expect(data, isNot(contains(value)));
    }
    final wire = jsonDecode(data);
    expect(wire['practices']['rows'].length, 2);
    expect(wire['steps']['rows'], [
      ['p1', 'p0', 60],
      ['p1', 'p0', 120],
    ]);
    expect(parseSet(data)['practices'][1]['steps'][1]['seconds'], 120);
  });

  test('personal sessions stay out of default set exports', () {
    final data = exportSet(const PracticeSet(defaultSetId, 'Yoga'), [
      ...practices,
      const Practice(
        'local-session',
        'Личное',
        'Personal',
        setId: scheduleSetId,
        timed: true,
        steps: [PracticeStep('svadhyaya', 0)],
      ),
    ]);
    expect(parseSet(data)['practices'], hasLength(practices.length));
    expect(data, isNot(contains('Personal')));
  });

  test(
    'transport and file example, invalid references, unsupported fields and links',
    () {
      expect(parseSet(example)['practices'][2]['steps'].length, 3);
      for (final change in <void Function(dynamic)>[
        (d) => d['steps']['rows'][0][1] = 'c',
        (d) => d['practices']['rows'][0][3] = false,
        (d) => d['practices']['rows'][1][0] = 'a',
        (d) => d['set']['rows'][0][0] = '  ',
        (d) => d['set']['rows'][0][2] = 'file:///private',
        (d) => d['practices']['fields'][2] = 'entries',
        (d) => d['practices']['rows'][0].removeLast(),
        (d) => d['steps']['rows'][0][2] = 61,
        (d) => d['steps']['rows'][0][0] = 'invalid',
      ]) {
        final d = jsonDecode(example);
        change(d);
        expect(() => parseSet(jsonEncode(d)), throwsFormatException);
      }
    },
  );

  testWidgets(
    'catalog selects a set, preserves active practices and saves in selected set',
    (tester) async {
      const db = MethodChannel('dev.sadhana.diary/database');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      final messenger = tester.binding.defaultBinaryMessenger;
      final sets = <Map>[];
      Map? saved;
      messenger.setMockMethodCallHandler(timer, (_) async => null);
      messenger.setMockMethodCallHandler(db, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'active': ['kirtan'],
              'language': 'en',
              'sets': sets,
            };
          case 'saveSet':
            sets.add({
              'id': 'strength',
              ...jsonDecode(call.arguments['document']) as Map,
            });
            return 'strength';
          case 'savePractice':
            saved = {...call.arguments as Map, 'id': 'new'};
            return saved;
          case 'days':
          case 'entries':
            return [];
          case 'progress':
            return {'entries': [], 'schedules': {}};
        }
        throw UnimplementedError(call.method);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(db, null));
      addTearDown(() => messenger.setMockMethodCallHandler(timer, null));
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Edit list'));
      await tap(find.byTooltip('Manage sets'));
      await tap(find.text('Create set'));
      await tap(find.text('Save'));
      expect(find.text('Enter a name'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Strength');
      await tap(find.text('Save'));
      expect(find.text('Kirtan'), findsNothing);
      await tap(find.text('Add practice'));
      await tester.enterText(find.byType(TextFormField).first, 'Squats');
      await tap(find.text('Save'));
      expect(saved?['setId'], 'strength');
      await tap(find.byType(BackButton));
      expect(find.text('Squats'), findsOneWidget);
      expect(find.text('Kirtan'), findsOneWidget);
    },
  );
}
