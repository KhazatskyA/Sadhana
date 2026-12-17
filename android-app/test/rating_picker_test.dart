import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/rating_picker.dart';
import 'package:sadhana/ui.dart';

void main() {
  for (final language in ['ru', 'en']) {
    testWidgets('nine marks fit one row in $language', (tester) async {
      int rating = defaultRating;
      Future<void> pump(double width, double scale) async {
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
      }

      await pump(290, 1.4);
      expect(tester.takeException(), isNull);
      expect(rating, 4);
      await tester.tap(find.text('7'));
      await tester.pumpAndSettle();
      expect(rating, 7);
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(rating, 1);
      await pump(780, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
