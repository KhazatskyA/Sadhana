import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/main.dart';

import 'picker_helpers.dart';

void main() {
  testWidgets(
    'a custom practice keeps logged units and points after deletion',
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
      messenger.setMockMethodCallHandler(timer, (_) async => null);
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'catalog': catalog.values.toList(),
              'active': active.toList(),
              'language': 'en',
              'interval': 30,
            };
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
      await tap(find.byTooltip('Practice catalog'));
      await tap(find.byTooltip('Add practice'));
      await tap(save);
      expect(find.text('Enter a name'), findsOneWidget);
      await enter('Name', 'Push-ups');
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
      expect(entries.single['quantity'], 8);
      expect(entries.single['unit_label'], 'repetitions');

      await tap(find.byTooltip('Practice catalog'));
      await tester.scrollUntilVisible(find.text('Push-ups'), 350);
      final card = find
          .ancestor(of: find.text('Push-ups'), matching: find.byType(Column))
          .first;
      await tap(
        find.descendant(of: card, matching: find.byTooltip('Edit practice')),
      );
      await enter('Name', 'Strength');
      await enter('What the number means', 'sets');
      await tap(find.widgetWithText(SwitchListTile, 'Timer'));
      await tap(save);
      await tap(find.byType(BackButton));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open timer'), findsNothing);
      expect(find.text('Strength'), findsNWidgets(2));
      await tap(find.text('Strength').last);
      expect(numberField('repetitions'), findsOneWidget);
      await tap(save);
      expect(entries.single['unit_label'], 'repetitions');

      await tap(find.byTooltip('Practice catalog'));
      await tester.scrollUntilVisible(find.text('Strength'), 350);
      final renamedCard = find
          .ancestor(of: find.text('Strength'), matching: find.byType(Column))
          .first;
      await tap(
        find.descendant(
          of: renamedCard,
          matching: find.byTooltip('Edit practice'),
        ),
      );
      await tap(find.text('Delete practice'));
      await tap(find.widgetWithText(FilledButton, 'Delete'));
      expect(find.text('Strength'), findsNothing);
      await tap(find.byType(BackButton));
      expect(find.byTooltip('Log practice'), findsNothing);
      expect(find.textContaining('8 repetitions'), findsOneWidget);
      await tap(find.text('Progress'));
      expect(find.text('48 points'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
