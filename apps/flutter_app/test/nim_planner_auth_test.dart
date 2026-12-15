import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/core/services/agentic_command_executor.dart';

void main() {
  test(
    'both remote planners receive session headers only in HTTP headers',
    () async {
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer synthetic');
        expect(request.headers['x-insightflow-resource-id'], 'dataset-1');
        expect(request.body, isNot(contains('Bearer')));
        return http.Response(
          jsonEncode({
            'success': true,
            'plan': {'intent': 'unsupported'},
            'action': 'unknown',
          }),
          200,
        );
      });
      Future<Map<String, String>> headers() async => {
        'Authorization': 'Bearer synthetic',
        'X-InsightFlow-Resource-ID': 'dataset-1',
      };
      await http.runWithClient(() async {
        await parseAgenticCommand(
          userText: 'Explain the trend',
          availableColumns: ['Amount'],
          availableSheets: [],
          requestHeaders: headers,
        );
        await parseAgenticFilterPlan(
          userText: 'Show Amount above 10',
          availableColumns: ['Amount'],
          requestHeaders: headers,
        );
      }, () => client);
      expect(paths, ['/agentic_command', '/agentic_filter_plan']);
    },
  );
}
