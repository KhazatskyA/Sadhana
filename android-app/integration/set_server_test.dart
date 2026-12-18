import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/practice_sets.dart';

// Run explicitly against a disposable local DB. Creates one private upload.
void main() {
  test(
    'Flutter uploads a private copy and downloads by UID from Rust',
    () async {
      const server = SetServer();
      final random = Random.secure();
      final uid = List.generate(
        48,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();
      final source = exportSet(
        PracticeSet(defaultSetId, 'Проверка', uid: uid),
        [
          ...practices,
          const Practice(
            'test-plan',
            'План',
            'Plan',
            timed: true,
            steps: [
              PracticeStep('kirtan', 60, tickSeconds: 7),
              PracticeStep('kirtan', 60, tickSeconds: 0),
              PracticeStep('kirtan', 60),
            ],
          ),
        ],
        forServer: true,
      );
      await server.upload(uid, source);
      final doc = parseSet(await server.download(uid));
      expect(doc['name'], 'Проверка');
      expect(doc['practices'].length, practices.length + 1);
      expect(
        PracticeStep.fromList(
          doc['practices'].last['steps'],
        ).map((s) => s.tickSeconds),
        [7, 0, null],
      );
      final published = await server.published(0);
      expect(published.any((row) => row['uid'] == uid), isFalse);
      for (final row in published.take(1)) {
        final public = parseSet(await server.download(row['uid']));
        expect(public['name'], row['name']);
        expect(public['practices'].length, row['count']);
      }
    },
  );
}
