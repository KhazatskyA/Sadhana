import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/rating_picker.dart';
import 'package:sadhana/ui.dart';

void main() {
  for (final language in ['ru', 'en']) {
    testWidgets('one centered row supports swiping both ways in $language', (
      tester,
    ) async {
      final labels = language == 'ru'
          ? ['Ужасно', 'Плохо', 'Нормально', 'Хорошо', 'Отлично']
          : ['Terrible', 'Bad', 'Okay', 'Good', 'Excellent'];
      int rating = defaultRating;
      Future<void> resize(double width, double scale) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            supportedLocales: const [Locale('ru'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: diaryTheme(Brightness.light),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: StatefulBuilder(
                      builder: (context, update) => RatingPicker(
                        value: rating,
                        onChanged: (value) => update(() => rating = value),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final center = tester.getCenter(find.byType(RatingPicker));
        expect(
          tester.getCenter(find.text(labels[2])).dx,
          closeTo(center.dx, 0.1),
        );
        for (final label in labels) {
          expect(
            tester.getCenter(find.text(label)).dy,
            closeTo(center.dy, 0.1),
          );
        }
      }

      await resize(780, 1);
      await resize(290, 1.4);
      final row = find.byType(RatingPicker);
      Future<void> choose(String label, double drag, int value) async {
        await tester.drag(row, Offset(drag, 0));
        await tester.pumpAndSettle();
        final button = find.text(label).hitTestable();
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(rating, value);
        expect(button, findsOneWidget);
      }

      await choose(labels.last, -650, 9);
      await choose(labels.first, 650, 1);
      await resize(360, 1);
      expect(rating, 1);
    });
  }
}
