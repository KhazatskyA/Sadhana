import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import 'diary.dart';
import 'number_picker.dart';
import 'ui.dart';

/// The viewport only transforms dates. The vertical axis never follows gestures.
class ProgressViewport {
  ProgressViewport(this.totalDays) {
    reset();
  }

  final int totalDays;
  late double start;
  late double span;

  void reset() => show(7);

  /// Shows the latest [days] days, or the whole history when it is shorter.
  void show(int days) {
    span = math.min(days, totalDays).toDouble();
    start = totalDays - span;
  }

  /// The preset (7, 30 or every day) the viewport matches, if any.
  int? get preset {
    if (start != totalDays - span) return null;
    if (span == totalDays && totalDays > 30) return 0;
    if (span == math.min(7, totalDays)) return 7;
    if (span == math.min(30, totalDays)) return 30;
    return null;
  }

  void transform({
    required double initialStart,
    required double initialSpan,
    required double initialFocal,
    required double focal,
    required double horizontalScale,
  }) {
    if (!horizontalScale.isFinite || horizontalScale <= 0) return;
    span = (initialSpan / horizontalScale).clamp(2.0, totalDays.toDouble());
    start = (initialStart + initialFocal * initialSpan - focal * span).clamp(
      0.0,
      totalDays - span,
    );
  }
}

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({
    required this.day,
    required this.entries,
    required this.formulas,
    this.regularity = const {},
    this.catalog,
    super.key,
  });

  final DateTime day;
  final List<DiaryEntry> entries;
  final Map<String, PointsFormula> formulas;
  final Map<(String, String), int> regularity;
  final Map<String, Practice>? catalog;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

enum _Metric { points, time }

double _chartCeiling(int maximum, _Metric metric) {
  final rawStep = math.max(1.0, maximum / 4);
  if (metric == _Metric.time) {
    const steps = [1, 2, 5, 10, 15, 20, 30, 45, 60];
    final minutes = steps.firstWhere(
      (step) => step >= rawStep,
      orElse: () => (rawStep / 60).ceil() * 60,
    );
    return minutes * 4.0;
  }
  final magnitude = math
      .pow(10, (math.log(rawStep) / math.ln10).floor())
      .toDouble();
  final step =
      [1, 2, 5, 10].firstWhere((n) => n * magnitude >= rawStep) * magnitude;
  return step * 4;
}

class _ProgressScreenState extends State<ProgressScreen> {
  _Metric _metric = _Metric.points;
  String _selected = '';
  late DateTime _first;
  late ProgressViewport _viewport;
  double _initialStart = 0;
  double _initialSpan = 7;
  double _initialFocal = 0;

  DateTime get _firstDay {
    var first = widget.day.subtract(const Duration(days: 6));
    for (final entry in widget.entries) {
      final day = DateTime.parse('${entry.day}T00:00:00Z');
      if (day.isBefore(first)) first = day;
    }
    return first;
  }

  void _resetHistory() {
    _first = _firstDay;
    _viewport = ProgressViewport(widget.day.difference(_first).inDays + 1);
  }

  @override
  void initState() {
    super.initState();
    _resetHistory();
  }

  @override
  void didUpdateWidget(ProgressScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day || _firstDay != _first) _resetHistory();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog ?? practicesById;
    final recorded = {
      for (final entry in widget.entries) ...[
        entry.practiceId,
        ?entry.compositeId,
      ],
    };
    final available = catalog.values.compositesFirst
        .where(
          (practice) => !practice.archived || recorded.contains(practice.id),
        )
        .toList();
    if (_selected.isNotEmpty &&
        !available.any((practice) => practice.id == _selected)) {
      _selected = '';
    }
    final practiceId = _selected.isEmpty ? null : _selected;
    final isTime = _metric == _Metric.time;
    final totals = isTime
        ? dailyMinutes(widget.entries, practiceId: practiceId)
        : dailyPoints(
            widget.entries,
            widget.formulas,
            practiceId: practiceId,
            catalog: catalog,
            regularity: widget.regularity,
          );
    final values = List.generate(
      _viewport.totalDays,
      (index) => totals[dayKey(_first.add(Duration(days: index)))] ?? 0,
    );
    final from = _viewport.start.floor();
    final through = math.min(
      values.length - 1,
      (_viewport.start + _viewport.span).ceil() - 1,
    );
    final visibleTotal = values
        .sublist(from, through + 1)
        .fold(0, (a, b) => a + b);
    final totalLabel = isTime
        ? '${context.number(visibleTotal ~/ 60)} ${context.textFor('ч', 'h')} '
              '${context.minutesText(visibleTotal % 60)}'
        : '$visibleTotal ${context.pointsWord(visibleTotal)}';
    final maximum = values.fold(0, math.max);
    // A fixed scale for the entire selected history, independent of the viewport.
    final ceiling = _chartCeiling(maximum, _metric);
    String axisLabel(num value) {
      if (isTime) {
        final minutes = value.toInt();
        return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';
      }
      return value >= 10000
          ? NumberFormat.compact(locale: context.language).format(value)
          : context.number(value, decimals: 0);
    }

    final emptyLabel = isTime
        ? context.textFor('Время пока не записано', 'No time recorded yet')
        : context.textFor('Очков пока нет', 'No points yet');
    final theme = Theme.of(context);

    final colors = theme.colorScheme;
    final preset = _viewport.preset;

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<_Metric>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: _Metric.points,
                label: ButtonLabel(context.textFor('Очки', 'Points')),
              ),
              ButtonSegment(
                value: _Metric.time,
                label: ButtonLabel(context.textFor('Время', 'Time')),
              ),
            ],
            selected: {_metric},
            onSelectionChanged: (value) =>
                setState(() => _metric = value.single),
          ),
          const SizedBox(height: Space.m),
          ChoiceField<String>(
            label: context.textFor('Практика', 'Practice'),
            value: _selected,
            options: [
              ('', context.textFor('Все практики', 'All practices')),
              for (final practice in available)
                (
                  practice.id,
                  practice.archived
                      ? context.textFor(
                          '${context.practiceTitle(practice)} (удалена)',
                          '${context.practiceTitle(practice)} (deleted)',
                        )
                      : context.practiceTitle(practice),
                ),
            ],
            onChanged: (value) => setState(() => _selected = value),
          ),
          const SizedBox(height: Space.m),
          SegmentedButton<int>(
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: [
              ButtonSegment(
                value: 7,
                label: ButtonLabel(context.textFor('7 дней', '7 days')),
              ),
              ButtonSegment(
                value: 30,
                label: ButtonLabel(context.textFor('30 дней', '30 days')),
              ),
              ButtonSegment(
                value: 0,
                label: ButtonLabel(context.textFor('Всё время', 'All time')),
              ),
            ],
            selected: {?preset},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              final days = selection.single;
              setState(
                () => _viewport.show(days == 0 ? _viewport.totalDays : days),
              );
            },
          ),
          const SizedBox(height: Space.l),
          OneLine(
            Text(
              totalLabel,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${context.shortDate(_first.add(Duration(days: from)))} – '
            '${context.shortDate(_first.add(Duration(days: through)))}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Space.m),
          Expanded(
            child: Sheet(
              padding: const EdgeInsets.fromLTRB(
                Space.xs,
                Space.m,
                Space.s,
                Space.xs,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final plotWidth = math.max(1.0, constraints.maxWidth - 64);
                  double focal(Offset position) =>
                      (position.dx - 52) / plotWidth;
                  return Semantics(
                    label: context.textFor(
                      '${isTime ? 'Время практик' : 'Очки'} по дням. Масштабируйте двумя пальцами по горизонтали, '
                          'сдвигайте для просмотра истории.',
                      'Daily ${isTime ? 'practice time' : 'points'} chart. Pinch horizontally to zoom, drag to view history.',
                    ),
                    child: GestureDetector(
                      key: const ValueKey('progress-chart'),
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (details) {
                        _initialStart = _viewport.start;
                        _initialSpan = _viewport.span;
                        _initialFocal = focal(details.localFocalPoint);
                      },
                      onScaleUpdate: (details) => setState(
                        () => _viewport.transform(
                          initialStart: _initialStart,
                          initialSpan: _initialSpan,
                          initialFocal: _initialFocal,
                          focal: focal(details.localFocalPoint),
                          horizontalScale: details.horizontalScale,
                        ),
                      ),
                      child: CustomPaint(
                        key: const ValueKey('progress-plot'),
                        size: Size.infinite,
                        painter: ProgressChartPainter(
                          values: values,
                          start: _viewport.start,
                          span: _viewport.span,
                          ceiling: ceiling,
                          firstDay: _first,
                          dateLabel: context.shortDate,
                          numberLabel: axisLabel,
                          lineColor: theme.colorScheme.accentInk,
                          gridColor: theme.colorScheme.outlineVariant,
                          textStyle: theme.textTheme.labelSmall!.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                          emptyLabel: maximum == 0 ? emptyLabel : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: Space.s),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.pinch_outlined,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  context.textFor(
                    'Сдвигайте график · Масштабируйте двумя пальцами',
                    'Drag to browse · Pinch to zoom',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ProgressChartPainter extends CustomPainter {
  ProgressChartPainter({
    required this.values,
    required this.start,
    required this.span,
    required this.ceiling,
    required this.firstDay,
    required this.dateLabel,
    required this.numberLabel,
    required this.lineColor,
    required this.gridColor,
    required this.textStyle,
    required this.textDirection,
    required this.textScaler,
    this.emptyLabel,
  });

  final List<int> values;
  final double start, span, ceiling;
  final DateTime firstDay;
  final String Function(DateTime) dateLabel;
  final String Function(num) numberLabel;
  final Color lineColor, gridColor;
  final TextStyle textStyle;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final String? emptyLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      52,
      12,
      math.max(53, size.width - 12),
      math.max(13, size.height - 40),
    );
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    void label(
      String text,
      Offset position, {
      bool right = false,
      bool center = false,
    }) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      final x =
          position.dx -
          (right
              ? painter.width
              : center
              ? painter.width / 2
              : 0);
      painter.paint(
        canvas,
        Offset(
          x.clamp(0.0, math.max(0.0, size.width - painter.width)),
          position.dy,
        ),
      );
    }

    for (var tick = 0; tick <= 4; tick++) {
      final y = plot.bottom - plot.height * tick / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      label(
        numberLabel(ceiling * tick / 4),
        Offset(plot.left - 8, y - 7),
        right: true,
      );
    }
    double x(int index) =>
        plot.left + (index + 0.5 - start) / span * plot.width;
    double y(int value) => plot.bottom - value / ceiling * plot.height;
    final tickStep = math.max(1, (span / math.max(1, plot.width / 72)).ceil());
    for (
      var index = (start / tickStep).ceil() * tickStep;
      index < start + span && index < values.length;
      index += tickStep
    ) {
      if (x(index) > plot.right) continue;
      label(
        dateLabel(firstDay.add(Duration(days: index))),
        Offset(x(index), plot.bottom + 12),
        center: true,
      );
    }
    canvas.save();
    canvas.clipRect(plot.inflate(1));
    final firstIndex = math.max(0, start.floor() - 1);
    final lastIndex = math.min(values.length - 1, (start + span).ceil());
    final line = Path()..moveTo(x(firstIndex), y(values[firstIndex]));
    for (var index = firstIndex + 1; index <= lastIndex; index++) {
      line.lineTo(x(index), y(values[index]));
    }
    final area = Path.from(line)
      ..lineTo(x(lastIndex), plot.bottom)
      ..lineTo(x(firstIndex), plot.bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = lineColor.withValues(alpha: 0.12));
    canvas.drawPath(
      line,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    if (span <= 35) {
      for (var index = firstIndex; index <= lastIndex; index++) {
        canvas.drawCircle(
          Offset(x(index), y(values[index])),
          3.5,
          Paint()..color = lineColor,
        );
      }
    }
    canvas.restore();
    if (emptyLabel != null) {
      label(emptyLabel!, Offset(plot.center.dx, plot.center.dy), center: true);
    }
  }

  @override
  bool shouldRepaint(ProgressChartPainter oldDelegate) => true;
}
