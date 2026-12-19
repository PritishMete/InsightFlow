import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/overview_refraction_viewport.dart';

void main() {
  testWidgets('Overview backdrop has no repeating line or ring edges',
      (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 512,
          height: 320,
          child: RepaintBoundary(
            key: key,
            child: const OverviewBackdropPattern(
              background: Color(0xFF0B0D12),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      expect(data, isNotNull);
      final bytes = data!.buffer.asUint8List();
      int channel(int x, int y, int c) => bytes[(y * image.width + x) * 4 + c];
      var maxStep = 0;
      for (var y = 16; y < 304; y += 7) {
        for (var x = 16; x < 496; x++) {
          for (var c = 0; c < 3; c++) {
            final step = (channel(x, y, c) - channel(x - 1, y, c)).abs();
            if (step > maxStep) maxStep = step;
          }
        }
      }
      for (var x = 16; x < 496; x += 7) {
        for (var y = 16; y < 304; y++) {
          for (var c = 0; c < 3; c++) {
            final step = (channel(x, y, c) - channel(x, y - 1, c)).abs();
            if (step > maxStep) maxStep = step;
          }
        }
      }
      expect(maxStep, lessThan(10),
          reason: 'A grid stroke or circle outline creates a sharp pixel step.');
      expect(channel(80, 80, 0), isNot(channel(430, 240, 0)),
          reason: 'The backdrop should still contain real, soft color variation.');
    } finally {
      image.dispose();
    }
  });
}
