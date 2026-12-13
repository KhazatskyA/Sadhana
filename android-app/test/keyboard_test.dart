import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/practice_editor.dart';
import 'package:sadhana/ui.dart';

void main() {
  testWidgets('Save stays above the keyboard while a name is typed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: diaryTheme(Brightness.light),
        home: PracticeEditor(onSave: (_) async {}),
      ),
    );
    await tester.pumpAndSettle();

    // The keyboard opens over the lower 320 pixels of the screen.
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    final save = find.text('Save');
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.getRect(save).bottom, lessThan(892 - 320));
  });

  testWidgets('the buttons keep a gap above the navigation bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    // Three-button navigation: 48 pixels at the bottom belong to Android.
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: diaryTheme(Brightness.light),
        home: PracticeEditor(onSave: (_) async {}),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.ancestor(
      of: find.text('Save'),
      matching: find.byType(FilledButton),
    );
    expect(
      tester.getRect(button).bottom,
      lessThanOrEqualTo(892 - 48 - Space.l),
    );
  });
}
