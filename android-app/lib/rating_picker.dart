import 'package:flutter/material.dart';

import 'craft.dart';
import 'ui.dart';

/// The rating a new entry starts with, out of 9.
const defaultRating = 4;

String? ratingLabel(BuildContext context, int rating) => switch (rating) {
  1 => context.textFor('Ужасно', 'Terrible'),
  3 => context.textFor('Плохо', 'Bad'),
  5 => context.textFor('Нормально', 'Okay'),
  7 => context.textFor('Хорошо', 'Good'),
  9 => context.textFor('Отлично', 'Excellent'),
  _ => null,
};

/// Nine hand-written marks in one row.
class RatingPicker extends StatelessWidget {
  const RatingPicker({required this.value, required this.onChanged, super.key});

  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget mark(int rating) {
      final selected = rating == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: context.textFor('Оценка $rating из 9', 'Rating $rating of 9'),
          child: ExcludeSemantics(
            child: AspectRatio(
              aspectRatio: 1,
              child: Material(
                color: selected ? colors.primary : colors.surfaceContainerLow,
                shape: SketchBorder(
                  side: inkLine(colors, width: 1.1),
                  radius: 40,
                  wobble: 1,
                  seed: rating * 5,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onChanged == null ? null : () => onChanged!(rating),
                  child: Center(
                    child: HandNumber(
                      '$rating',
                      size: 24,
                      scaled: false,
                      color: selected ? colors.onPrimary : colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Row(
        spacing: Space.xs,
        children: [for (var rating = 1; rating <= 9; rating++) mark(rating)],
      ),
    );
  }
}
