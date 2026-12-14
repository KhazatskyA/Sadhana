import 'package:flutter/material.dart';

import 'ui.dart';

const defaultRating = 5;

String? ratingLabel(BuildContext context, int rating) => switch (rating) {
  1 => context.textFor('Ужасно', 'Terrible'),
  3 => context.textFor('Плохо', 'Bad'),
  5 => context.textFor('Нормально', 'Okay'),
  7 => context.textFor('Хорошо', 'Good'),
  9 => context.textFor('Отлично', 'Excellent'),
  _ => null,
};

class RatingPicker extends StatefulWidget {
  const RatingPicker({required this.value, required this.onChanged, super.key});

  final int value;
  final ValueChanged<int>? onChanged;

  @override
  State<RatingPicker> createState() => _RatingPickerState();
}

class _RatingPickerState extends State<RatingPicker> {
  final _scroll = ScrollController(keepScrollOffset: false);
  double? _extent;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _centerOnResize(ScrollMetricsNotification notification) {
    final extent = notification.metrics.maxScrollExtent;
    if (_extent != extent) {
      _extent = extent;
      if (_scroll.offset != extent / 2) _scroll.jumpTo(extent / 2);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget button(int rating) {
      final selected = rating == widget.value;
      return Semantics(
        selected: selected,
        child: OutlinedButton(
          onPressed: widget.onChanged == null
              ? null
              : () => widget.onChanged!(rating),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            minimumSize: const Size(0, 44),
            backgroundColor: selected
                ? colors.primary
                : colors.surfaceContainerLow,
            foregroundColor: selected ? colors.onPrimary : colors.onSurface,
            side: inkLine(colors, width: 1.1),
            shape: SketchBorder(radius: 10, wobble: 1, seed: rating),
          ),
          child: Text(
            ratingLabel(context, rating)!,
            maxLines: 1,
            softWrap: false,
          ),
        ),
      );
    }

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _centerOnResize,
      child: Center(
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          // Equal side widths keep the middle label centered even when the
          // translated buttons on one side are wider than on the other.
          child: IntrinsicWidth(
            child: Row(
              spacing: Space.s,
              children: [
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: Space.s,
                    children: [button(1), button(3)],
                  ),
                ),
                button(defaultRating),
                Expanded(
                  child: Row(
                    spacing: Space.s,
                    children: [button(7), button(9)],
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
