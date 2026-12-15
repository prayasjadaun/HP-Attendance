// Renders the Iconsax tab icons to PNGs for the native iOS 26 Liquid Glass
// tab bar (it can't draw icon fonts). Re-run after changing a tab icon:
//   flutter test tool/render_nav_icons_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

const _icons = {
  'attendance': Iconsax.finger_scan_copy,
  'leaves': Iconsax.clipboard_text_copy,
  'calendar': Iconsax.calendar_2_copy,
  'reports': Iconsax.chart_2_copy,
  'settings': Iconsax.setting_2_copy,
};

void main() {
  test('render nav icons', () async {
    final fontFile = Directory('${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev')
        .listSync()
        .whereType<Directory>()
        .firstWhere((d) => d.path.contains('iconsax_flutter-'));
    final bytes = File('${fontFile.path}/fonts/FlutterIconsax.ttf').readAsBytesSync();
    final loader = FontLoader('packages/iconsax_flutter/FlutterIconsax')
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();

    const size = 78.0; // 26pt @3x, same as Housy Inspect
    for (final e in _icons.entries) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(e.value.codePoint),
          style: TextStyle(
            fontFamily: e.value.fontFamily,
            package: e.value.fontPackage,
            fontSize: size,
            color: Colors.black,
            height: 1,
          ),
        ),
      )..layout();
      tp.paint(canvas, Offset((size - tp.width) / 2, (size - tp.height) / 2));
      final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('assets/nav/${e.key}.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
