import 'package:flutter_test/flutter_test.dart';
import '../lib/features/neural_chat/report_request.dart';

import '../lib/features/neural_chat/sales_report.dart';

void main() {
  const controlled = [
    ['Order Date', 'Region', 'Category', 'Total Amount'],
    ['2025-02-12', 'West', 'Toys', 150],
    ['2025-01-01', 'East', 'Games', 60],
    ['2025-01-02', 'West', 'Toys', 40],
    ['2025-03-01', 'East', 'Games', 0],
    ['2025-04-01', 'West', 'Games', 10],
    ['2025-06-01', 'East', 'Games', 50],
    ['2025-02-30', 'West', 'Games', ''],
  ];
  test('dashboard only on demand with requested grouping', () {
    final d = salesReport(controlled, 'Create a business dashboard by region');
    expect(d['total'], 310);
    expect(d['skipped'], 1);
    expect(d['tables'].single['rows'], [
      ['West', 200],
      ['East', 110],
    ]);
    expect(
      salesReport(controlled, 'Generate a business dashboard')['tables'].length,
      2,
    );
    expect(
      () => salesReport(controlled, 'scan for missing values'),
      throwsFormatException,
    );
  });
  test(
    'monthly series distinguishes zero and gaps and excludes invalid rows',
    () {
      final d = salesReport(controlled, 'Analyze monthly sales trends');
      expect(d['tables'].single['rows'], [
        ['2025-01', 100, null],
        ['2025-02', 150, 0.5],
        ['2025-03', 0, -1],
        ['2025-04', 10, null],
        ['2025-05', null, null],
        ['2025-06', 50, null],
      ]);
      expect(d['skipped'], 1);
    },
  );
  test('Excel serial dates and unsupported columns', () {
    final r = salesReport([
      ['Date', 'Sales'],
      [45658, 100],
      [45689, 120],
    ], 'Analyze sales trends');
    expect(r['tables'].single['rows'].last, ['2025-02', 120, 0.2]);
    expect(
      () => salesReport(controlled, 'Create a business dashboard by brand'),
      throwsFormatException,
    );
    expect(
      () => salesReport([
        ['Date', 'Revenue', 'Sales'],
        [1, 2, 3],
      ], 'Analyze sales trends'),
      throwsFormatException,
    );
    expect(
      () => salesReport([
        ['Region', 'Sales', 'Currency'],
        ['A', 1, 'USD'],
        ['B', 2, 'INR'],
      ], 'Generate a business dashboard'),
      throwsFormatException,
    );
  });

  test('independent report prompts and safety gate', () {
    final examples = {
      ReportIntent.dashboard: [
        'Please generate a business dashboard',
        'Build my dashboard by brand',
        'Create a retail sales dashboard',
        'Show me a dashboard by store location',
        'Make a business dashboard by sales channel',
      ],
      ReportIntent.trend: [
        'Analyze the monthly sales trends',
        'Show me sales over time',
        'Plot the quarterly revenue trend',
        'Please analyse sales trends',
        'Chart yearly sales trends',
      ],
      ReportIntent.other: [
        'Do not make a dashboard',
        'What is a sales trend?',
        'Can you explain the dashboard?',
        'Show me duplicate IDs',
        'Scan this workbook',
        'Find all customers',
        'Sort by revenue',
        'Count rows by status',
        'Generate a pivot table',
        'Inspect missing values',
      ],
    };
    final model = ReportRouter();
    for (final cosine in [false, true]) {
      int right = 0;
      examples.forEach((label, phrases) {
        for (final q in phrases) {
          if (model.predict(q, cosine: cosine) == label) right++;
          expect(reportRequest(q) ?? ReportIntent.other, label, reason: q);
        }
      });
      print('cosine=$cosine correct=$right/20 before command gate');
    }
    for (final q in [
      'create a dashboard and analyze sales trends',
      'create a dashboard without charts',
      'show me sales trends for 2025',
      'dashboard',
      'create a dashboard if sales rise',
      'explain how to create a dashboard',
    ]) {
      expect(reportRequest(q), ReportIntent.other, reason: q);
    }
    expect(reportRequest('sum revenue by region'), isNull);
  });
}
