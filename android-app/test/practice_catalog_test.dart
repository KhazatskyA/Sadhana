import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_editor.dart';
import 'package:sadhana/main.dart';

import 'picker_helpers.dart';

void main() {
  testWidgets(
    'a practice shares its local playlist across set, timer and session picker',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const database = MethodChannel('dev.sadhana.diary/database');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      final messenger = tester.binding.defaultBinaryMessenger;
      const practice = Practice(
        'custom_rest',
        'Отдых',
        'Rest',
        setId: 'evening',
        timed: true,
      );
      var enabled = false;
      final tracks = <String>[];
      messenger.setMockMethodCallHandler(timer, (_) async => null);
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'language': 'en',
              'active': [if (enabled) practice.id],
              'sets': [
                {'id': 'evening', 'name': 'Evening'},
              ],
              'catalog': [practice.toMap()],
              'audioFiles': {practice.id: tracks},
            };
          case 'practiceAlarms':
            return [];
          case 'progress':
            return {'entries': [], 'schedules': {}};
          case 'setActive':
            expect(call.arguments['id'], practice.id);
            enabled = call.arguments['active'] as bool;
            return null;
          case 'pickAudioFile':
            return ['content://audio/1', 'content://audio/2'];
          case 'addPracticeAudio':
            expect(call.arguments['id'], practice.id);
            tracks.addAll(['First.mp3', 'Second.mp3']);
            return tracks;
          case 'removePracticeAudio':
            expect(call.arguments['id'], practice.id);
            tracks.removeAt(call.arguments['index'] as int);
            return tracks;
        }
        fail('Unexpected database call: ${call.method}');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(database, null);
        messenger.setMockMethodCallHandler(timer, null);
      });
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final audio = find.byType(PracticeAudioButton);
      Finder count(int n) =>
          find.descendant(of: audio, matching: find.text('$n'));
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      await tap(find.text('Choose practices'));
      await tap(find.text('Evening'));
      await tap(audio);
      await tap(find.text('Add files'));
      await tap(find.text('Done'));
      expect(count(2), findsOneWidget);
      expect(enabled, isFalse);
      await tap(find.widgetWithText(SwitchListTile, 'Rest'));
      await tap(find.byType(BackButton));
      await tap(find.byType(BackButton));
      await tap(find.byTooltip('Open timer'));
      await tap(audio);
      expect(find.text('First.mp3'), findsOneWidget);
      expect(find.text('Second.mp3'), findsOneWidget);
      await tap(find.text('Done'));
      await tap(find.byType(BackButton));
      await tap(find.text('Schedule').last);
      await tap(find.text('New session'));
      await tap(find.text('Add a practice'));
      await tap(find.text('My practices'));
      await tap(find.text('Evening').last);
      expect(count(2), findsOneWidget);
      await tap(audio);
      await tap(find.byTooltip('Remove First.mp3'));
      await tap(find.text('Done'));
      expect(count(1), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tap(find.text('Rest'));
      expect(find.byType(BottomSheet), findsNothing);
      expect(tracks, ['Second.mp3']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a bilingual practice keeps logged units and points after catalog deletion',
    (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const database = MethodChannel('dev.sadhana.diary/database');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      final messenger = tester.binding.defaultBinaryMessenger;
      final today = dayKey(calendarDay(DateTime.now()));
      final catalog = <String, Map<Object?, Object?>>{};
      final active = <String>{};
      final entries = <Map<Object?, Object?>>[];
      var language = 'en';
      messenger.setMockMethodCallHandler(timer, (_) async => null);
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'catalog': catalog.values.toList(),
              'active': active.toList(),
              'language': language,
              'interval': 30,
            };
          case 'setLanguage':
            language = (call.arguments as Map)['language'] as String;
            return null;
          case 'savePractice':
            final row = Map<Object?, Object?>.from(call.arguments as Map);
            final id = row['id'] as String? ?? 'custom_test';
            if (row['id'] == null) active.add(id);
            if (row['archived'] == true) active.remove(id);
            row['id'] = id;
            catalog[id] = row;
            return row;
          case 'days':
            return [
              if (entries.isNotEmpty) {'day': today, 'count': entries.length},
            ];
          case 'entries':
            return entries;
          case 'progress':
            return {'entries': entries, 'schedules': {}};
          case 'save':
            final row = Map<Object?, Object?>.from(call.arguments as Map);
            final entry = {
              ...row,
              'id': 1,
              'day': today,
              'saved_at': 0,
              'offset_minutes': 0,
              'measured': 0,
            };
            if (row['id'] == null) {
              entries.add(entry);
            } else {
              entries[0] = entry;
            }
            return null;
        }
        throw UnimplementedError(call.method);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(database, null));
      addTearDown(() => messenger.setMockMethodCallHandler(timer, null));

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Finder field(String label) => find.widgetWithText(TextFormField, label);
      Future<void> enter(String label, String text) async {
        await tester.ensureVisible(field(label));
        await tester.enterText(field(label), text);
        await tester.pumpAndSettle();
      }

      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      Future<void> openCatalog() async {
        await tap(find.text('More'));
        await tap(find.text('Practice sets'));
        await tap(find.text('My practices'));
      }

      await openCatalog();
      final add = find.text('Add practice');
      expect(
        tester
            .getSize(
              find.ancestor(
                of: add,
                matching: find.byWidgetPredicate(
                  (widget) => widget is FilledButton,
                ),
              ),
            )
            .height,
        greaterThanOrEqualTo(56),
      );
      await tap(add);
      await tap(save);
      expect(find.text('Enter a name'), findsOneWidget);
      await enter('Russian name', 'Отжимания');
      await enter('English name', 'Push-ups');
      await tap(find.widgetWithText(SwitchListTile, 'Timer'));
      await tap(find.widgetWithText(SwitchListTile, 'Interval ticks'));
      await tap(find.byType(DropdownButton<PointsSource>));
      await tap(find.text('Custom unit').last);
      await tap(save);
      expect(find.text('Enter a unit'), findsOneWidget);
      await enter('What the number means', 'repetitions');
      await pickNumber(tester, 'Default coefficient', {'decimal-fraction': 5});
      await tap(save);
      expect(catalog['custom_test']?['coefficient'], 1.5);
      await tap(find.byType(BackButton));
      await tap(find.byType(BackButton));
      await tap(find.byTooltip('App language'));
      await tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Русский'));
      await tap(find.text('Сегодня').last);
      expect(find.text('Отжимания'), findsOneWidget);
      await tap(find.text('Ещё'));
      await tap(find.byTooltip('Язык приложения'));
      await tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'English'));
      await tap(find.text('Today').last);
      await tap(find.byTooltip('Open timer'));
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Interval ticks'),
            )
            .value,
        isTrue,
      );
      await tap(find.byType(BackButton));
      await tap(find.byTooltip('Log practice'));
      await pickNumber(tester, 'repetitions', {'whole-1': 8});
      await tap(save);
      expect(entries.single['rating'], 5);
      expect(entries.single['quantity'], 8);
      expect(entries.single['unit_label'], 'repetitions');

      await openCatalog();
      await tester.scrollUntilVisible(find.text('Push-ups'), 350);
      final card = find
          .ancestor(of: find.text('Push-ups'), matching: find.byType(Column))
          .first;
      await tap(
        find.descendant(
          of: card,
          matching: find.widgetWithText(TextButton, 'Edit'),
        ),
      );
      await enter('English name', 'Strength');
      await enter('What the number means', 'sets');
      await tap(find.widgetWithText(SwitchListTile, 'Timer'));
      await tap(save);
      expect(catalog['custom_test']?['ru'], 'Отжимания');
      await tap(find.byType(BackButton));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open timer'), findsNothing);
      await tap(find.text('Today’s entries'));
      expect(find.text('Strength'), findsNWidgets(2));
      await tap(find.text('Strength').last);
      expect(numberField('repetitions'), findsOneWidget);
      await tap(save);
      expect(entries.single['unit_label'], 'repetitions');

      await openCatalog();
      await tester.scrollUntilVisible(find.text('Strength'), 350);
      final renamedCard = find
          .ancestor(of: find.text('Strength'), matching: find.byType(Column))
          .first;
      await tap(
        find.descendant(
          of: renamedCard,
          matching: find.byTooltip('Delete practice'),
        ),
      );
      await tap(find.widgetWithText(TextButton, 'Cancel'));
      expect(find.text('Strength'), findsOneWidget);
      expect(catalog['custom_test']?['archived'], isFalse);
      await tap(
        find.descendant(
          of: renamedCard,
          matching: find.byTooltip('Delete practice'),
        ),
      );
      await tap(find.widgetWithText(FilledButton, 'Delete'));
      expect(find.text('Strength'), findsNothing);
      await tap(find.byType(BackButton));
      await tap(find.byType(BackButton));
      await tap(find.text('Today'));
      expect(find.byTooltip('Log practice'), findsNothing);
      expect(find.textContaining('8 repetitions'), findsOneWidget);
      await tap(find.text('Progress'));
      expect(find.text('60 points'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
