import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_editor.dart';
import 'package:sadhana/number_picker.dart';

import 'picker_helpers.dart';

void main() {
  testWidgets('wheel gestures commit, cancel, clear and distinguish zero', (
    tester,
  ) async {
    num? value;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => NumberPickerField(
              label: 'Seconds',
              value: value,
              maximum: 59,
              optional: true,
              onChanged: (next) => update(() => value = next),
            ),
          ),
        ),
      ),
    );
    await pickNumber(tester, 'Seconds', {}, commit: false);
    expect(find.byType(EditableText), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.drag(find.byType(CupertinoPicker), const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(value, greaterThan(0));
    final previous = value;
    await pickNumber(tester, 'Seconds', {'value': 0}, commit: false);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(value, previous);
    await pickNumber(tester, 'Seconds', {'value': 0});
    expect(value, 0);
    await pickNumber(tester, 'Seconds', {}, commit: false);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(value, isNull);
  });

  testWidgets('adding a digit retains wheels and enforces the maximum', (
    tester,
  ) async {
    num? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumberPickerField(
            label: 'Count',
            value: 23,
            maximum: 125,
            onChanged: (value) => saved = value,
          ),
        ),
      ),
    );
    await pickNumber(tester, 'Count', {}, commit: false);
    await tester.tap(find.byTooltip('Add digit'));
    await tester.pumpAndSettle();
    await setWheel(tester, 'whole-3', 1);
    expect(find.text('123'), findsOneWidget);
    await setWheel(tester, 'whole-1', 6);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
          .onPressed,
      isNull,
    );
    await setWheel(tester, 'whole-1', 5);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(saved, 125);
  });

  testWidgets(
    'decimal wheels use tenths and the whole range on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      num? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NumberPickerField(
              label: 'Coefficient',
              value: 2.3,
              maximum: 10.9,
              decimalPlaces: 1,
              onChanged: (value) => saved = value,
            ),
          ),
        ),
      );
      await pickNumber(tester, 'Coefficient', {}, commit: false);
      expect(find.byType(CupertinoPicker), findsNWidgets(2));
      expect(find.text(','), findsOneWidget);
      expect(find.byTooltip('Add digit'), findsNothing);
      expect(find.byType(EditableText), findsNothing);
      expect(
        tester
            .widget<CupertinoPicker>(
              find.byKey(const ValueKey('decimal-whole')),
            )
            .childDelegate
            .estimatedChildCount,
        11,
      );
      expect(
        tester
            .widget<CupertinoPicker>(
              find.byKey(const ValueKey('decimal-fraction')),
            )
            .childDelegate
            .estimatedChildCount,
        10,
      );
      await setWheel(tester, 'decimal-whole', 10);
      await setWheel(tester, 'decimal-fraction', 9);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(saved, 10.9);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (original, draft) in [(2.34, 2.3), (25.5, 10.9)]) {
    testWidgets('legacy decimal $original changes only after confirmation', (
      tester,
    ) async {
      num? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NumberPickerField(
              label: 'Coefficient',
              value: original,
              maximum: 10.9,
              decimalPlaces: 1,
              onChanged: (value) => saved = value,
            ),
          ),
        ),
      );
      await pickNumber(tester, 'Coefficient', {}, commit: false);
      expect(
        find.text(draft.toStringAsFixed(1).replaceFirst('.', ',')),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(
        tester.widget<NumberPickerField>(numberField('Coefficient')).value,
        original,
      );
      await pickNumber(tester, 'Coefficient', {});
      expect(saved, draft);
    });
  }

  for (final distance in [false, true]) {
    testWidgets(
      'manual ${distance ? 'distance' : 'duration'} saves without typing',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const database = MethodChannel('dev.sadhana.diary/database');
        Map<Object?, Object?>? saved;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(database, (call) async {
          expect(call.method, 'save');
          saved = Map<Object?, Object?>.from(call.arguments as Map);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(database, null));
        await tester.pumpWidget(
          MaterialApp(
            home: EntryEditor(
              store: const DiaryStore(),
              practice: practicesById[distance ? 'running' : 'kirtan']!,
            ),
          ),
        );
        final buttons = find.byType(OutlinedButton);
        expect(buttons, findsNWidgets(10));
        expect(
          buttons
              .evaluate()
              .map((e) => tester.getCenter(find.byWidget(e.widget)).dy)
              .toSet(),
          hasLength(1),
        );
        if (distance) {
          await pickNumber(tester, 'Distance', {'whole-1': 3});
        } else {
          await pickNumber(tester, 'Duration, min', {}, commit: false);
          expect(find.byType(CupertinoPicker), findsNWidgets(2));
          expect(find.text('Clear'), findsNothing);
          expect(find.text('Whole number'), findsNothing);
          expect(find.byTooltip('Add digit'), findsNothing);
          final cancel = find.widgetWithText(TextButton, 'Cancel');
          final done = find.widgetWithText(FilledButton, 'Done');
          expect(tester.getCenter(cancel).dy, tester.getCenter(done).dy);
          expect(
            tester.getCenter(cancel).dx,
            lessThan(tester.getCenter(done).dx),
          );
          await setWheel(tester, 'whole-2', 1);
          await setWheel(tester, 'whole-1', 2);
          await tester.tap(done);
          await tester.pumpAndSettle();
          expect(numberField('Seconds'), findsNothing);
        }
        expect(tester.testTextInput.isVisible, isFalse);
        final save = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(saved?['duration_seconds'], distance ? null : 720);
        expect(saved?['distance_km'], distance ? 3 : null);
        expect(saved?['measured'], false);
      },
    );
  }

  testWidgets('two-digit duration keeps an older value until confirmed', (
    tester,
  ) async {
    num? value = 181;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => NumberPickerField.twoDigits(
              label: 'Minutes',
              value: value,
              onChanged: (next) => update(() => value = next),
            ),
          ),
        ),
      ),
    );
    await pickNumber(tester, 'Minutes', {}, commit: false);
    for (final id in ['whole-1', 'whole-2']) {
      final wheel = tester.widget<CupertinoPicker>(find.byKey(ValueKey(id)));
      expect(wheel.scrollController!.selectedItem, 9);
    }
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(value, 181);
    await pickNumber(tester, 'Minutes', {});
    expect(value, 99);
    await pickNumber(tester, 'Minutes', {'whole-2': 0, 'whole-1': 0});
    expect(value, 0);
  });
}
