import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:liquid_glass_widgets/features/dashboard/excel_scan_privacy.dart';

void main() {
  test('audit accepts only the exact named synthetic worksheet', () {
    final rows = ExcelSyntheticAuditFixture.rows;
    final sheet = ExcelSyntheticAuditFixture.sheet;
    expect(ExcelSyntheticAuditFixture.matches(sheet, rows), isTrue);
    expect(ExcelSyntheticAuditFixture.matches('Sheet1', rows), isFalse);
    expect(
      ExcelSyntheticAuditFixture.matches(sheet, [
        ...rows,
        ['other'],
      ]),
      isFalse,
    );
    expect(
      ExcelSyntheticAuditFixture.matches(sheet, [
        rows.first,
        ['other'],
        rows.last,
      ]),
      isFalse,
    );
  });

  testWidgets(
    'developer audit needs the deliberate gesture in privacy details',
    (tester) async {
      var audits = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExcelScanPrivacyPanel(
              status: ExcelScanPrivacy.secureLocal,
              onDeveloperAudit: () => audits++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('View privacy details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excel scan privacy'));
      expect(audits, 0);
      await tester.longPress(find.text('Excel scan privacy'));
      await tester.pumpAndSettle();
      expect(audits, 1);
    },
  );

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
      expect(
        find.text('Secure local mode'),
        verified ? findsOneWidget : findsNothing,
      );
      expect(find.text('Workbook data sent externally: No'), findsNothing);
      if (verified) {
        await tester.tap(find.text('View privacy details'));
        await tester.pumpAndSettle();
      }
      for (final line in [
        'Processing mode: Secure local',
        'Workbook data sent externally: No',
        'Rows and cell values sent externally: No',
        'Column names sent externally: No',
        'User queries sent externally: No',
        'Remote AI analysis: Disabled',
      ]) {
        expect(find.text(line), verified ? findsOneWidget : findsNothing);
      }
      if (verified) {
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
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
