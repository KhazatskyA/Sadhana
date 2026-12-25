import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/sound_settings.dart';
import 'package:sadhana/ui.dart';

const _defaults = {'finish': 100, 'alarm': 200, 'tick': 67, 'voice': 100};

void main() {
  testWidgets(
    'four independent volumes, offline voice selection and previews',
    (tester) async {
      const channel = MethodChannel('dev.sadhana.diary/sounds');
      final messenger = tester.binding.defaultBinaryMessenger;
      final levels = Map.of(_defaults);
      String? voice;
      final previews = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'selections':
            return {
              'finish': 'bell',
              'tick': 'wood',
              'volumes': levels,
              'voice': voice,
            };
          case 'voices':
            expect(call.arguments['russian'], false);
            return [
              {'name': 'en-us-x-iol-local', 'male': true},
              {'name': 'Other voice', 'male': false},
            ];
          case 'setVoice':
            expect(call.arguments['russian'], false);
            voice = call.arguments['name'] as String?;
            return null;
          case 'setVolume':
            levels[call.arguments['kind'] as String] =
                call.arguments['percent'] as int;
            return null;
          case 'preview':
          case 'previewVoice':
            previews.add(call);
            return null;
          case 'stopPreview':
            return null;
        }
        throw MissingPluginException(call.method);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const screen = MaterialApp(home: SoundSettingsScreen());
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Finder slider(String kind) => find.byKey(ValueKey('volume-$kind'));
      for (final entry in _defaults.entries) {
        expect(tester.widget<Slider>(slider(entry.key)).value, entry.value);
        await tap(slider(entry.key));
      }
      expect(levels, {'finish': 50, 'alarm': 100, 'tick': 50, 'voice': 50});
      await tap(find.text('Auto · prefer a male voice'));
      await tap(find.text('Other voice').last);
      expect(voice, 'Other voice');
      for (final title in [
        'Practice completion',
        'Schedule alarm',
        'Ticks',
        'Voice',
      ]) {
        await tap(find.byTooltip('Preview — $title'));
      }
      expect(previews.map((c) => c.arguments), [
        {'id': 'bell'},
        {'id': 'gong', 'alarm': true},
        {'id': 'wood'},
        {'russian': false},
      ]);
      expect(previews.last.method, 'previewVoice');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        voice,
      );
      for (final entry in levels.entries) {
        expect(tester.widget<Slider>(slider(entry.key)).value, entry.value);
      }
      await tap(find.text('Other voice'));
      await tap(find.text('Auto · prefer a male voice').last);
      expect(voice, isNull);
    },
  );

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
          return {...selections, 'volumes': _defaults};
        case 'voices':
          return [];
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
    expect(
      find.byType(RadioListTile<String>, skipOffstage: false),
      findsNWidgets(10),
    );
    expect(find.text('Paper rustle', skipOffstage: false), findsOneWidget);
    expect(find.text('Water drop', skipOffstage: false), findsOneWidget);
    expect(find.text('Water drop II', skipOffstage: false), findsNothing);
    expect(find.text('Glass chime', skipOffstage: false), findsNothing);
    expect(
      find.textContaining('Install an offline English voice'),
      findsOneWidget,
    );

    List<String?> checked() => tester
        .widgetList<RadioGroup<String>>(find.byType(RadioGroup<String>))
        .map((group) => group.groupValue)
        .toList();

    expect(checked(), ['gong', 'soft_bell']);
    await tester.ensureVisible(find.byTooltip('Preview Tingsha'));
    await tester.tap(find.byTooltip('Preview Tingsha'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'preview');
    expect(calls.last.arguments, {'id': 'bell'});
    expect(checked(), ['gong', 'soft_bell']);

    await tester.ensureVisible(find.text('Kalimba'));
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

  testWidgets('interface sounds play on taps and can be switched off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const sounds = MethodChannel('dev.sadhana.diary/sounds');
    const interface = MethodChannel('dev.sadhana.diary/ui_sounds');
    final messenger = tester.binding.defaultBinaryMessenger;
    var enabled = true;
    final played = <String>[];
    messenger.setMockMethodCallHandler(sounds, (call) async {
      if (call.method == 'selections') {
        return {'finish': 'gong', 'tick': 'soft_bell', 'volumes': _defaults};
      }
      return null;
    });
    messenger.setMockMethodCallHandler(interface, (call) async {
      switch (call.method) {
        case 'enabled':
          return enabled;
        case 'setEnabled':
          enabled = call.arguments['enabled'] as bool;
          return null;
        case 'play':
          played.add(call.arguments['id'] as String);
          return null;
      }
      throw MissingPluginException(call.method);
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(sounds, null);
      messenger.setMockMethodCallHandler(interface, null);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: diaryTheme(Brightness.light),
        home: const SoundSettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.widgetWithText(SwitchListTile, 'Interface sounds');
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    // The tap is heard through the ink splash, then the sounds go off.
    expect(played, ['tap']);
    expect(enabled, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    expect(played.last, 'check');

    // Choosing and previewing the timer sounds make no click over them.
    played.clear();
    await tester.ensureVisible(find.byTooltip('Preview Tingsha'));
    await tester.tap(find.byTooltip('Preview Tingsha'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Kalimba'));
    await tester.tap(find.text('Kalimba'));
    await tester.pumpAndSettle();
    expect(played, isEmpty);
  });
}
