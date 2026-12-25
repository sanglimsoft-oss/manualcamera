import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Size of a README screenshot in logical pixels, saved at twice that.
const shotSize = ui.Size(390, 844);

/// Loads the real fonts, since tests draw boxes instead of letters.
Future<void> loadShotFonts() async {
  final fonts = Directory(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  );
  Future<void> load(String family, List<String> files) {
    final loader = FontLoader(family);
    for (final name in files) {
      final bytes = File('${fonts.path}/$name').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    return loader.load();
  }

  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
  await load('Roboto', [
    for (final weight in ['Thin', 'Light', 'Regular', 'Medium', 'Bold'])
      'Roboto-$weight.ttf',
  ]);
}

/// With `SHOTS=1`, saves what is on screen as `docs/<name>.png`.
Future<void> saveShot(WidgetTester tester, String name) async {
  if (Platform.environment['SHOTS'] != '1') return;
  final view = tester.binding.renderViews.first;
  await tester.runAsync(() async {
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(
      ui.Offset.zero & (shotSize * 2),
      pixelRatio: 1,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('docs/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
  });
}

/// Makes the test window look like a phone in dark mode.
void usePhone(WidgetTester tester) {
  tester.view.physicalSize = shotSize * 2;
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.platformBrightnessTestValue = ui.Brightness.dark;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}
