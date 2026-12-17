const _operators = {
  'is not': 'not_equals',
  'not equal to': 'not_equals',
  '!=': 'not_equals',
  '<>': 'not_equals',
  'is': 'equals',
  'equals': 'equals',
  'equal to': 'equals',
  '=': 'equals',
  '==': 'equals',
  'contains': 'contains',
  'more than': 'greater_than',
  'greater than': 'greater_than',
  'above': 'greater_than',
  'over': 'greater_than',
  '>': 'greater_than',
  'less than': 'less_than',
  'below': 'less_than',
  'under': 'less_than',
  '<': 'less_than',
  'at least': 'greater_than_equal',
  '>=': 'greater_than_equal',
  'at most': 'less_than_equal',
  '<=': 'less_than_equal',
  'between': 'between',
};

final _operator = RegExp(
  r'^(?:is\s+)?(not equal to|is not|equal to|equals|is|contains|more than|greater than|above|over|less than|below|under|at least|at most|between)\s+|^(>=|<=|!=|<>|==|=|>|<)\s*',
  caseSensitive: false,
);
final _literal = RegExp(
  r'''^(?:"([^"]+)"|'([^']+)'|([^"']+?))(?=\s+(?:and|or)\s+|$)''',
  caseSensitive: false,
);
final _join = RegExp(r'^\s+(and|or)\s+', caseSensitive: false);

/// Only plan a complete expression. Never execute the first half of a filter
/// that contains an unresolved column, missing operand or mixed connectors.
Map<String, dynamic>? namedFilterPlan(String text, List<String> headers) {
  const clarify = {
    'success': false,
    'needsClarification': true,
    'error':
        'Use exact column names and one connector, AND or OR. Quote text containing a connector.',
  };
  var rest = text.trim().replaceFirst(
    RegExp(
      r'^(?:show|find|filter|display|list|give|fetch|view|return)\s+(?:me\s+)?(?:all\s+)?(?:(?:the\s+)?(?:rows|records|data)\s+)?',
      caseSensitive: false,
    ),
    '',
  );
  rest = rest.replaceFirst(
    RegExp(r'^(?:where|with|having|by)\s+', caseSensitive: false),
    '',
  );
  final filters = <Map<String, dynamic>>[];
  String? logic;
  String? readValue() {
    final m = _literal.firstMatch(rest);
    if (m == null) return null;
    rest = rest.substring(m.end);
    return m[1] ?? m[2] ?? m[3]!.trim();
  }

  while (true) {
    final lower = rest.toLowerCase();
    String? column;
    RegExpMatch? operator;
    var duplicates = false;
    for (final header in headers) {
      final name = header.trim();
      if (name.isEmpty || !lower.startsWith(name.toLowerCase())) continue;
      final tail = rest.substring(name.length);
      if (!RegExp(r'^[\s<>=!]').hasMatch(tail)) continue;
      final m = _operator.firstMatch(tail.trimLeft());
      if (m == null || name.length < (column?.length ?? 0)) continue;
      duplicates = column?.length == name.length;
      column = name;
      operator = m;
    }
    if (duplicates) return clarify;
    if (column == null || operator == null)
      return filters.isEmpty ? null : clarify;
    final op = _operators[(operator[1] ?? operator[2]!).toLowerCase()]!;
    rest = rest.substring(column.length).trimLeft().substring(operator.end);
    final value = readValue();
    if (value == null || value.isEmpty) return clarify;
    final filter = <String, dynamic>{
      'column': column,
      'operator': op,
      'value': value,
    };
    if (op == 'between') {
      final and = _join.firstMatch(rest);
      if (and == null || and[1]!.toLowerCase() != 'and') return clarify;
      rest = rest.substring(and.end);
      final end = readValue();
      if (end == null || end.isEmpty) return clarify;
      filter['value2'] = end;
    }
    filters.add(filter);
    if (rest.isEmpty) break;
    final join = _join.firstMatch(rest);
    if (join == null) return clarify;
    final next = join[1]!.toUpperCase();
    if (logic != null && next != logic) return clarify;
    logic = next;
    rest = rest.substring(join.end);
  }
  return {
    'success': true,
    'planner': 'local',
    'plan': {
      'intent': 'filter',
      'logic': logic ?? 'AND',
      'exactColumns': true,
      'filters': filters,
    },
  };
}
