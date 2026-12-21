import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _solidBackdrop() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, 32, 32),
    ui.Paint()..color = const ui.Color(0xFFFF0000),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(32, 32);
  picture.dispose();
  return image;
}

Future<int> _centreAlpha(
    ui.FragmentProgram program, ui.Image backdrop, double origin) async {
  final shader = program.fragmentShader()
    ..setFloat(0, 16)
    ..setFloat(1, 16)
    ..setFloat(2, 32)
    ..setFloat(3, 32)
    ..setFloat(4, origin)
    ..setFloat(5, origin)
    ..setFloat(6, 4)
    ..setFloat(7, 6)
    ..setFloat(8, 1.32)
    ..setFloat(9, 1)
    ..setFloat(10, 1)
    ..setImageSampler(0, backdrop);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, 16, 16),
    ui.Paint()..shader = shader,
  );
  final picture = recorder.endRecording();
  final output = await picture.toImage(16, 16);
  final bytes = await output.toByteData(format: ui.ImageByteFormat.rawRgba);
  expect(bytes, isNotNull);
  final alpha = bytes!.getUint8(((8 * 16) + 8) * 4 + 3);
  output.dispose();
  picture.dispose();
  return alpha;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shader rejects invalid capture coordinates and samples valid pixels',
      () async {
    final program =
        await ui.FragmentProgram.fromAsset('shaders/overview_refraction.frag');
    final backdrop = await _solidBackdrop();
    try {
      expect(await _centreAlpha(program, backdrop, 8), 255);
      expect(await _centreAlpha(program, backdrop, 1000), 0);
      expect(await _centreAlpha(program, backdrop, -1000), 0);
    } finally {
      backdrop.dispose();
    }
  });
}
