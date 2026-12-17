import 'dart:math' as math;

enum ReportIntent { dashboard, trend, other }

/// Synthetic labels only. Neither worksheet cells nor user messages are retained.
const reportTraining = {
  ReportIntent.dashboard: [
    'create a business dashboard',
    'make a sales dashboard',
    'generate my revenue dashboard',
    'build a dashboard by region',
    'show me a retail dashboard',
    'produce the dashboard',
    'prepare a business dashboard by category',
    'create a dashboard for my data',
    'give me an excel dashboard',
    'generate a dashboard',
    'business dashboard please',
    'build a KPI dashboard',
    'create a dashboard by brand',
    'make my dashboard',
  ],
  ReportIntent.trend: [
    'analyze sales trends',
    'show me the sales trend',
    'plot revenue over time',
    'analyse monthly sales trends',
    'chart the revenue trend',
    'show quarterly sales trends',
    'create a sales trend chart',
    'generate a sales trend report',
    'compare sales by month',
    'analyze revenue trends',
    'show sales over time',
    'analyze daily sales trends',
    'give me a sales trend',
    'show yearly revenue trends',
  ],
  ReportIntent.other: [
    'scan the data',
    'show duplicate rows',
    'generate a quality report',
    'compute total revenue',
    'filter by store',
    'show top products',
    'create a pivot table',
    'find missing values',
    'what is a dashboard',
    'explain sales trends',
    'do not create a dashboard',
    'sort product names',
    'calculate revenue by region',
    'how do I build a dashboard',
    'show all transactions',
  ],
};

List<String> _tokens(String text) => RegExp('[a-z0-9]+')
    .allMatches(text.toLowerCase())
    .map((m) => m[0]!)
    .where(
      (s) => !const {
        'a',
        'the',
        'please',
        'me',
        'my',
        'can',
        'you',
        'for',
        'this',
        'data',
        'dataset',
      }.contains(s),
    )
    .map(
      (s) => s == 'trends'
          ? 'trend'
          : s == 'analyse'
          ? 'analyze'
          : s,
    )
    .toList();

/// Two small classifiers fitted once per task pane. A command must also pass
/// an explicit permission grammar. Classifier scores alone never cause writes.
class ReportRouter {
  final counts = <ReportIntent, Map<String, int>>{};
  final totals = <ReportIntent, int>{};
  final vocab = <String>{};
  ReportRouter() {
    reportTraining.forEach((label, examples) {
      final table = counts[label] = {};
      totals[label] = 0;
      for (final phrase in examples) {
        for (final word in _tokens(phrase)) {
          table[word] = (table[word] ?? 0) + 1;
          vocab.add(word);
          totals[label] = totals[label]! + 1;
        }
      }
    });
  }
  ReportIntent predict(String text, {required bool cosine}) {
    final words = _tokens(text).where(vocab.contains).toList();
    if (words.isEmpty) return ReportIntent.other;
    double best = double.negativeInfinity;
    var winner = ReportIntent.other;
    for (final label in ReportIntent.values) {
      final table = counts[label]!;
      double score = 0;
      for (final word in words) {
        final n = table[word] ?? 0;
        score += cosine
            ? n.toDouble()
            : math.log((n + 1) / (totals[label]! + vocab.length));
      }
      if (cosine)
        score /= math.sqrt(table.values.fold<int>(0, (a, b) => a + b * b));
      if (score > best) {
        best = score;
        winner = label;
      }
    }
    return winner;
  }
}

final _router = ReportRouter();
final _topic = RegExp(
  r'\bdashboards?\b|\b(?:sales|revenue)\s+(?:trends?|over time)\b',
);
const _prefix =
    r'^(?:(?:can|could|would) you )?(?:please )?(?:build|make|create|generate|show|give|prepare|produce|plot|chart|analy[sz]e|display|run)(?: me)? (?:please )?(?:(?:a|an|the|my|this|new|excel|retail) )*';
const _suffix =
    r'(?: (?:for|on|in) (?:my |the |this |current )?(?:dataset|data|worksheet|sheet))?(?: please)?$';
final _dashboard = RegExp(
  _prefix +
      r'(?:(?:business|sales|revenue|kpi) )*dashboard(?: by (?:region|brand|category|product category|product|store|store location|channel|sales channel|customer segment|payment method))?' +
      _suffix,
);
final _trend = RegExp(
  _prefix +
      r'(?:(?:daily|weekly|monthly|quarterly|yearly|annual) )?(?:sales|revenue) (?:trends?|over time)(?: chart| report| analysis)?(?: by (?:day|week|month|quarter|year))?' +
      _suffix,
);

/// null passes through to the existing chat router. 'other' means clarify.
ReportIntent? reportRequest(String input) {
  final q = input
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[.!?]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  if (!_topic.hasMatch(q)) return null;
  if (!_dashboard.hasMatch(q) && !_trend.hasMatch(q)) return ReportIntent.other;
  final dashboard = q.contains('dashboard');
  final trend = RegExp(
    r'\b(?:sales|revenue) (?:trends?|over time)\b',
  ).hasMatch(q);
  if (dashboard == trend) return ReportIntent.other;
  final expected = dashboard ? ReportIntent.dashboard : ReportIntent.trend;
  final bayes = _router.predict(q, cosine: false);
  final nearest = _router.predict(q, cosine: true);
  if (bayes != expected && nearest != expected) return ReportIntent.other;
  return expected;
}
