import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/number_picker.dart';

Finder numberField(String label) =>
    find.widgetWithText(NumberPickerField, label);

Future<void> setWheel(WidgetTester tester, String id, int item) async {
  final wheel = find.byKey(ValueKey(id));
  await tester.ensureVisible(wheel);
  tester.widget<CupertinoPicker>(wheel).scrollController!.jumpToItem(item);
  await tester.pumpAndSettle();
}

Future<void> pickNumber(
  WidgetTester tester,
  String label,
  Map<String, int> wheels, {
  String done = 'Done',
  bool commit = true,
}) async {
  final field = numberField(label);
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  for (final entry in wheels.entries) {
    await setWheel(tester, entry.key, entry.value);
  }
  if (commit) {
    final button = find.widgetWithText(FilledButton, done);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }
}
