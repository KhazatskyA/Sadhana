import 'package:flutter/material.dart';

import 'diary.dart';
import 'number_picker.dart';
import 'ui.dart';

/// Overrides belong to a position in the sequence, including repeated practices.
class StepTicks extends StatelessWidget {
  const StepTicks({
    required this.step,
    required this.member,
    required this.settingsFor,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final PracticeStep step;
  final Practice member;
  final TimerSettings Function(Practice)? settingsFor;
  final ValueChanged<PracticeStep> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tr = context.textFor;
    final interval = step.ticksFor(member, settingsFor);
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Тики этапа', 'Step ticks')),
          subtitle: member.supportsTicks && step.tickSeconds == null
              ? Text(
                  tr('Как в таймере практики', 'Uses practice timer settings'),
                )
              : null,
          value: interval > 0,
          onChanged: !enabled
              ? null
              : (on) {
                  final initial =
                      settingsFor?.call(member).intervalSeconds ?? 30;
                  onChanged(step.withTicks(on ? initial : 0));
                },
        ),
        if (interval > 0) ...[
          NumberPickerField(
            label: tr('Интервал тиков', 'Tick interval'),
            suffix: tr('сек', 'sec'),
            value: interval,
            minimum: 1,
            maximum: 0x7fffffff,
            enabled: enabled,
            onChanged: (value) => onChanged(step.withTicks(value!.toInt())),
          ),
          if (step.seconds > 0 && interval >= step.seconds)
            Text(
              tr(
                'Чтобы услышать тик, выберите интервал короче этапа.',
                'Choose an interval shorter than the step to hear a tick.',
              ),
            ),
        ],
        if (member.supportsTicks && step.tickSeconds != null)
          TextButton(
            onPressed: enabled ? () => onChanged(step.withTicks(null)) : null,
            child: Text(
              tr('Как в таймере практики', 'Use practice timer settings'),
            ),
          ),
      ],
    );
  }
}
