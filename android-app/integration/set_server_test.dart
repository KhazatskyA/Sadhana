import 'package:flutter_test/flutter_test.dart';
import 'package:sadhana/diary.dart';
import 'package:sadhana/practice_sets.dart';

// Run explicitly against a disposable local DB. Creates one private upload.
void main() {
  test(
    'Flutter uploads a private copy and downloads by UID from Rust',
    () async {
      const server = SetServer();
      final source = exportSet(
        const PracticeSet(defaultSetId, 'Проверка'),
        practices,
      );
      final uid = await server.upload(source);
      final doc = parseSet(await server.download(uid));
      expect(doc['name'], 'Проверка');
      expect(doc['practices'].length, practices.length);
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
