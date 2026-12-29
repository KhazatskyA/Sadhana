import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diary.dart';
import 'diary_editor.dart';
import 'number_picker.dart';
import 'sound_settings.dart';
import 'ui.dart';

/// Edits the practice draft. No alarm is scheduled while choosing a sound.
class ReminderFields extends StatelessWidget {
  const ReminderFields({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final PracticeReminder value;
  final ValueChanged<PracticeReminder>? onChanged;

  Future<void> _pickSound(BuildContext context) async {
    FocusScope.of(context).unfocus();
    const sounds = MethodChannel('dev.sadhana.diary/sounds');
    var previewed = false;
    final id = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        Widget choices(List<PracticeSound> items) => SoundChoices(
          sounds: items,
          selected: value.sound,
          enabled: true,
          onSelect: (id) => Navigator.pop(context, id),
          onPreview: (id) async {
            previewed = true;
            try {
              await sounds.invokeMethod<void>('preview', {
                'id': id,
                'alarm': true,
              });
            } on PlatformException {
              if (context.mounted) showTimerError(context);
            }
          },
        );
        return QuietTaps(
          child: ListView(
            shrinkWrap: true,
            padding: Space.page,
            children: [
              PageHeading(
                context.textFor('Звук напоминания', 'Reminder sound'),
              ),
              SectionLabel(context.textFor('Тики', 'Ticks')),
              choices(practiceTickSounds),
              SectionLabel(
                context.textFor('Окончание практики', 'Practice finish'),
              ),
              choices(practiceFinishSounds),
            ],
          ),
        );
      },
    );
    if (previewed) {
      unawaited(
        sounds.invokeMethod<void>('stopPreview').catchError((Object _) {}),
      );
    }
    if (context.mounted && id != null) {
      onChanged?.call(PracticeReminder(minutes: value.minutes, sound: id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.textFor;
    final sound = const [
      ...practiceTickSounds,
      ...practiceFinishSounds,
    ].where((item) => item.id == value.sound).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.m),
        NumberPickerField(
          label: tr('Интервал', 'Interval'),
          suffix: tr('мин', 'min'),
          value: value.minutes,
          minimum: 1,
          maximum: 300,
          enabled: onChanged != null,
          onChanged: (minutes) => onChanged?.call(
            PracticeReminder(minutes: minutes!.toInt(), sound: value.sound),
          ),
        ),
        const SizedBox(height: Space.s),
        PickerFieldRow(
          label: tr('Звук', 'Sound'),
          value: sound == null ? value.sound : tr(sound.ru, sound.en),
          onTap: onChanged == null ? null : () => _pickSound(context),
        ),
        const SizedBox(height: Space.s),
        Text(
          tr(
            'Интервал от 1 до 300 минут. Нажмите на колокольчик на экране «Сегодня», чтобы включить или выключить напоминание.',
            'Choose 1 to 300 minutes. Tap the bell on Today to turn the reminder on or off.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
