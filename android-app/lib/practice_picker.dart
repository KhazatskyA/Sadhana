import 'package:flutter/material.dart';

import 'diary.dart';
import 'ui.dart';

Future<Practice?> pickPractice(
  BuildContext context, {
  required String title,
  required Iterable<Practice> practices,
  required Map<String, PracticeSet> sets,
  String? initialSet,
  Widget Function(Practice)? audioButton,
}) {
  final groups = practices.groupedBySet(sets);
  final preferred = groups.containsKey(scheduleSetId)
      ? scheduleSetId
      : groups.keys.firstOrNull;
  return showModalBottomSheet<Practice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: groups.length > 1 ? .85 : null,
      child: _PracticePicker(
        title: title,
        groups: groups,
        audioButton: audioButton,
        sets: sets,
        initialSet: groups.containsKey(initialSet) ? initialSet : preferred,
      ),
    ),
  );
}

class _PracticePicker extends StatefulWidget {
  const _PracticePicker({
    required this.title,
    required this.groups,
    required this.sets,
    required this.initialSet,
    required this.audioButton,
  });

  final String title;
  final Map<String, List<Practice>> groups;
  final Map<String, PracticeSet> sets;
  final String? initialSet;
  final Widget Function(Practice)? audioButton;

  @override
  State<_PracticePicker> createState() => _PracticePickerState();
}

class _PracticePickerState extends State<_PracticePicker> {
  late String? _selected = widget.initialSet;

  @override
  Widget build(BuildContext context) {
    final practices = widget.groups[_selected] ?? const <Practice>[];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeading(widget.title),
            const SizedBox(height: Space.m),
            if (widget.groups.length > 1) ...[
              DropdownButtonFormField<String>(
                initialValue: _selected,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.textFor('Набор практик', 'Practice set'),
                  prefixIcon: const Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: DoodleIcon(Doodle.box, size: 24),
                  ),
                ),
                icon: const DoodleIcon(Doodle.chevron, size: 20),
                items: [
                  for (final group in widget.groups.entries)
                    DropdownMenuItem(
                      value: group.key,
                      child: Row(
                        children: [
                          Expanded(
                            child: ButtonLabel(
                              context.setTitle(group.key, widget.sets),
                            ),
                          ),
                          const SizedBox(width: Space.s),
                          Text(
                            '${group.value.length}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(width: Space.s),
                        ],
                      ),
                    ),
                ],
                onChanged: (id) => setState(() => _selected = id),
              ),
              const SizedBox(height: Space.s),
            ],
            if (practices.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.l),
                child: Text(
                  context.textFor(
                    'Нет доступных практик для этого занятия.',
                    'No practices available for this session.',
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  key: ValueKey(_selected),
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: Space.l),
                  itemCount: practices.length,
                  itemBuilder: (context, index) {
                    final practice = practices[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: PracticeMark(practice),
                      title: Text(context.practiceTitle(practice)),
                      trailing: practice.isComposite
                          ? null
                          : widget.audioButton?.call(practice),
                      subtitle: Text(
                        practice.isComposite
                            ? context.textFor(
                                'Составная практика',
                                'Composite practice',
                              )
                            : context.timerDescription(practice),
                      ),
                      onTap: () => Navigator.pop(context, practice),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
