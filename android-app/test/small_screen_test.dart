import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/main.dart';
import 'package:sadhana/ui.dart';

void expectSingleLine(
  WidgetTester tester,
  Finder label, {
  bool truncated = false,
}) {
  final paragraph = tester.renderObject<RenderParagraph>(label);
  expect(paragraph.maxLines, 1);
  expect(paragraph.softWrap, isFalse);
  expect(paragraph.overflow, TextOverflow.ellipsis);
  if (truncated) expect(paragraph.didExceedMaxLines, isTrue);
}

void main() {
  testWidgets(
    'long button labels truncate on the right without wrapping body text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const long = 'Очень длинная подпись на кнопке';
      await tester.pumpWidget(
        MaterialApp(
          theme: diaryTheme(Brightness.light),
          home: Scaffold(
            body: SizedBox(
              width: 156,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(onPressed: () {}, child: const Text(long)),
                  OutlinedButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.play_arrow),
                    label: const Text(long),
                  ),
                  TextButton(onPressed: () {}, child: const Text(long)),
                  FilledButton.tonal(onPressed: () {}, child: const Text(long)),
                  const Text('Обычный текст с переносами'),
                ],
              ),
            ),
          ),
        ),
      );
      final labels = find.text(long);
      expect(labels, findsNWidgets(4));
      for (var index = 0; index < 4; index++) {
        expectSingleLine(tester, labels.at(index), truncated: true);
      }
      final body = tester.renderObject<RenderParagraph>(
        find.text('Обычный текст с переносами'),
      );
      expect(body.softWrap, isTrue);
      expect(body.maxLines, isNull);
    },
  );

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
      expectSingleLine(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tabs.first),
        ),
      );
      for (final tab in tabs) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        if (tab == tabs.first) {
          expectSingleLine(
            tester,
            find.text(language == 'ru' ? 'Новое занятие' : 'New session'),
          );
        }
        if (tab == tabs[1]) {
          expectSingleLine(
            tester,
            find.text(language == 'ru' ? 'Всё время' : 'All time'),
          );
          await tester.tap(find.text(language == 'ru' ? 'Время' : 'Time'));
          await tester.pumpAndSettle();
          expect(
            find.text(language == 'ru' ? '0 ч 0 мин' : '0 h 0 min'),
            findsOneWidget,
          );
        }
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
