import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('iconset', (tester) async {
    final dir = Directory(Platform.environment['ICON_DIR']!);
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.svg')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    tester.view.physicalSize = const Size(1400, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final svgs = [for (final f in files) f.readAsStringSync()];
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFFFBF4E4),
        child: Wrap(children: [
          for (final s in svgs)
            Padding(
              padding: const EdgeInsets.all(6),
              child: Column(children: [
                SvgPicture.string(s, width: 72, height: 72, colorFilter: const ColorFilter.mode(Color(0xFF3B2C20), BlendMode.srcIn)),
                SvgPicture.string(s, width: 24, height: 24, colorFilter: const ColorFilter.mode(Color(0xFFA34B26), BlendMode.srcIn)),
              ]),
            ),
        ]),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
    await expectLater(find.byType(ColoredBox), matchesGoldenFile('iconset.png'));
  });
}
