import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/main.dart';

void main() {
  // A small phone with the font made large: nothing may overflow.
  for (final language in ['ru', 'en']) {
    testWidgets('main screens fit a small phone with large text in $language', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(720, 1520);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const database = MethodChannel('dev.sadhana.diary/database');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(timer, (_) async => null);
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'active': ['guru_sakash', 'kirtan', 'lesson_1', 'asanas'],
              'language': language,
              'interval': 30,
            };
          case 'days':
          case 'entries':
            return [];
          case 'progress':
            return {'entries': [], 'schedules': {}};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(database, null);
        messenger.setMockMethodCallHandler(timer, null);
      });

      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      final tabs = language == 'ru'
          ? ['Расписание', 'Прогресс', 'Ещё']
          : ['Schedule', 'Progress', 'More'];
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.textContaining(RegExp(r'\d+:\d{2}')),
        ),
        findsOneWidget,
      );
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tabs.first),
        ),
      );
      expect(label.maxLines, 1);
      expect(label.softWrap, isFalse);
      expect(label.overflow, TextOverflow.ellipsis);
      for (final tab in tabs) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
