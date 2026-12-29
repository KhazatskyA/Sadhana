import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'ui.dart';

int _fractionDigits(num value) {
  final parts = value.toString().split('e');
  final point = parts.first.indexOf('.');
  final digits = point < 0 ? 0 : parts.first.length - point - 1;
  return math.max(0, digits - (parts.length == 1 ? 0 : int.parse(parts.last)));
}

/// A keyboard-free field with a wheel picker and an explicit commit action.
class NumberPickerField extends StatelessWidget {
  const NumberPickerField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.suffix,
    this.minimum = 0,
    this.maximum,
    this.decimalPlaces = 0,
    this.optional = false,
    this.enabled = true,
    super.key,
  }) : assert(decimalPlaces == 0 || decimalPlaces == 1),
       assert(decimalPlaces == 0 || (minimum == 0 && maximum == 10.9)),
       _twoDigits = false;

  const NumberPickerField.twoDigits({
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    super.key,
  }) : minimum = 0,
       maximum = 99,
       suffix = null,
       decimalPlaces = 0,
       optional = false,
       _twoDigits = true;

  final String label;
  final num? value;
  final ValueChanged<num?> onChanged;
  final String? suffix;
  final int minimum;
  final num? maximum;
  final int decimalPlaces;
  final bool optional;
  final bool enabled;
  final bool _twoDigits;

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<_PickedNumber>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          SafeArea(top: false, child: _NumberPickerSheet(field: this)),
    );
    if (result != null && context.mounted) onChanged(result.value);
  }

  @override
  Widget build(BuildContext context) {
    return PickerFieldRow(
      label: label,
      value: value == null
          ? null
          : context.number(
              value!,
              decimals: math.max(decimalPlaces, _fractionDigits(value!)),
            ),
      suffix: suffix,
      onTap: enabled ? () => _open(context) : null,
    );
  }
}

/// Shared appearance for values edited in a number or time picker.
class PickerFieldRow extends StatelessWidget {
  const PickerFieldRow({
    required this.label,
    required this.value,
    required this.onTap,
    this.suffix,
    super.key,
  });

  final String label;
  final String? value;
  final String? suffix;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = value ?? context.textFor('Не указано', 'Not set');
    final enabled = onTap != null;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = colors.onSurfaceVariant;
    // A settings row: the name on the left, the value on the right.
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      value: text,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Material(
          color: colors.surfaceContainerLowest.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.4 : 0.7,
          ),
          clipBehavior: Clip.antiAlias,
          shape: SketchBorder(
            side: inkLine(colors, width: 1),
            radius: 12,
            wobble: 1.1,
            seed: 6,
          ),
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.l,
                  Space.s,
                  Space.s,
                  Space.s,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: ButtonLabel(
                        label,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: Space.m),
                    Flexible(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              text,
                              style: value == null
                                  ? theme.textTheme.bodyLarge?.copyWith(
                                      color: muted,
                                    )
                                  : theme.textTheme.titleMedium,
                            ),
                            if (value != null && suffix != null) ...[
                              const SizedBox(width: Space.xs),
                              Text(
                                suffix!,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    Icon(Icons.unfold_more_rounded, size: 20, color: muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row like [NumberPickerField] for picking one of a few named options:
/// the name on the left, the choice on the right, a list in a sheet.
class ChoiceField<T> extends StatelessWidget {
  const ChoiceField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<(T,)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: Space.l),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.l,
                  0,
                  Space.l,
                  Space.s,
                ),
                child: OneLine(
                  Text(label, style: Theme.of(context).textTheme.headlineSmall),
                ),
              ),
              for (final (option, title) in options)
                ListTile(
                  title: Text(title),
                  selected: option == value,
                  selectedColor: colors.onSurface,
                  trailing: option == value
                      ? DoodleIcon(Doodle.check, color: colors.accentInk)
                      : null,
                  onTap: () => Navigator.of(context).pop((option,)),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null) onChanged(picked.$1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = options
        .firstWhere((option) => option.$1 == value, orElse: () => (value, ''))
        .$2;
    return Semantics(
      button: true,
      label: label,
      value: text,
      child: Material(
        color: colors.surfaceContainerLowest.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.4 : 0.7,
        ),
        clipBehavior: Clip.antiAlias,
        shape: SketchBorder(
          side: inkLine(colors, width: 1),
          radius: 12,
          wobble: 1.1,
          seed: 8,
        ),
        child: InkWell(
          onTap: () => _open(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.l,
                Space.s,
                Space.s,
                Space.s,
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: ButtonLabel(
                      label,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    flex: 3,
                    child: Text(
                      text,
                      textAlign: TextAlign.end,
                      softWrap: false,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickedNumber {
  const _PickedNumber(this.value);
  final num? value;
}

class _NumberPickerSheet extends StatefulWidget {
  const _NumberPickerSheet({required this.field});
  final NumberPickerField field;

  @override
  State<_NumberPickerSheet> createState() => _NumberPickerSheetState();
}

class _NumberPickerSheetState extends State<_NumberPickerSheet> {
  NumberPickerField get field => widget.field;
  final _controllers = <String, FixedExtentScrollController>{};
  late final bool _small =
      !field._twoDigits &&
      field.decimalPlaces == 0 &&
      field.maximum != null &&
      field.maximum! <= 99;
  late num _selected = field.value ?? field.minimum;
  late final List<int> _whole;
  bool get _decimal => field.decimalPlaces == 1;
  late int _tenths;

  @override
  void initState() {
    super.initState();
    if (_decimal) {
      // Normalize only the draft. Cancel keeps the original saved value.
      _tenths = (_selected * 10).round().clamp(0, 109);
      _selected = _tenths / 10;
      _whole = [];
      return;
    }
    if (field._twoDigits) _selected = _selected.clamp(0, 99);
    final whole = _selected.toInt().toString();
    final width = math.min(
      field.maximum?.floor().toString().length ?? math.max(2, whole.length),
      math.max(2, whole.length),
    );
    _whole = whole.padLeft(width, '0').split('').map(int.parse).toList();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _updateDigits() => _selected = int.parse(_whole.join());

  void _updateDecimal(int whole, int fraction) {
    _tenths = whole * 10 + fraction;
    _selected = _tenths / 10;
  }

  Widget _wheel(
    String id,
    int initial,
    int count,
    ValueChanged<int> change, {
    double? width,
  }) {
    final controller = _controllers.putIfAbsent(
      id,
      () => FixedExtentScrollController(initialItem: initial),
    );
    final theme = Theme.of(context);
    final twoDigits = field._twoDigits;
    return SizedBox(
      key: ValueKey('wheel-$id'),
      width: width ?? (_small ? 120 : 44),
      height: twoDigits ? 168 : 132,
      child: CupertinoPicker.builder(
        key: ValueKey(id),
        scrollController: controller,
        itemExtent: twoDigits ? 56 : 40,
        selectionOverlay: twoDigits
            ? null
            : const CupertinoPickerDefaultSelectionOverlay(),
        childCount: count,
        onSelectedItemChanged: (index) => setState(() => change(index)),
        itemBuilder: (context, index) {
          final digit = Text(
            '${_small ? index + field.minimum : index}',
            style: twoDigits
                ? theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )
                : theme.textTheme.titleLarge,
          );
          return Center(
            child: twoDigits
                ? FittedBox(fit: BoxFit.scaleDown, child: digit)
                : digit,
          );
        },
      ),
    );
  }

  Widget _digits(List<int> digits, String prefix) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < digits.length; i++)
          _wheel('$prefix-${digits.length - i}', digits[i], 10, (value) {
            digits[i] = value;
            _updateDigits();
          }),
      ],
    ),
  );

  Widget _twoDigitWheels(BuildContext context) => SizedBox(
    width: 184,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          height: 56,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final (index, label) in [
                (0, context.textFor('Десятки', 'Tens')),
                (1, context.textFor('Единицы', 'Ones')),
              ])
                Expanded(
                  child: Semantics(
                    label: label,
                    child: _wheel('whole-${2 - index}', _whole[index], 10, (
                      value,
                    ) {
                      _whole[index] = value;
                      _updateDigits();
                    }),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final valid =
        _selected.isFinite &&
        _selected >= field.minimum &&
        (field.maximum == null || _selected <= field.maximum!);
    final canAddDigit =
        field.maximum == null ||
        _whole.length < field.maximum!.floor().toString().length;
    const durationButtonStyle = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, 48)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    );
    final actionStyle = field._twoDigits ? durationButtonStyle : null;
    final cancel = TextButton(
      style: actionStyle,
      onPressed: () => Navigator.pop(context),
      child: Text(context.textFor('Отмена', 'Cancel')),
    );
    final done = FilledButton(
      style: actionStyle,
      onPressed: valid
          ? () => Navigator.pop(context, _PickedNumber(_selected))
          : null,
      child: Text(context.textFor('Готово', 'Done')),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OneLine(
            Text(field.label, style: Theme.of(context).textTheme.titleLarge),
            alignment: Alignment.center,
          ),
          const SizedBox(height: 8),
          if (!field._twoDigits) ...[
            Text(context.textFor('Прокрутите для выбора', 'Scroll to choose')),
            const SizedBox(height: 8),
            Text(
              '${_decimal ? _selected.toStringAsFixed(1).replaceFirst('.', ',') : context.number(_selected, decimals: 0)}'
              '${field.suffix == null ? '' : ' ${field.suffix}'}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ],
          if (field._twoDigits)
            _twoDigitWheels(context)
          else if (_decimal)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Semantics(
                  label: context.textFor('Целая часть', 'Whole number'),
                  child: _wheel(
                    'decimal-whole',
                    _tenths ~/ 10,
                    11,
                    (value) => _updateDecimal(value, _tenths % 10),
                    width: 104,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    ',',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                Semantics(
                  label: context.textFor('Десятые', 'Tenths'),
                  child: _wheel(
                    'decimal-fraction',
                    _tenths % 10,
                    10,
                    (value) => _updateDecimal(_tenths ~/ 10, value),
                    width: 80,
                  ),
                ),
              ],
            )
          else if (_small)
            _wheel(
              'value',
              _selected.toInt() - field.minimum,
              field.maximum!.toInt() - field.minimum + 1,
              (value) => _selected = value + field.minimum,
            )
          else ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(context.textFor('Целая часть', 'Whole number')),
                if (canAddDigit)
                  IconButton(
                    tooltip: context.textFor('Добавить разряд', 'Add digit'),
                    onPressed: () => setState(() => _whole.insert(0, 0)),
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
              ],
            ),
            _digits(_whole, 'whole'),
          ],
          if (!valid)
            Text(
              '${context.textFor('Допустимо', 'Allowed')}: '
              '${field.maximum == null ? '≥ ${field.minimum}' : '${field.minimum}–${context.number(field.maximum!)}'}',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 8),
          if (field._twoDigits)
            Row(
              spacing: 12,
              children: [
                Expanded(child: cancel),
                Expanded(child: done),
              ],
            )
          else
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                if (field.optional)
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, const _PickedNumber(null)),
                    child: Text(context.textFor('Очистить', 'Clear')),
                  ),
                cancel,
                done,
              ],
            ),
        ],
      ),
    );
  }
}
