import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/main.dart';

void main() {
  testWidgets(
    'backup uses the selected file and import requires confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const database = MethodChannel('dev.sadhana.diary/database');
      const timer = MethodChannel('dev.sadhana.diary/timer');
      const uri = 'content://test/diary.db';
      final messenger = tester.binding.defaultBinaryMessenger;
      var exported = false;
      var imported = false;
      messenger.setMockMethodCallHandler(timer, (_) async => null);
      messenger.setMockMethodCallHandler(database, (call) async {
        switch (call.method) {
          case 'preferences':
            return {
              'active': [imported ? 'kirtan' : 'guru_sakash'],
              'language': imported ? 'ru' : 'en',
              'interval': 30,
            };
          case 'days':
          case 'entries':
            return [];
          case 'progress':
            return {'entries': [], 'schedules': {}};
          case 'pickBackupFile':
            return uri;
          case 'exportBackup':
            expect(call.arguments['uri'], uri);
            exported = true;
            return null;
          case 'importBackup':
            expect(call.arguments['uri'], uri);
            imported = true;
            return {'restored': 2, 'skipped': 1};
        }
        fail('Unexpected method: ${call.method}');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(database, null);
        messenger.setMockMethodCallHandler(timer, null);
      });

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const SadhanaApp());
      await tester.pumpAndSettle();
      expect(find.text('Guru Sakash'), findsOneWidget);
      await tap(find.text('More'));
      await tap(find.text('Backup'));
      await tap(find.text('Save a backup'));
      expect(exported, isTrue);
      await tap(find.text('Restore from backup'));
      expect(find.text('Replace diary history?'), findsOneWidget);
      expect(imported, isFalse);
      await tap(find.text('Cancel'));
      expect(imported, isFalse);
      await tap(find.text('Restore from backup'));
      await tap(find.widgetWithText(FilledButton, 'Replace history'));
      expect(imported, isTrue);
      expect(find.text('Киртан'), findsOneWidget);
      expect(find.text('Гуру сакаш'), findsNothing);
      expect(
        find.text('Entries restored: 2. Rows skipped: 1.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
