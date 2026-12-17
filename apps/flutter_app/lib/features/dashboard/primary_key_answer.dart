bool isSimpleKeyQuestion(String text) =>
    RegExp(r'\bprimary\s+keys?\b', caseSensitive: false).hasMatch(text) &&
    !RegExp(
      r'\b(detail\w*|why|explain|duplicates?|conflict\w*|missing|rows?|review|correct\w*|remove|delete|change|fix|check|scan|count\w*)\b',
      caseSensitive: false,
    ).hasMatch(text);

String scanKeyAnswer(Map profile) => keyAnswer(
  (profile['duplicate_key_options'] as List? ?? []).whereType<Map>(),
  profile['dataset_overview']?['rows'] as int? ?? 0,
);

String keyAnswer(Iterable<Map> options, int rows) {
  final valid = options.where((o) => o['recommended'] == true);
  final singles = valid.where((o) => o['kind'] != 'composite');
  if (singles.isNotEmpty)
    return 'Primary key candidates: ' +
        singles.map((o) => o['label']).take(3).join(' or ') +
        '.';
  final near = options
      .where(
        (o) =>
            rows > 0 &&
            o['kind'] == 'single_column' &&
            o['missing_rows'] == 0 &&
            o['unique_values'] < rows &&
            o['unique_values'] / rows >= 0.999,
      )
      .toList();
  final lines = <String>[];
  if (near.length == 1) {
    lines.add(
      'Likely key: ' +
          near.single['label'].toString() +
          '. Review duplicates first.',
    );
  }
  if (valid.isNotEmpty) {
    lines.add(
      'Unique combinations: ' +
          valid.map((o) => o['label']).take(2).join(' or ') +
          '.',
    );
  }
  return lines.isEmpty
      ? 'No complete, unique key found. Consider adding a record_id.'
      : lines.join('\n');
}

// Reuse the profile and the in-memory scan. Stop at the first two useful pairs.
List<Map<String, dynamic>> scanKeyOptions(
  List<Map<String, dynamic>> schema,
  List<List<dynamic>> rows,
) {
  final options = <Map<String, dynamic>>[];
  final complete = <int>[];
  for (var i = 0; i < schema.length; i++) {
    final field = schema[i];
    if (field['role'] != 'identifier' &&
        field['key_candidate'] != true &&
        !RegExp(r'\b(email|phone|mobile)\b').hasMatch(
          field['column'].toString().toLowerCase().replaceAll('_', ' '),
        ))
      continue;
    final count = field['unique'];
    final full = field['missing'] == 0;
    if (full && count > 1) complete.add(i);
    options.add({
      'label': field['column'],
      'kind': 'single_column',
      'missing_rows': field['missing'],
      'unique_values': count,
      'recommended': full && count == rows.length,
    });
  }
  if (options.any((o) => o['recommended'] == true)) return options;
  var pairs = 0;
  String value(List row, int i) => row[i].toString().trim().toLowerCase();
  for (var a = 0; a < complete.length; a++) {
    for (var b = a + 1; b < complete.length; b++) {
      final i = complete[a], j = complete[b];
      if (schema[i]['unique'] * schema[j]['unique'] < rows.length) continue;
      final seen = <(String, String)>{};
      if (rows.every((row) => seen.add((value(row, i), value(row, j))))) {
        options.add({
          'label': [schema[i]['column'], schema[j]['column']].join(' + '),
          'kind': 'composite',
          'recommended': true,
        });
        if (++pairs == 2) return options;
      }
    }
  }
  return options;
}
