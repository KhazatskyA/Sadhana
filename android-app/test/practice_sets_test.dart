import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/practice_sets.dart';
import 'package:sadhana/set_controls.dart';

class _Server extends SetServer {
  String? data;
  String? requested;
  @override
  Future<String> download(String uid) async {
    requested = uid;
    return data ?? (throw const HttpException('404'));
  }

  @override
  Future<List<Map>> published(int offset) async => [];
}

void main() {
  final example = File('../examples/strength.json').readAsStringSync();

  test('public sets import with a complete timed session', () {
    for (final (file, minutes) in [
      ('home-strength', 16),
      ('yoga', 12),
      ('focus', 30),
      ('tidy', 10),
      ('journal', 8),
    ]) {
      final doc = parseSet(
        File('../examples/public/$file.json').readAsStringSync(),
      );
      final members = [
        for (final row in doc['practices'])
          Practice.from({...row as Map, 'archived': false}),
      ];
      final session = members.singleWhere((p) => p.isComposite);
      expect(session.totalSeconds, minutes * 60, reason: file);
      expect(
        session.steps.map((s) => s.practiceId).toSet(),
        members.where((p) => p.canBeStep).map((p) => p.id).toSet(),
        reason: file,
      );
    }
  });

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

  test(
    'version 2 preserves mixed step ticks and rejects invalid intervals',
    () {
      final data = exportSet(const PracticeSet(defaultSetId, 'Test'), const [
        Practice('step', 'Этап', 'Step', timed: true),
        Practice(
          'plan',
          'План',
          'Plan',
          timed: true,
          steps: [
            PracticeStep('step', 60),
            PracticeStep('step', 60, tickSeconds: 0),
            PracticeStep('step', 60, tickSeconds: 9),
          ],
        ),
      ]);
      final wire = jsonDecode(data);
      expect(wire['version'], 2);
      final steps = PracticeStep.fromList(
        parseSet(data)['practices'][1]['steps'],
      );
      expect(steps.map((s) => s.withSeconds(120).tickSeconds), [null, 0, 9]);
      for (final invalid in [-1, 1.5, 0x80000000, '15']) {
        wire['steps']['rows'][0][3] = invalid;
        expect(() => parseSet(jsonEncode(wire)), throwsFormatException);
      }
    },
  );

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

  testWidgets('UID is copied, used for refresh and kept on download', (
    tester,
  ) async {
    const uid = 'abcdef0123456789abcdef0123456789abcdef0123456789';
    const db = MethodChannel('dev.sadhana.diary/database');
    final messenger = tester.binding.defaultBinaryMessenger;
    final server = _Server();
    final saves = <Map>[];
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    messenger.setMockMethodCallHandler(db, (call) async {
      expect(call.method, 'saveSet');
      saves.add(call.arguments as Map);
      return 'new';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(db, null));
    await tester.pumpWidget(
      MaterialApp(
        home: CatalogScreen(
          sets: const {},
          catalog: practices,
          defaultUid: uid,
          server: server,
          detail: (_) => const SizedBox(),
          onSaved: () async {},
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Copy UID'));
    expect(copied, uid);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(find.byTooltip('Update from server'));
    expect(server.requested, uid);
    expect(find.text('This set is not on the server.'), findsOneWidget);
    expect(saves, isEmpty);
    server.data = example;
    await tap(find.byTooltip('Update from server'));
    await tap(find.text('Cancel'));
    expect(saves, isEmpty);
    await tap(find.byTooltip('Update from server'));
    await tap(find.text('Update'));
    expect(saves.single['id'], defaultSetId);
    expect(saves.single['uid'], uid);
    final wire = parseSet(
      exportSet(
        const PracticeSet(defaultSetId, 'Test', uid: uid),
        practices.reversed,
        forServer: true,
      ),
    );
    expect(
      saves.single['current'][0]['remoteId'],
      wire['practices'].last['id'],
    );
    await tap(find.text('Public sets and UID'));
    await tester.enterText(find.byType(TextField), uid);
    await tester.pump();
    await tap(find.byTooltip('Download'));
    await tap(find.text('Add'));
    expect(saves.last['id'], isNull);
    expect(saves.last['uid'], uid);
    expect(saves.last['current'], isNull);
  });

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
          case 'setLastPracticeSet':
            return null;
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
      expect(find.byType(SwitchListTile), findsNothing);
      await tap(find.text('Create set'));
      await tap(find.text('Save'));
      expect(find.text('Enter a name'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Strength');
      await tap(find.text('Save'));
      expect(find.text('Kirtan'), findsNothing);
      await tap(find.text('Strength'));
      await tap(find.text('Add practice'));
      await tester.enterText(find.byType(TextFormField).first, 'Squats');
      await tap(find.text('Save'));
      expect(saved?['setId'], 'strength');
      await tap(find.byType(BackButton));
      await tap(find.byType(BackButton));
      expect(find.text('Kirtan'), findsOneWidget);
      expect(find.text('Squats'), findsNothing);
      await tap(find.text('Strength'));
      expect(find.text('Squats'), findsOneWidget);
      expect(find.text('Kirtan'), findsNothing);
      await tap(find.text('My practices'));
      expect(find.text('Kirtan'), findsOneWidget);
    },
  );
}
