import 'package:flutter/material.dart';

import 'diary.dart';
import 'number_picker.dart';
import 'points_settings.dart';
import 'practice_picker.dart';
import 'practice_reminder.dart';
import 'ui.dart';
import 'step_ticks.dart';

Future<bool> confirmPracticeDeletion(
  BuildContext context,
  Practice practice,
  Map<String, Practice> catalog,
) {
  for (final parent in catalog.values) {
    if (!parent.archived &&
        parent.steps.any((step) => step.practiceId == practice.id)) {
      final name = context.practiceTitle(parent);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.textFor(
              'Сначала уберите практику из набора «$name».',
              'Remove this practice from “$name” first.',
            ),
          ),
        ),
      );
      return Future.value(false);
    }
  }
  final title = context.practiceTitle(practice);
  return confirmDestructive(
    context,
    title: context.textFor('Удалить практику?', 'Delete practice?'),
    message: context.textFor(
      '«$title» исчезнет из набора и расписания. Записи и очки сохранятся.',
      '“$title” will be removed from its set and schedule. Its entries and points will be kept.',
    ),
    confirm: context.textFor('Удалить', 'Delete'),
  );
}

class PracticeEditor extends StatefulWidget {
  const PracticeEditor({
    required this.onSave,
    this.practice,
    this.audioButton,
    this.settingsFor,
    this.setId = defaultSetId,
    this.sets = const {},
    this.catalog = const {},
    this.hasFormulaOverride = false,
    this.allowDelete = true,
    super.key,
  });

  final Future<void> Function(Practice) onSave;
  final Practice? practice;
  final Widget Function(Practice)? audioButton;
  final TimerSettings Function(Practice)? settingsFor;
  final String setId;
  final Map<String, PracticeSet> sets;
  final Map<String, Practice> catalog;
  final bool hasFormulaOverride;
  final bool allowDelete;

  @override
  State<PracticeEditor> createState() => _PracticeEditorState();
}

class _PracticeEditorState extends State<PracticeEditor> {
  final _form = GlobalKey<FormState>();
  late final _titleRu = TextEditingController(text: widget.practice?.ru);
  late final _titleEn = TextEditingController(text: widget.practice?.en);
  late final _unit = TextEditingController(text: widget.practice?.unitLabel);
  late String _setId = widget.setId;
  late PracticeTimerMode _mode =
      widget.practice?.timerMode ??
      (_personal ? PracticeTimerMode.timer : PracticeTimerMode.none);
  late PracticeReminder _reminder =
      widget.practice?.reminder ?? const PracticeReminder();
  bool get _timed => _mode == PracticeTimerMode.timer;
  late bool _supportsTicks = widget.practice?.supportsTicks ?? false;
  late bool _ticksByDefault = widget.practice?.ticksByDefault ?? false;
  late PointsSource _metric =
      widget.practice?.metric ?? PointsSource.completion;
  late double _coefficient = widget.practice?.defaultFormula.coefficient ?? 1;
  bool _saving = false;
  bool get _inUse => widget.catalog.values.any(
    (parent) =>
        !parent.archived &&
        parent.steps.any((step) => step.practiceId == widget.practice?.id),
  );
  late bool _composite = widget.practice?.isComposite ?? _personal;
  bool get _personal => _setId == scheduleSetId;
  Iterable<Practice> get _members => widget.catalog.values.where(
    (p) => _personal ? p.canBeSessionStep : p.canBeStep && p.setId == _setId,
  );
  late final _steps = [...?widget.practice?.steps];

  Future<void> _addStep() async {
    FocusScope.of(context).unfocus();
    final practice = await pickPractice(
      context,
      title: context.textFor('Добавить этап', 'Add step'),
      practices: _members,
      sets: widget.sets,
      initialSet: widget.catalog[_steps.lastOrNull?.practiceId]?.setId,
      audioButton: widget.audioButton,
    );
    if (mounted && practice != null) {
      final seconds = !practice.timed
          ? 0
          : _personal
          ? 600
          : 300;
      setState(() => _steps.add(PracticeStep(practice.id, seconds)));
    }
  }

  void _move(int index, int to) => setState(() {
    _steps.insert(to, _steps.removeAt(index));
  });

  Widget _stepCard(int index) {
    final step = _steps[index];
    final practice = widget.catalog[step.practiceId];
    final name = practice == null
        ? context.textFor('Практика недоступна', 'Practice unavailable')
        : context.practiceTitle(practice);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Sheet(
        padding: const EdgeInsets.all(Space.m),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${index + 1}. $name',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: context.textFor('Выше', 'Move up'),
                  onPressed: index == 0 || _saving
                      ? null
                      : () => _move(index, index - 1),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
                IconButton(
                  tooltip: context.textFor('Ниже', 'Move down'),
                  onPressed: index == _steps.length - 1 || _saving
                      ? null
                      : () => _move(index, index + 1),
                  icon: const Icon(Icons.arrow_downward_rounded),
                ),
                IconButton(
                  tooltip: context.textFor('Убрать этап', 'Remove step'),
                  onPressed: _saving
                      ? null
                      : () => setState(() => _steps.removeAt(index)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            if (step.seconds == 0)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(context.textFor('По готовности', 'Until done')),
              )
            else
              NumberPickerField(
                label: context.textFor('Длительность', 'Duration'),
                suffix: context.textFor('мин', 'min'),
                value: step.seconds ~/ 60,
                minimum: 1,
                maximum: 0x7fffffff ~/ 60,
                enabled: !_saving,
                onChanged: (value) => setState(
                  () => _steps[index] = step.withSeconds(value!.toInt() * 60),
                ),
              ),
            if (practice != null)
              StepTicks(
                step: step,
                member: practice,
                settingsFor: widget.settingsFor,
                enabled: !_saving,
                onChanged: (updated) => setState(() => _steps[index] = updated),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _titleRu.dispose();
    _titleEn.dispose();
    _unit.dispose();
    super.dispose();
  }

  Practice _changes() {
    final original = widget.practice;
    final needsDuration = _composite || (_inUse && original?.timed == true);
    final ticks = !_composite && (_timed || needsDuration) && _supportsTicks;
    final ru = _titleRu.text.trim();
    final en = _titleEn.text.trim();
    return Practice(
      original?.id ?? '',
      ru.isEmpty ? en : ru,
      en.isEmpty ? ru : en,
      setId: _setId,
      steps: _composite ? List.unmodifiable(_steps) : const [],
      timed: needsDuration || _timed,
      manualOnly: needsDuration && _mode == PracticeTimerMode.none,
      reminder: _mode == PracticeTimerMode.reminder ? _reminder : null,
      supportsTicks: ticks,
      ticksByDefault: ticks && _ticksByDefault,
      defaultFormula: _composite
          ? const PointsFormula(source: PointsSource.completion, coefficient: 0)
          : PointsFormula(source: _metric, coefficient: _coefficient),
      unitLabel: !_composite && _metric == PointsSource.quantity
          ? _unit.text.trim()
          : null,
    );
  }

  Future<void> _persist(Practice practice) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(practice);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showStorageError(context, error);
      }
    }
  }

  Future<void> _delete() async {
    final practice = widget.practice!;
    if (await confirmPracticeDeletion(context, practice, widget.catalog) &&
        mounted) {
      await _persist(practice.asArchived());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void onSave() {
      if (!_form.currentState!.validate()) return;
      if (_composite && _steps.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.textFor(
                'Добавьте хотя бы один этап',
                'Add at least one step',
              ),
            ),
          ),
        );
        return;
      }
      _persist(_changes());
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(
              _personal && widget.practice == null
                  ? context.textFor(
                      'Новая составная практика',
                      'New composite practice',
                    )
                  : widget.practice == null
                  ? context.textFor('Новая практика', 'New practice')
                  : context.textFor('Изменить практику', 'Edit practice'),
            ),
          ),
          actions: [
            if (widget.practice != null && widget.allowDelete)
              IconButton(
                tooltip: context.textFor('Удалить практику', 'Delete practice'),
                onPressed: _saving ? null : _delete,
                icon: DoodleIcon(Doodle.trash, color: colors.error),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        bottomNavigationBar: BottomActionBar(
          children: [
            FilledButton(
              onPressed: _saving ? null : onSave,
              child: Text(context.textFor('Сохранить', 'Save')),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Form(
            key: _form,
            child: ListView(
              padding: Space.page,
              children: [
                if (_personal || widget.practice?.isComposite == true)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.m),
                    child: Text(
                      widget.practice == null
                          ? context.textFor(
                              'Личную практику можно собрать из разных наборов и использовать в нескольких расписаниях.',
                              'Combine practices from different sets and reuse this personal composite in multiple schedules.',
                            )
                          : context.textFor(
                              'Изменения применятся ко всем расписаниям этой практики.',
                              'Changes apply to every schedule for this practice.',
                            ),
                    ),
                  ),
                SectionLabel(
                  context.textFor('Название', 'Name'),
                  padding: const EdgeInsets.only(bottom: Space.s),
                ),
                TextFormField(
                  controller: _titleRu,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: context.textFor(
                      'Название на русском',
                      'Russian name',
                    ),
                  ),
                  validator: (value) =>
                      value!.trim().isEmpty && _titleEn.text.trim().isEmpty
                      ? context.textFor('Введите название', 'Enter a name')
                      : null,
                ),
                const SizedBox(height: Space.m),
                TextFormField(
                  controller: _titleEn,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: context.textFor(
                      'Название на английском',
                      'English name',
                    ),
                    helperText: context.textFor(
                      'Достаточно заполнить одно из полей',
                      'One name is enough',
                    ),
                  ),
                ),
                if (widget.practice != null &&
                    !_composite &&
                    !_inUse &&
                    widget.sets.keys.any((id) => id != defaultSetId))
                  DropdownButtonFormField<String>(
                    initialValue: _setId,
                    decoration: InputDecoration(
                      labelText: context.textFor(
                        'Набор практик',
                        'Practice set',
                      ),
                    ),
                    isExpanded: true,
                    items: [
                      for (final set in {
                        defaultSetId: PracticeSet(
                          defaultSetId,
                          context.textFor('Мои практики', 'My practices'),
                        ),
                        ...widget.sets,
                      }.values)
                        DropdownMenuItem(
                          value: set.id,
                          child: ButtonLabel(set.name),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _setId = value!),
                  ),
                if (!_personal &&
                    widget.practice == null &&
                    widget.catalog.isNotEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.textFor(
                        'Составная практика',
                        'Composite practice',
                      ),
                    ),
                    subtitle: Text(
                      context.textFor(
                        'Несколько практик с общим таймером',
                        'Run several practices in sequence',
                      ),
                    ),
                    value: _composite,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _composite = value;
                            if (value) _mode = PracticeTimerMode.timer;
                          }),
                  ),
                if (_composite) ...[
                  SectionLabel(context.textFor('Этапы', 'Steps')),
                  for (var index = 0; index < _steps.length; index++)
                    _stepCard(index),
                  if (_members.isEmpty)
                    Text(
                      _personal
                          ? context.textFor(
                              'Сначала создайте обычную практику в другом наборе.',
                              'Create a single practice in another set first.',
                            )
                          : context.textFor(
                              'Сначала создайте практику с таймером.',
                              'Create a timed practice first.',
                            ),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _addStep,
                      icon: const Icon(Icons.add_rounded),
                      label: Text(context.textFor('Добавить этап', 'Add step')),
                    ),
                  const SizedBox(height: Space.s),
                  Text(
                    context.textFor(
                      'Очки начисляются за каждый этап отдельно.',
                      'Each step earns its own points.',
                    ),
                  ),
                ],
                SectionLabel(context.textFor('Таймер', 'Timer')),
                Sheet(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: Column(
                    children: [
                      RadioGroup<PracticeTimerMode>(
                        groupValue: _mode,
                        onChanged: (mode) {
                          if (_saving || mode == null) return;
                          FocusScope.of(context).unfocus();
                          setState(() => _mode = mode);
                        },
                        child: Column(
                          children: [
                            for (final mode in PracticeTimerMode.values)
                              RadioListTile<PracticeTimerMode>(
                                dense: true,
                                enabled: !_saving,
                                value: mode,
                                title: Text(switch (mode) {
                                  PracticeTimerMode.none => context.textFor(
                                    'Без таймера',
                                    'No timer',
                                  ),
                                  PracticeTimerMode.timer => context.textFor(
                                    'Обычный таймер',
                                    'Regular timer',
                                  ),
                                  PracticeTimerMode.reminder => context.textFor(
                                    'Напоминание',
                                    'Reminder',
                                  ),
                                }),
                              ),
                          ],
                        ),
                      ),
                      if (!_composite && _timed)
                        SwitchListTile(
                          title: Text(
                            context.textFor(
                              'Интервальные тики',
                              'Interval ticks',
                            ),
                          ),
                          value: _supportsTicks,
                          onChanged: _saving
                              ? null
                              : (value) => setState(() {
                                  _supportsTicks = value;
                                  _ticksByDefault = value;
                                }),
                        ),
                      if (!_composite && _timed && _supportsTicks)
                        SwitchListTile(
                          title: Text(
                            context.textFor(
                              'Включать тики по умолчанию',
                              'Enable ticks by default',
                            ),
                          ),
                          value: _ticksByDefault,
                          onChanged: _saving
                              ? null
                              : (value) =>
                                    setState(() => _ticksByDefault = value),
                        ),
                    ],
                  ),
                ),
                if (_mode == PracticeTimerMode.reminder)
                  ReminderFields(
                    value: _reminder,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _reminder = value),
                  ),
                if (!_composite) ...[
                  SectionLabel(
                    context.textFor('Запись и очки', 'Logging and points'),
                  ),
                  DropdownButtonFormField<PointsSource>(
                    initialValue: _metric,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.textFor(
                        'Что записывать',
                        'Number to log',
                      ),
                    ),
                    items: [
                      for (final metric in PointsSource.values)
                        DropdownMenuItem(
                          value: metric,
                          child: ButtonLabel(
                            metric == PointsSource.quantity
                                ? context.textFor(
                                    'Своя единица измерения',
                                    'Custom unit',
                                  )
                                : pointsSourceText(context, metric),
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _metric = value!),
                  ),
                  if (_metric == PointsSource.quantity) ...[
                    const SizedBox(height: Space.m),
                    TextFormField(
                      controller: _unit,
                      enabled: !_saving,
                      decoration: InputDecoration(
                        labelText: context.textFor(
                          'Что означает число',
                          'What the number means',
                        ),
                        hintText: context.textFor(
                          'Например, повторения',
                          'For example, repetitions',
                        ),
                      ),
                      validator: (value) => value!.trim().isEmpty
                          ? context.textFor(
                              'Введите единицу измерения',
                              'Enter a unit',
                            )
                          : null,
                    ),
                  ],
                  const SizedBox(height: Space.m),
                  NumberPickerField(
                    label: context.textFor(
                      'Коэффициент по умолчанию',
                      'Default coefficient',
                    ),
                    value: _coefficient,
                    maximum: 10.9,
                    decimalPlaces: 1,
                    enabled: !_saving,
                    onChanged: (value) =>
                        setState(() => _coefficient = value!.toDouble()),
                  ),
                  const SizedBox(height: Space.s),
                  Text(
                    widget.hasFormulaOverride
                        ? context.textFor(
                            'Сейчас действует своя формула из раздела «Очки». '
                                'Чтобы применить эти значения, нажмите там «По умолчанию» и сохраните.',
                            'A custom formula from Points is active. '
                                'To apply these values, choose Restore defaults there and save.',
                          )
                        : context.textFor(
                            'Очки = число × коэффициент × рейтинг.',
                            'Points = number × coefficient × rating.',
                          ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
