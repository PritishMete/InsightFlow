import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/overview_refraction_viewport.dart';

void main() {
  testWidgets('lens bounds track a scrolling panel in backdrop coordinates',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backdropKey = GlobalKey();
    final panelKey = GlobalKey();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(
            child: ColoredBox(
              key: backdropKey,
              color: Colors.black,
              child: const SizedBox.expand(),
            ),
          ),
          SingleChildScrollView(
            child: SizedBox(
              height: 1200,
              child: Column(children: [
                const SizedBox(height: 300),
                SizedBox(key: panelKey, width: 280, height: 120),
              ]),
            ),
          ),
        ]),
      ),
    ));

    Rect bounds() => overviewLensBounds(
          backdropKey.currentContext!.findRenderObject()! as RenderBox,
          panelKey.currentContext!.findRenderObject()! as RenderBox,
        );

    final before = bounds();
    expect(before.top, closeTo(300, 1));
    expect(before.size, const Size(280, 120));

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();
    final after = bounds();
    expect(after.top, closeTo(before.top - 180, 1));
    expect(after.left, closeTo(before.left, 1));
    expect(after.size, before.size);

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(bounds().top, closeTo(before.top, 1));
  });
}
