import 'package:flutter/material.dart';

import 'diary.dart';
import 'number_picker.dart';
import 'ui.dart';

String pointsSourceText(BuildContext context, PointsSource source) =>
    switch (source) {
      PointsSource.completion => context.textFor(
        '1 (выполнение)',
        '1 (completion)',
      ),
      PointsSource.minutes => context.textFor('Минуты', 'Minutes'),
      PointsSource.kilometers => context.textFor('Километры', 'Kilometers'),
      PointsSource.quantity => context.textFor('Количество', 'Amount'),
    };

String formulaSourceText(
  BuildContext context,
  PointsSource source,
  Practice practice,
) => source == PointsSource.quantity
    ? practice.unitLabel ?? pointsSourceText(context, source)
    : pointsSourceText(context, source);

String formulaText(
  BuildContext context,
  PointsFormula formula,
  Practice practice,
) =>
    '${formulaSourceText(context, formula.source, practice)} × '
    '${context.number(formula.coefficient, decimals: 6)} × '
    '${context.textFor('рейтинг', 'rating')}';

class PointsSettingsScreen extends StatefulWidget {
  const PointsSettingsScreen({
    required this.practice,
    required this.initial,
    required this.onSave,
    super.key,
  });

  final Practice practice;
  final PointsFormula initial;
  final Future<void> Function(PointsFormula) onSave;

  @override
  State<PointsSettingsScreen> createState() => _PointsSettingsScreenState();
}

class _PointsSettingsScreenState extends State<PointsSettingsScreen> {
  final _form = GlobalKey<FormState>();
  late PointsSource _source = widget.initial.source;
  late double _coefficient = widget.initial.coefficient;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final formula = PointsFormula(source: _source, coefficient: _coefficient);
    setState(() => _saving = true);
    try {
      await widget.onSave(formula);
      if (mounted) Navigator.of(context).pop(formula);
    } catch (error) {
      if (mounted) showStorageError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _example(BuildContext context) {
    final (amount, unit) = switch (_source) {
      PointsSource.completion => (1, ''),
      PointsSource.minutes => (15, ' ${context.textFor('мин', 'min')}'),
      PointsSource.kilometers => (3, ' ${context.textFor('км', 'km')}'),
      PointsSource.quantity => (
        10,
        ' ${widget.practice.unitLabel ?? context.textFor('ед.', 'units')}',
      ),
    };
    final points = (amount * _coefficient * 8).round();
    final measure = _source == PointsSource.completion
        ? context.textFor('выполнение', 'one completion')
        : '${context.number(amount)}$unit';
    return context.textFor(
      'Пример: $measure с рейтингом 8 даст $points ${context.pointsWord(points)}.',
      'Example: $measure rated 8 gives $points ${context.pointsWord(points)}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(context.textFor('Расчёт очков', 'Points formula')),
          ),
        ),
        bottomNavigationBar: BottomActionBar(
          children: [
            OutlinedButton(
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _source = widget.practice.defaultFormula.source;
                      _coefficient = widget.practice.defaultFormula.coefficient;
                    }),
              child: Text(context.textFor('По умолчанию', 'Restore defaults')),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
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
                Row(
                  children: [
                    PracticeMark(widget.practice, size: 48),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: PageHeading(
                        context.practiceTitle(widget.practice),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.l),
                Container(
                  padding: const EdgeInsets.all(Space.l),
                  decoration: ShapeDecoration(
                    color: colors.primaryContainer,
                    shape: sketch(colors, seed: 31),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.textFor(
                          'Очки = число × коэффициент × рейтинг',
                          'Points = number × coefficient × rating',
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        _example(context),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.l),
                DropdownButtonFormField<PointsSource>(
                  key: ValueKey(_source),
                  initialValue: _source,
                  decoration: InputDecoration(
                    labelText: context.textFor('Число', 'Number'),
                  ),
                  items: [
                    for (final source in {
                      PointsSource.completion,
                      if (widget.practice.usesMinutes) PointsSource.minutes,
                      widget.practice.metric,
                      widget.initial.source,
                    })
                      DropdownMenuItem(
                        value: source,
                        child: Text(
                          formulaSourceText(context, source, widget.practice),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  isExpanded: true,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _source = value!),
                ),
                const SizedBox(height: Space.m),
                NumberPickerField(
                  label: context.textFor('Коэффициент', 'Coefficient'),
                  value: _coefficient,
                  maximum: 10.9,
                  decimalPlaces: 1,
                  enabled: !_saving,
                  onChanged: (value) =>
                      setState(() => _coefficient = value!.toDouble()),
                ),
                SectionLabel(context.textFor('Как считается', 'How it works')),
                for (final line in [
                  context.textFor(
                    'В дни по расписанию будильников очки умножаются на коэффициент регулярности.',
                    'On days scheduled by alarms, points are multiplied by the regularity coefficient.',
                  ),
                  context.textFor(
                    'Каждая запись округляется до целого, затем очки складываются по дням.',
                    'Each entry is rounded to a whole number, then points are added up by day.',
                  ),
                  context.textFor(
                    'Если в записи нет выбранного числа, оно считается равным 0.',
                    'A missing value for the selected number counts as 0.',
                  ),
                  context.textFor(
                    'Изменение формулы пересчитывает всю историю этой практики.',
                    'Changing the formula recalculates this practice’s entire history.',
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.s),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(
                            top: 7,
                            right: Space.s,
                          ),
                          child: Icon(
                            Icons.circle,
                            size: 6,
                            color: colors.accentInk,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            line,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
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
