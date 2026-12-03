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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: Text(context.textFor('Расчёт очков', 'Points formula')),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              PageHeading(context.practiceTitle(widget.practice)),
              const SizedBox(height: 16),
              Text(
                context.textFor(
                  'Очки = число × коэффициент × рейтинг',
                  'Points = number × coefficient × rating',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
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
              const SizedBox(height: 16),
              NumberPickerField(
                label: context.textFor('Коэффициент', 'Coefficient'),
                value: _coefficient,
                maximum: 10.9,
                decimalPlaces: 1,
                enabled: !_saving,
                onChanged: (value) =>
                    setState(() => _coefficient = value!.toDouble()),
              ),
              const SizedBox(height: 16),
              Text(
                context.textFor(
                  'В дни по расписанию очки умножаются на коэффициент регулярности. '
                      'Затем каждая запись округляется до целого, и очки складываются по дням. '
                      'Если выбранный показатель не указан в записи, число равно 0. '
                      'Изменение формулы пересчитывает всю историю этой практики.',
                  'On scheduled days, points are multiplied by the regularity coefficient. '
                      'Each entry is then rounded to a whole number, and points are added by day. '
                      'A missing value for the selected measurement counts as 0. '
                      'Changing the formula recalculates this practice’s entire history.',
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _source = widget.practice.defaultFormula.source;
                        _coefficient =
                            widget.practice.defaultFormula.coefficient;
                      }),
                child: Text(
                  context.textFor('По умолчанию', 'Restore defaults'),
                ),
              ),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(context.textFor('Сохранить', 'Save')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
