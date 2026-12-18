import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:liquid_glass_widgets/features/dashboard/excel_scan_privacy.dart';

void main() {
  for (final (local, runtime) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    testWidgets('scan gate: local=$local, runtime=$runtime', (tester) async {
      final status = ExcelScanPrivacy.verify(
        secureLocalMode: local,
        runtimeReady: runtime,
      );
      var scans = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ExcelScanPrivacyPanel(status: status),
                FilledButton(
                  onPressed: status.scanAction(
                    ready: true,
                    scan: () => scans++,
                  ),
                  child: const Text('Run Scan'),
                ),
              ],
            ),
          ),
        ),
      );
      final verified = local && runtime;
      expect(
        find.text(ExcelScanPrivacy.blockedMessage),
        verified ? findsNothing : findsOneWidget,
      );
      for (final line in [
        'Processing mode: Secure local',
        'Workbook data sent externally: No',
        'Rows and cell values sent externally: No',
        'Column names sent externally: No',
        'User queries sent externally: No',
        'Remote AI analysis: Disabled',
        'Privacy audit: Ready',
      ]) {
        expect(find.text(line), verified ? findsOneWidget : findsNothing);
      }
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed ==
            null,
        !verified,
      );
      await tester.tap(find.text('Run Scan'));
      expect(scans, verified ? 1 : 0);
      expect(status.scanAction(ready: false, scan: () => scans++), isNull);
    });
  }
}
