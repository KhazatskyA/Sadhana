import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui.dart';

typedef _Sound = ({String id, String ru, String en});

// The ids are those the app always had, so saved choices keep working.
const practiceFinishSounds = <_Sound>[
  (id: 'gong', ru: 'Мягкий гонг', en: 'Soft gong'),
  (id: 'singing_bowl', ru: 'Поющая чаша', en: 'Singing bowl'),
  (id: 'bell', ru: 'Тингша', en: 'Tingsha'),
  (id: 'bamboo', ru: 'Бамбуковые трубочки', en: 'Bamboo chimes'),
  (id: 'kalimba', ru: 'Калимба', en: 'Kalimba'),
];

const _tickSounds = <_Sound>[
  (id: 'soft_bell', ru: 'Тихий колокольчик', en: 'Quiet bell'),
  (id: 'marimba', ru: 'Мягкая маримба', en: 'Soft marimba'),
  (id: 'rustle', ru: 'Шорох бумаги', en: 'Paper rustle'),
  (id: 'wood', ru: 'Деревянный стук', en: 'Wood tap'),
  (id: 'glass', ru: 'Капля', en: 'Water drop'),
];

class SoundSettingsScreen extends StatefulWidget {
  const SoundSettingsScreen({super.key});

  @override
  State<SoundSettingsScreen> createState() => _SoundSettingsScreenState();
}

class _SoundSettingsScreenState extends State<SoundSettingsScreen> {
  static const _channel = MethodChannel('dev.sadhana.diary/sounds');
  late Future<Map<String, String>?> _selections = _load();
  late final AppLifecycleListener _lifecycle;
  bool _saving = false;
  bool _previewStarted = false;

  /// Whether taps and actions make their sounds; null until known, or if
  /// it cannot be read.
  bool? _interfaceSounds;

  Future<Map<String, String>?> _load() =>
      _channel.invokeMapMethod<String, String>('selections');

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onPause: _stopPreview);
    UiSounds.enabled().then((on) {
      if (mounted) setState(() => _interfaceSounds = on);
    }, onError: (Object _) {});
  }

  Future<void> _setInterfaceSounds(bool on) async {
    final before = _interfaceSounds;
    setState(() => _interfaceSounds = on);
    try {
      await UiSounds.setEnabled(on);
      if (on) UiSounds.play(UiSound.check);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _interfaceSounds = before);
      showStorageError(context, error);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stopPreview();
    super.dispose();
  }

  Future<void> _select(
    String id,
    String kind,
    Map<String, String> selections,
  ) async {
    if (_saving || id == selections[kind]) return;
    setState(() => _saving = true);
    try {
      await _channel.invokeMethod<void>('select', {'id': id});
      if (mounted) selections[kind] = id;
    } on PlatformException catch (error) {
      if (mounted) showStorageError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _preview(String id) async {
    _previewStarted = true;
    try {
      await _channel.invokeMethod<void>('preview', {'id': id});
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.textFor(
                'Не удалось воспроизвести звук.',
                'Could not play the sound.',
              ),
            ),
          ),
        );
      }
    }
  }

  void _stopPreview() {
    if (!_previewStarted) return;
    _previewStarted = false;
    unawaited(
      _channel
          .invokeMethod<void>('stopPreview')
          .onError<PlatformException>((_, _) {}),
    );
  }

  // Picking and previewing a sound make no click over the sound itself.
  Widget _section({
    required String title,
    required String detail,
    required String kind,
    required List<_Sound> sounds,
    required Map<String, String> selections,
  }) => QuietTaps(
    child: Sheet(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.l,
              Space.s,
              Space.l,
              Space.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OneLine(
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  detail,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          RadioGroup<String>(
            groupValue: selections[kind],
            onChanged: (id) {
              if (id != null) unawaited(_select(id, kind, selections));
            },
            child: Column(
              children: [
                for (final sound in sounds)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: RadioListTile<String>(
                            value: sound.id,
                            enabled: !_saving,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            title: Text(context.textFor(sound.ru, sound.en)),
                          ),
                        ),
                        IconButton(
                          tooltip: context.textFor(
                            'Прослушать «${sound.ru}»',
                            'Preview ${sound.en}',
                          ),
                          onPressed: () => _preview(sound.id),
                          color: Theme.of(context).colorScheme.accentInk,
                          icon: const Icon(Icons.play_circle_outline_rounded),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: OneLine(Text(context.textFor('Звуки', 'Sounds')))),
    body: SafeArea(
      top: false,
      child: FutureBuilder(
        future: _selections,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const BusyIndicator();
          }
          final selections = snapshot.data;
          if (selections == null) {
            return LoadError(
              message: context.textFor(
                'Не удалось открыть настройки',
                'Could not open settings',
              ),
              onRetry: () => setState(() => _selections = _load()),
            );
          }
          final interfaceSounds = _interfaceSounds;
          return ListView(
            padding: Space.page,
            children: [
              if (interfaceSounds != null) ...[
                Sheet(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: SwitchListTile(
                    secondary: DoodleIcon(
                      Doodle.pencil,
                      size: 26,
                      color: Theme.of(context).colorScheme.accentInk,
                    ),
                    title: Text(
                      context.textFor('Звуки интерфейса', 'Interface sounds'),
                    ),
                    subtitle: Text(
                      context.textFor(
                        'Нажатия, отметки, сохранение и удаление. '
                            'Звуки таймера ниже не выключаются.',
                        'Taps, check marks, saving and deleting. '
                            'Timer sounds below stay on.',
                      ),
                    ),
                    value: interfaceSounds,
                    onChanged: _setInterfaceSounds,
                  ),
                ),
                const SizedBox(height: Space.m),
              ],
              _section(
                title: context.textFor(
                  'Звук окончания практики',
                  'Practice completion sound',
                ),
                detail: context.textFor(
                  'Звучит в заданное время, если включён «Сигнал пробуждения».',
                  'Plays at the set time when the wake-up alarm is enabled.',
                ),
                kind: 'finish',
                sounds: practiceFinishSounds,
                selections: selections,
              ),
              const SizedBox(height: Space.m),
              _section(
                title: context.textFor('Звук тика', 'Tick sound'),
                detail: context.textFor(
                  'Для всех практик с включёнными интервальными тиками.',
                  'For all practices with interval ticks enabled.',
                ),
                kind: 'tick',
                sounds: _tickSounds,
                selections: selections,
              ),
            ],
          );
        },
      ),
    ),
  );
}
