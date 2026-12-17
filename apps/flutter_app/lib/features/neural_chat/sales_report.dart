import 'report_request.dart';

String _norm(Object? value) => (value ?? '')
    .toString()
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[_\s-]+'), ' ');

const _dimensions = <String, List<String>>{
  'category': ['product category', 'category'],
  'region': ['region', 'sales region'],
  'brand': ['brand', 'brand name'],
  'store': ['store location', 'store', 'store name'],
  'channel': ['sales channel', 'channel'],
  'product': ['product name', 'product'],
  'customer segment': ['customer segment'],
  'payment method': ['payment method'],
};

int _find(List<String> names, List<String> aliases) {
  final matches = [
    for (int i = 0; i < names.length; i++)
      if (aliases.contains(names[i])) i,
  ];
  if (matches.length > 1)
    throw FormatException(
      'Multiple matching columns. Select a range containing only one of: ' +
          matches.map((i) => names[i]).join(', ') +
          '.',
    );
  return matches.isEmpty ? -1 : matches.single;
}

DateTime? _date(dynamic v) {
  if (v is num && v >= 61 && v < 2958466)
    return DateTime.utc(1899, 12, 30).add(Duration(days: v.floor()));
  final m = RegExp(
    r'^(\d{4})-(\d\d?)-(\d\d?)(?:[ T]\d\d:\d\d(?::\d\d)?)?$',
  ).firstMatch(v.toString().trim());
  if (m == null) return null;
  final parts = [for (int i = 1; i <= 3; i++) int.parse(m[i]!)];
  final d = DateTime.utc(parts[0], parts[1], parts[2]);
  return d.month == parts[1] && d.day == parts[2] ? d : null;
}

DateTime _start(DateTime d, String grain) => switch (grain) {
  'day' => d,
  'week' => d.subtract(Duration(days: d.weekday - 1)),
  'year' => DateTime.utc(d.year),
  'quarter' => DateTime.utc(d.year, 1 + 3 * ((d.month - 1) ~/ 3)),
  _ => DateTime.utc(d.year, d.month),
};
DateTime _next(DateTime d, String grain) => switch (grain) {
  'day' => d.add(const Duration(days: 1)),
  'week' => d.add(const Duration(days: 7)),
  'year' => DateTime.utc(d.year + 1),
  'quarter' => DateTime.utc(d.year, d.month + 3),
  _ => DateTime.utc(d.year, d.month + 1),
};
String _label(DateTime d, String grain) => switch (grain) {
  'year' => d.year.toString(),
  'quarter' => '${d.year} Q${1 + (d.month - 1) ~/ 3}',
  'month' => d.toIso8601String().substring(0, 7),
  _ => d.toIso8601String().substring(0, 10),
};

Map<String, dynamic> salesReport(List matrix, String query) {
  final intent = reportRequest(query);
  if (intent != ReportIntent.dashboard && intent != ReportIntent.trend)
    throw const FormatException('Request one report at a time.');
  if (matrix.length < 2)
    throw const FormatException('Scan a worksheet containing sales first.');
  final headers = (matrix.first as List).map(_norm).toList();
  final q = _norm(query);
  final trend = intent == ReportIntent.trend;
  final measure = _find(headers, [
    'sales',
    'sales amount',
    'total sales',
    'revenue',
    'net sales',
    'net revenue',
    'total revenue',
    'total amount',
  ]);
  if (measure < 0)
    throw const FormatException(
      'Include a Sales, Revenue or Total Amount column in the scanned range.',
    );
  final date = trend
      ? _find(headers, [
          'date',
          'order date',
          'transaction date',
          'sales date',
          'invoice date',
        ])
      : -1;
  if (trend && date < 0)
    throw const FormatException(
      'Include a Date or Order Date column for a sales trend.',
    );
  final grains =
      {
            'day': 'daily|by day',
            'week': 'weekly|by week',
            'month': 'monthly|by month',
            'quarter': 'quarterly|by quarter',
            'year': 'annual|yearly|by year',
          }.entries
          .where((e) => RegExp(e.value).hasMatch(q))
          .map((e) => e.key)
          .toList();
  if (grains.length > 1)
    throw const FormatException('Choose one time interval.');
  final grain = grains.isEmpty ? 'month' : grains.single;
  final groups = <int, Map<String, double>>{};
  if (!trend) {
    for (final e in _dimensions.entries) {
      final requested = e.value.any(
        (a) => RegExp(
          'by ' + a + r'\b',
        ).hasMatch(q.replaceAll('product category', 'category')),
      );
      if (q.contains(' by ') && !requested) continue;
      final i = _find(headers, e.value);
      if (i < 0 && requested)
        throw FormatException(
          'Include a matching ' + e.key + ' column in the scan.',
        );
      if (i >= 0) groups[i] = {};
      if (groups.length == 2 || requested) break;
    }
  }
  final periods = <DateTime, double>{};
  final currencies = <String>{};
  final currency = _find(headers, ['currency', 'currency code']);
  double total = 0;
  int used = 0, skipped = 0;
  for (final row in matrix.skip(1).cast<List>()) {
    if (row.length != headers.length)
      throw const FormatException('Scan a rectangular worksheet range.');
    final raw = row[measure];
    final amount = raw is num
        ? raw.toDouble()
        : double.tryParse(raw.toString().trim());
    final d = trend ? _date(row[date]) : null;
    if (amount == null || !amount.isFinite || (trend && d == null)) {
      skipped++;
      continue;
    }
    if (currency >= 0) currencies.add(_norm(row[currency]));
    used++;
    total += amount;
    if (d != null)
      periods.update(
        _start(d, grain),
        (v) => v + amount,
        ifAbsent: () => amount,
      );
    groups.forEach((index, values) {
      final key = (row[index] ?? '').toString().trim();
      values.update(
        key.isEmpty ? '(Unspecified)' : key,
        (v) => v + amount,
        ifAbsent: () => amount,
      );
    });
  }
  if (currencies.length > 1)
    throw const FormatException('Choose one currency before aggregating.');
  if (used == 0)
    throw const FormatException(
      'No usable rows. Use numeric sales and Excel dates or YYYY-MM-DD.',
    );
  final tables = <Map<String, dynamic>>[];
  var summary = 'Sales ' + total.toStringAsFixed(2) + ' across $used rows.';
  if (trend) {
    if (periods.length < 2)
      throw const FormatException(
        'Need two distinct periods. Check the date format or choose a shorter interval.',
      );
    final dates = periods.keys.toList()..sort();
    final rows = <List>[];
    double? previous;
    for (var d = dates.first; !d.isAfter(dates.last); d = _next(d, grain)) {
      if (rows.length >= 2000)
        throw const FormatException(
          'More than 2,000 periods. Choose a wider interval.',
        );
      final value = periods[d];
      final change = value == null || previous == null || previous == 0
          ? null
          : (value - previous) / previous.abs();
      rows.add([_label(d, grain), value, change]);
      previous = value;
    }
    final rate = rows.last.last as double?;
    summary +=
        ' Latest ' +
        rows.last.first.toString() +
        ': ' +
        previous!.toStringAsFixed(2) +
        (rate == null
            ? ' (no comparable prior period).'
            : ' (' + (rate * 100).toStringAsFixed(1) + '% vs prior $grain).');
    tables.add({'heading': 'Sales by $grain', 'rows': rows});
  } else {
    groups.forEach((i, g) {
      final ranked = g.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      tables.add({
        'heading': 'Top sales by ' + headers[i],
        'rows': [
          for (final e in ranked.take(10)) [e.key, e.value],
        ],
      });
    });
    if (groups.isEmpty)
      throw const FormatException(
        'Include a category, product, brand, region, channel or store for the dashboard.',
      );
  }
  return {
    'kind': intent!.name,
    'measure': headers[measure],
    'total': total,
    'used': used,
    'skipped': skipped,
    'currency': currencies.isEmpty ? '' : currencies.single.toUpperCase(),
    'tables': tables,
    'summary':
        summary +
        (skipped == 0
            ? ''
            : ' $skipped rows excluded for missing or invalid inputs.'),
  };
}
