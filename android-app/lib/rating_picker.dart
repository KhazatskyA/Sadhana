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

class RatingPicker extends StatelessWidget {
  const RatingPicker({required this.value, required this.onChanged, super.key});

  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: Space.s,
      runSpacing: Space.xs,
      children: [
        // Keep a legacy score intact until its owner chooses another one.
        if (ratingLabel(context, value) == null)
          SizedBox(
            width: double.infinity,
            child: Text(
              context.textFor(
                'Прежняя оценка — $value из 9',
                'Previous rating — $value of 9',
              ),
            ),
          ),
        for (final rating in const [1, 3, 5, 7, 9])
          Semantics(
            selected: rating == value,
            child: OutlinedButton(
              onPressed: onChanged == null ? null : () => onChanged!(rating),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: Space.m),
                minimumSize: const Size(0, 44),
                backgroundColor: rating == value
                    ? colors.primary
                    : colors.surfaceContainerLow,
                foregroundColor: rating == value
                    ? colors.onPrimary
                    : colors.onSurface,
                side: inkLine(colors, width: 1.1),
                shape: SketchBorder(radius: 10, wobble: 1, seed: rating),
              ),
              child: Text(ratingLabel(context, rating)!),
            ),
          ),
      ],
    );
  }
}
