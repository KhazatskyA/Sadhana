import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/diary_editor.dart';
import 'package:sadhana/ui.dart';

void main() {
  testWidgets('tapping the time swaps which part is emphasised', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final saved = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const database = MethodChannel('dev.sadhana.diary/database');
    messenger.setMockMethodCallHandler(database, (call) async {
      if (call.method == 'setTimerFocus') {
        saved.add(call.arguments['focus'] as String);
        return null;
      }
      throw UnimplementedError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(database, null));

    final reported = <TimerFocus>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: diaryTheme(Brightness.light),
        home: TimerScreen(
          practice: practicesById['kirtan']!,
          store: const DiaryStore(),
          settings: const TimerSettings(),
          onSettingsChanged: (_) {},
          onFocusChanged: reported.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final time = find.text('00:00');
    expect(time, findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Emphasise seconds')), findsOneWidget);

    await tester.tap(time);
    await tester.pumpAndSettle();
    expect(saved, ['seconds']);
    expect(reported, [TimerFocus.seconds]);
    expect(find.bySemanticsLabel(RegExp('Emphasise minutes')), findsOneWidget);

    await tester.tap(time);
    await tester.pumpAndSettle();
    expect(saved, ['seconds', 'minutes']);
  });
}
