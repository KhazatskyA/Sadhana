import 'package:flutter/material.dart';

import 'diary.dart';
import 'number_picker.dart';
import 'points_settings.dart';
import 'ui.dart';

Future<bool> confirmPracticeDeletion(BuildContext context, Practice practice) {
  final title = context.practiceTitle(practice);
  return confirmDestructive(
    context,
    title: context.textFor('Удалить практику?', 'Delete practice?'),
    message: context.textFor(
      '«$title» исчезнет из каталога. Записи и очки сохранятся.',
      '“$title” will disappear from the catalog. Its entries and points will be kept.',
    ),
    confirm: context.textFor('Удалить', 'Delete'),
  );
}

class PracticeEditor extends StatefulWidget {
  const PracticeEditor({
    required this.onSave,
    this.practice,
    this.hasFormulaOverride = false,
    super.key,
  });

  final Future<void> Function(Practice) onSave;
  final Practice? practice;
  final bool hasFormulaOverride;

  @override
  State<PracticeEditor> createState() => _PracticeEditorState();
}

class _PracticeEditorState extends State<PracticeEditor> {
  final _form = GlobalKey<FormState>();
  late final _titleRu = TextEditingController(text: widget.practice?.ru);
  late final _titleEn = TextEditingController(text: widget.practice?.en);
  late final _unit = TextEditingController(text: widget.practice?.unitLabel);
  late bool _timed = widget.practice?.timed ?? false;
  late bool _supportsTicks = widget.practice?.supportsTicks ?? false;
  late bool _ticksByDefault = widget.practice?.ticksByDefault ?? false;
  late PointsSource _metric =
      widget.practice?.metric ?? PointsSource.completion;
  late double _coefficient = widget.practice?.defaultFormula.coefficient ?? 1;
  bool _saving = false;

  @override
  void dispose() {
    _titleRu.dispose();
    _titleEn.dispose();
    _unit.dispose();
    super.dispose();
  }

  Practice _changes() {
    final original = widget.practice;
    final ru = _titleRu.text.trim();
    final en = _titleEn.text.trim();
    return Practice(
      original?.id ?? '',
      ru.isEmpty ? en : ru,
      en.isEmpty ? ru : en,
      timed: _timed,
      supportsTicks: _timed && _supportsTicks,
      ticksByDefault: _timed && _supportsTicks && _ticksByDefault,
      defaultFormula: PointsFormula(source: _metric, coefficient: _coefficient),
      unitLabel: _metric == PointsSource.quantity ? _unit.text.trim() : null,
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
    if (await confirmPracticeDeletion(context, practice) && mounted) {
      await _persist(practice.asArchived());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void onSave() {
      if (_form.currentState!.validate()) _persist(_changes());
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(
              widget.practice == null
                  ? context.textFor('Новая практика', 'New practice')
                  : context.textFor('Изменить практику', 'Edit practice'),
            ),
          ),
          actions: [
            if (widget.practice != null)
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
                SectionLabel(context.textFor('Таймер', 'Timer')),
                Sheet(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: Text(context.textFor('Таймер', 'Timer')),
                        subtitle: Text(
                          context.textFor(
                            'Кнопка таймера на экране «Сегодня» и замер времени',
                            'A timer button on Today and measured time',
                          ),
                        ),
                        value: _timed,
                        onChanged: _saving
                            ? null
                            : (value) => setState(() => _timed = value),
                      ),
                      if (_timed)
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
                      if (_timed && _supportsTicks)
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
                        child: Text(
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
                          'Сейчас действует своя формула из «Очков» в каталоге. '
                              'Чтобы применить эти значения, нажмите там «По умолчанию» и сохраните.',
                          'A custom formula from Points in the catalog is active. '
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
            ),
          ),
        ),
      ),
    );
  }
}
