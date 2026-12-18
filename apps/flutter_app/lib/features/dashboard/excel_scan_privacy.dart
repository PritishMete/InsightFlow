import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

enum ExcelScanPrivacy {
  incomplete,
  secureLocal;

  static const blockedMessage =
      'Privacy verification incomplete. Scan is blocked until this is resolved.';

  bool get canScan => this == secureLocal;

  static ExcelScanPrivacy verify({
    required bool secureLocalMode,
    required bool runtimeReady,
  }) => secureLocalMode && runtimeReady ? secureLocal : incomplete;

  VoidCallback? scanAction({required bool ready, required VoidCallback scan}) =>
      canScan && ready ? scan : null;
}

class ExcelScanPrivacyPanel extends StatelessWidget {
  const ExcelScanPrivacyPanel({
    super.key,
    required this.status,
    this.onDeveloperAudit,
  });

  final ExcelScanPrivacy status;
  final VoidCallback? onDeveloperAudit;

  static const _verifiedStatements = [
    'Processing mode: Secure local',
    'Workbook data sent externally: No',
    'Rows and cell values sent externally: No',
    'Column names sent externally: No',
    'User queries sent externally: No',
    'Remote AI analysis: Disabled',
  ];

  Future<void> _showDetails(BuildContext context) async {
    final audit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: GestureDetector(
          // Deliberate developer gesture. The audit still requires an exact
          // synthetic worksheet and the usual authenticated scan authorization.
          excludeFromSemantics: true,
          onLongPress: onDeveloperAudit == null
              ? null
              : () => Navigator.of(dialogContext).pop(true),
          child: const Text('Excel scan privacy'),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final statement in _verifiedStatements) Text(statement),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (audit == true && context.mounted) onDeveloperAudit?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: status.canScan
            ? Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    'Secure local mode',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TextButton(
                    onPressed: () => _showDetails(context),
                    child: const Text('View privacy details'),
                  ),
                ],
              )
            : const Text(ExcelScanPrivacy.blockedMessage),
      ),
    );
  }
}

abstract final class ExcelSyntheticAuditFixture {
  static const sheet = 'AuditWorksheetS5N3';
  static const query = 'Count records by AuditHeaderZ9K6';
  static const rows = <List<String>>[
    ['AuditHeaderZ9K6'],
    ['AuditCellB8R2'],
    ['AuditSyntheticValueQ4P1'],
  ];

  static bool matches(String? name, List<dynamic> matrix) =>
      name == sheet &&
      matrix.length == rows.length &&
      List.generate(rows.length, (index) {
        final row = matrix[index];
        return row is List && listEquals<dynamic>(row, rows[index]);
      }).every((matches) => matches);
}
