import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui.dart';

typedef PracticeSound = ({String id, String ru, String en});

// The ids are those the app always had, so saved choices keep working.
const practiceFinishSounds = <PracticeSound>[
  (id: 'gong', ru: 'Мягкий гонг', en: 'Soft gong'),
  (id: 'singing_bowl', ru: 'Поющая чаша', en: 'Singing bowl'),
  (id: 'bell', ru: 'Тингша', en: 'Tingsha'),
  (id: 'bamboo', ru: 'Бамбуковые трубочки', en: 'Bamboo chimes'),
  (id: 'kalimba', ru: 'Калимба', en: 'Kalimba'),
];

const practiceTickSounds = <PracticeSound>[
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
  late Future<Map<String, String>?> _selections;
  late Future<List<Map>?> _voices;
  bool? _russian;
  late Map<String, int> _volumes;
  String? _voice;
  late final AppLifecycleListener _lifecycle;
  bool _saving = false;
  bool _previewStarted = false;

  /// Whether taps and actions make their sounds; null until known, or if
  /// it cannot be read.
  bool? _interfaceSounds;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_russian == context.russian) return;
    _russian = context.russian;
    _selections = _load();
    _voices = _loadVoices();
  }

  Future<List<Map>?> _loadVoices() async {
    try {
      return await _channel.invokeListMethod<Map>('voices', {
        'russian': _russian,
      });
    } on PlatformException {
      return null;
    }
  }

  Future<Map<String, String>?> _load() async {
    final settings = await _channel.invokeMapMethod<String, Object?>(
      'selections',
      {'russian': _russian},
    );
    if (settings == null) return null;
    _volumes = Map<String, int>.from(settings['volumes'] as Map);
    _voice = settings['voice'] as String?;
    return {
      'finish': settings['finish'] as String,
      'tick': settings['tick'] as String,
    };
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: _stopPreview,
      onResume: () => setState(() => _voices = _loadVoices()),
    );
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

  Future<void> _preview(String? id, {bool alarm = false}) async {
    _previewStarted = true;
    try {
      if (id == null) {
        await _channel.invokeMethod<void>('previewVoice', {
          'russian': _russian,
        });
      } else {
        await _channel.invokeMethod<void>('preview', {
          'id': id,
          if (alarm) 'alarm': true,
        });
      }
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

  Future<void> _setVolume(String kind, int percent) async {
    try {
      await _channel.invokeMethod<void>('setVolume', {
        'kind': kind,
        'percent': percent,
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _selections = _load());
      showStorageError(context, error);
    }
  }

  Future<void> _setVoice(String? name) async {
    if (name == null) return;
    final selected = name.isEmpty ? null : name;
    try {
      await _channel.invokeMethod<void>('setVoice', {
        'russian': _russian,
        'name': selected,
      });
      if (mounted) setState(() => _voice = selected);
    } on PlatformException catch (error) {
      if (mounted) showStorageError(context, error);
    }
  }

  Widget _volume(String kind, String title, VoidCallback preview) {
    final percent = _volumes[kind]!;
    final max = kind == 'alarm' ? 200 : 100;
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text('$percent%'),
            IconButton(
              tooltip: context.textFor(
                'Прослушать — $title',
                'Preview — $title',
              ),
              onPressed: percent == 0 ? null : preview,
              color: Theme.of(context).colorScheme.accentInk,
              icon: const Icon(Icons.play_circle_outline_rounded),
            ),
          ],
        ),
        Semantics(
          label: title,
          child: Slider(
            key: ValueKey('volume-$kind'),
            max: max.toDouble(),
            value: percent.toDouble(),
            semanticFormatterCallback: (value) => '${value.round()}%',
            onChanged: (value) =>
                setState(() => _volumes[kind] = value.round()),
            onChangeEnd: (value) => _setVolume(kind, value.round()),
          ),
        ),
      ],
    );
  }

  Widget _voicePicker() => FutureBuilder(
    future: _voices,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const LinearProgressIndicator();
      }
      final voices = snapshot.data;
      if (voices == null) {
        return TextButton(
          onPressed: () => setState(() => _voices = _loadVoices()),
          child: Text(
            context.textFor('Обновить список голосов', 'Reload voices'),
          ),
        );
      }
      if (voices.isEmpty) {
        return Text(
          context.textFor(
            'Установите русский офлайн-голос в настройках синтеза речи Android.',
            'Install an offline English voice in Android text-to-speech settings.',
          ),
        );
      }
      final selected = voices.any((v) => v['name'] == _voice) ? _voice! : '';
      return DropdownButton<String>(
        isExpanded: true,
        value: selected,
        onChanged: _setVoice,
        items: [
          DropdownMenuItem(
            value: '',
            child: ButtonLabel(
              context.textFor(
                'Авто · мужской, если доступен',
                'Auto · prefer a male voice',
              ),
            ),
          ),
          for (final voice in voices)
            DropdownMenuItem(
              value: voice['name'] as String,
              child: ButtonLabel(
                voice['male'] == true
                    ? context.textFor(
                        'Мужской · ${voice['name']}',
                        'Male · ${voice['name']}',
                      )
                    : voice['name'] as String,
              ),
            ),
        ],
      );
    },
  );

  Widget _levels(Map<String, String> selections) => QuietTaps(
    child: Sheet(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.textFor('Громкость', 'Volume'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _volume(
            'finish',
            context.textFor('Окончание практики', 'Practice completion'),
            () => _preview(selections['finish']!),
          ),
          _volume(
            'alarm',
            context.textFor('Будильник в расписании', 'Schedule alarm'),
            () => _preview('gong', alarm: true),
          ),
          Text(
            context.textFor(
              'Для примера звучит гонг. Мелодию каждого будильника можно выбрать в расписании.',
              'Preview uses the gong. Choose each alarm sound in Schedule.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: Space.s),
          _volume(
            'tick',
            context.textFor('Тики', 'Ticks'),
            () => _preview(selections['tick']!),
          ),
          _volume(
            'voice',
            context.textFor('Голос', 'Voice'),
            () => _preview(null),
          ),
          _voicePicker(),
        ],
      ),
    ),
  );

  // Picking and previewing a sound make no click over the sound itself.
  Widget _section({
    required String title,
    required String detail,
    required String kind,
    required List<PracticeSound> sounds,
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
          SoundChoices(
            sounds: sounds,
            selected: selections[kind],
            enabled: !_saving,
            onSelect: (id) => _select(id, kind, selections),
            onPreview: _preview,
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
          return SingleChildScrollView(
            padding: Space.page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _levels(selections),
                const SizedBox(height: Space.m),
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
                              'На сигналы и голос не влияет.',
                          'Taps, check marks, saving and deleting. '
                              'Does not affect signals or voice.',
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
                  sounds: practiceTickSounds,
                  selections: selections,
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class SoundChoices extends StatelessWidget {
  const SoundChoices({
    required this.sounds,
    required this.selected,
    required this.enabled,
    required this.onSelect,
    required this.onPreview,
    super.key,
  });

  final List<PracticeSound> sounds;
  final String? selected;
  final bool enabled;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onPreview;

  @override
  Widget build(BuildContext context) => RadioGroup<String>(
    groupValue: selected,
    onChanged: (id) {
      if (id != null) onSelect(id);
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
                    enabled: enabled,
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
                  onPressed: enabled ? () => onPreview(sound.id) : null,
                  color: Theme.of(context).colorScheme.accentInk,
                  icon: const Icon(Icons.play_circle_outline_rounded),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
