import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/main.dart';

void main() {
  testWidgets('the theme is chosen in More and saved', (tester) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const database = MethodChannel('dev.sadhana.diary/database');
    const timer = MethodChannel('dev.sadhana.diary/timer');
    final messenger = tester.binding.defaultBinaryMessenger;
    final saved = <String>[];
    messenger.setMockMethodCallHandler(timer, (_) async => null);
    messenger.setMockMethodCallHandler(database, (call) async {
      switch (call.method) {
        case 'preferences':
          return {
            'active': ['kirtan'],
            'language': 'en',
            'theme': 'light',
            'interval': 30,
          };
        case 'days':
        case 'entries':
          return [];
        case 'progress':
          return {'entries': [], 'schedules': {}};
        case 'setTheme':
          saved.add(call.arguments['theme'] as String);
          return null;
      }
      fail('Unexpected method: ${call.method}');
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(database, null);
      messenger.setMockMethodCallHandler(timer, null);
    });

    Brightness brightness() =>
        Theme.of(tester.element(find.byType(NavigationBar))).brightness;

    await tester.pumpWidget(const SadhanaApp());
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);

    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    expect(find.text('System default'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<ThemeMode>, 'Dark'),
    );
    await tester.pumpAndSettle();

    expect(saved, ['dark']);
    expect(brightness(), Brightness.dark);
    expect(find.text('Dark'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
