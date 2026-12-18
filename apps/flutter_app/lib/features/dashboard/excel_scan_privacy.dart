import 'package:flutter/material.dart';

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
  const ExcelScanPrivacyPanel({super.key, required this.status});

  final ExcelScanPrivacy status;

  static const _verifiedStatements = [
    'Processing mode: Secure local',
    'Workbook data sent externally: No',
    'Rows and cell values sent externally: No',
    'Column names sent externally: No',
    'User queries sent externally: No',
    'Remote AI analysis: Disabled',
    'Privacy audit: Ready',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Excel scan privacy',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (status.canScan)
                for (final statement in _verifiedStatements)
                  Text(statement, style: Theme.of(context).textTheme.bodySmall)
              else
                const Text(ExcelScanPrivacy.blockedMessage),
            ],
          ),
        ),
      ),
    );
  }
}
