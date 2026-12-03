import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/sound_settings.dart';

void main() {
  testWidgets('sound previews and the two saved selections are independent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const channel = MethodChannel('dev.sadhana.diary/sounds');
    final messenger = tester.binding.defaultBinaryMessenger;
    final selections = {'finish': 'gong', 'tick': 'soft_bell'};
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'selections':
          return selections;
        case 'select':
          final id = call.arguments['id'] as String;
          selections[id == 'marimba' ? 'tick' : 'finish'] = id;
          return null;
        case 'preview':
        case 'stopPreview':
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });

    const screen = MaterialApp(home: SoundSettingsScreen());
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
    expect(find.byType(RadioListTile<String>), findsNWidgets(10));
    expect(find.text('Soft rustle'), findsOneWidget);
    expect(find.text('Classic tick'), findsNothing);
    expect(find.text('Water drop'), findsNothing);

    List<String?> checked() => tester
        .widgetList<RadioGroup<String>>(find.byType(RadioGroup<String>))
        .map((group) => group.groupValue)
        .toList();

    expect(checked(), ['gong', 'soft_bell']);
    await tester.tap(find.byTooltip('Preview Bell'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'preview');
    expect(calls.last.arguments, {'id': 'bell'});
    expect(checked(), ['gong', 'soft_bell']);

    await tester.tap(find.text('Kalimba'));
    await tester.pumpAndSettle();
    expect(checked(), ['kalimba', 'soft_bell']);
    await tester.ensureVisible(find.text('Soft marimba'));
    await tester.tap(find.text('Soft marimba'));
    await tester.pumpAndSettle();
    expect(checked(), ['kalimba', 'marimba']);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(calls.last.method, 'stopPreview');
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
    expect(checked(), ['kalimba', 'marimba']);
  });
}
