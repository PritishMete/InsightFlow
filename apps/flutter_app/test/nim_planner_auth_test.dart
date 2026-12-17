import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/core/services/agentic_command_executor.dart';
import '../lib/core/services/ai_command_executor.dart';
import '../lib/core/services/currency_registry.dart';
import '../lib/core/services/local_categorization_service.dart';
import '../lib/core/services/local_llm_service.dart';
import '../lib/core/security/privacy_mode.dart';
import '../lib/features/neural_chat/report_request.dart';
import '../lib/features/neural_chat/sales_report.dart';

void main() {
  const private = 'secret+9900@example.invalid';
  const columns = ['Amount', 'Customer ID', 'Email', 'Unused Secret'];
  test(
    'no network calls for local commands, filters, corrections, reports or model fallback',
    () async {
      expect(secureLocalOnly, isTrue);
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          final loopback = HttpLocalLlmProvider.fromEnvironment();
          expect(
            await loopback.analyzeSentiment(
              reviews: [private],
              instruction: private,
            ),
            isEmpty,
          );
          expect(
            await loopback.categorizeValues(
              values: [private],
              instruction: private,
              semanticType: 'text',
            ),
            isEmpty,
          );
          final unsupported = await parseAgenticCommand(
            userText: 'Explain the anomaly for $private',
            availableColumns: columns,
            availableSheets: ['Confidential'],
          );
          expect(unsupported['action'], 'unknown');
          final response = await parseAgenticFilterPlan(
            userText: 'Show Email equals $private and Amount above 10',
            availableColumns: columns,
          );
          expect(response['plan']['filters'], [
            {'column': 'Email', 'operator': 'equals', 'value': private},
            {'column': 'Amount', 'operator': 'greater_than', 'value': '10'},
          ]);
          final unknown = await parseAgenticFilterPlan(
            userText: 'Filter by secret phrase $private',
            availableColumns: columns,
          );
          expect(unknown['success'], false);
          expect(
            await submitCorrection(
              text: private,
              wrongIntent: 'x',
              correctIntent: 'y',
            ),
            false,
          );
          await suggestAgenticSheetName(query: private, operation: 'filter');
          final result = await executeAgenticCategorization(
            userText: 'Categorize Email',
            rows: [
              {'Email': private},
            ],
            categorize: {
              'sourceColumns': ['Email'],
            },
          );
          expect(result['success'], true);
          final sentiment = await LocalCategorizationService.analyzeSentiment(
            sourceRows: [
              ['Review'],
              ['excellent $private'],
            ],
            reviewColumn: 'Review',
          );
          expect(sentiment['sentiment_values'], ['Positive']);
          for (final query in [
            'Generate a business dashboard',
            'Analyze monthly sales trends',
          ]) {
            expect(reportRequest(query), isNotNull);
            final report = salesReport([
              ['Date', 'Sales', 'Category'],
              ['2025-01-01', 200, private],
              ['2025-02-01', 300, private],
            ], query);
            expect(report['summary'], contains('500'));
          }
        },
        () => MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 500);
        }),
      );
      expect(requests, isEmpty);
    },
  );

  test(
    'only complete unambiguous conditions go to the local pipeline',
    () async {
      Future<Map<String, dynamic>> parse(String text) =>
          parseAgenticFilterPlan(userText: text, availableColumns: columns);
      final response = await parse(
        'Filter rows where Customer ID = "A and B" or Amount between 2 and 8',
      );
      expect(response['plan']['logic'], 'OR');
      expect(response['plan']['filters'][0]['value'], 'A and B');
      expect(response['plan']['filters'][1]['value2'], '8');
      for (final bad in [
        'Show Amount > 3 or Unknown = 1',
        'Filter Amount between 3',
        'Show Amount > 3 and Amount < 7 or Amount = 8',
      ]) {
        expect((await parse(bad))['needsClarification'], true);
      }
      final duplicate = await parseAgenticFilterPlan(
        userText: 'Show Amount > 6',
        availableColumns: ['Amount', 'amount'],
      );
      expect(duplicate['needsClarification'], true);
    },
  );

  test(
    'cross rates use a fixed public list independent of the rows, reused for subsequent conversions',
    () async {
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          for (final source in ['EUR', 'GBP']) {
            final result = await LocalCategorizationService.execute(
              sourceRows: [
                ['Amount', 'Notes'],
                ['$source 54321', private],
              ],
              sourceColumns: ['Amount'],
              allColumns: false,
              targetCurrency: 'INR',
            );
            expect(result.rows[1][0], 108642);
          }
        },
        () => MockClient((request) async {
          requests.add(request);
          final target = request.url.queryParameters['target'];
          return http.Response(
            jsonEncode({
              'base': 'USD',
              'target': target,
              'rate': target == 'INR' ? 4 : 2,
            }),
            200,
          );
        }),
      );
      expect(
        requests.map((r) => r.url.queryParameters['target']),
        unorderedEquals(kCurrencyTargetRegistry.keys.where((c) => c != 'USD')),
      );
      for (final req in requests) {
        expect(req.method, 'GET');
        expect(req.url.path, '/currency/rates');
        expect(
          req.url.queryParameters.keys,
          unorderedEquals(['base', 'target']),
        );
        expect(req.url.queryParameters['base'], 'USD');
        expect(req.body, isEmpty);
        expect(req.headers.containsKey('authorization'), isFalse);
      }
    },
  );
}
