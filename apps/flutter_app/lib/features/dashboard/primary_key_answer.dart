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

String _name(Object? v) => v
    .toString()
    .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => m[1]! + ' ' + m[2]!)
    .toLowerCase()
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim();

bool _contact(String name) =>
    RegExp(r'\b(phone|telephone|tel|mobile|email|e mail)\b').hasMatch(name);
bool _identifier(String name) =>
    RegExp(
      r'\b(id|identifier|key|code)\b|^(transaction|order|employee|customer|invoice|record) (number|no)$',
    ).hasMatch(name) ||
    _contact(name);

String keyAnswer(Iterable<Map> options, int rows) {
  final choices = options
      .where((o) => o['recommended'] == true || o['review'] == true)
      .toList();
  if (choices.isEmpty)
    return 'No complete, unique key found. Consider adding a record_id.';
  final first = choices.first;
  final label = first['label'].toString();
  if (first['review'] == true)
    return 'Likely key: ' +
        label +
        '. Review ' +
        (first['missing_rows'] > 0 ? 'missing values' : 'duplicates') +
        ' first.';
  return (first['kind'] == 'composite'
          ? 'Composite key: '
          : 'Suggested key: ') +
      label +
      '.';
}

List<Map<String, dynamic>> optionsForRows(List<List<dynamic>> rows) {
  if (rows.length < 2) return [];
  final data = rows.skip(1).toList();
  final schema = <Map<String, dynamic>>[];
  for (var i = 0; i < rows.first.length; i++) {
    final name = rows.first[i].toString().trim();
    final values = <String>{};
    var missing = 0;
    if (_identifier(_name(name))) {
      for (final row in data) {
        final v = (row[i] ?? '').toString().trim().toLowerCase();
        if (v.isEmpty) {
          missing++;
        } else {
          values.add(v);
        }
      }
    }
    schema.add({'column': name, 'missing': missing, 'unique': values.length});
  }
  return scanKeyOptions(schema, data);
}

List<Map<String, dynamic>> scanKeyOptions(
  List<Map<String, dynamic>> schema,
  List<List<dynamic>> rows,
) {
  if (rows.isEmpty) return [];
  final names = schema.map((f) => _name(f['column'])).toList();
  final options = <Map<String, dynamic>>[];
  final rules = [
    ['employee id', 'date'],
    ['employee id', 'attendance date'],
    ['order id', 'line number'],
    ['order id', 'line no'],
    ['order id', 'line id'],
    ['student id', 'subject id', 'exam id'],
  ];
  final groups = rules.where((rule) => rule.every(names.contains)).toList();
  final grain = groups.expand((r) => r).toSet();
  int rank(String name) {
    if (['transaction id', 'record id', 'transaction number'].contains(name))
      return 0;
    if (_contact(name)) return 3;
    if (grain.contains(name)) return 2;
    return 1;
  }

  for (var i = 0; i < names.length; i++) {
    final name = names[i], field = schema[i];
    if (!_identifier(name) || names.indexOf(name) != names.lastIndexOf(name))
      continue;
    final count = field['unique'] as int;
    final exact = count == rows.length && field['missing'] == 0;
    final review =
        !exact &&
        count / rows.length >= 0.999 &&
        !grain.contains(name) &&
        !_contact(name);
    if (!exact && !review) continue;
    final conflicts = <int>{};
    if (review) {
      final first = <String, int>{};
      for (var r = 0; r < rows.length && conflicts.length < 6; r++) {
        final v = (rows[r][i] ?? '').toString().trim().toLowerCase();
        if (v.isEmpty) {
          conflicts.add(r + 2);
          continue;
        }
        final previous = first.putIfAbsent(v, () => r + 2);
        if (previous != r + 2) conflicts.addAll([previous, r + 2]);
      }
    }
    options.add({
      'conflicts': conflicts.take(6).toList(),
      'columns': [field['column']],
      'label': field['column'],
      'kind': 'single_column',
      'missing_rows': field['missing'],
      'unique_values': count,
      'recommended': exact,
      'review': review,
      'rank': rank(name),
    });
  }
  options.sort((a, b) {
    final rankOrder = (a['rank'] as int).compareTo(b['rank']);
    if (rankOrder != 0) return rankOrder;
    return (b['unique_values'] as int).compareTo(a['unique_values']);
  });
  // Keep verified alternatives behind the first recommendation.
  final ids = names.where(_identifier).toList();
  for (var i = 0; i < ids.length; i++) {
    for (var j = i + 1; j < ids.length; j++) {
      final a = schema[names.indexOf(ids[i])],
          b = schema[names.indexOf(ids[j])];
      if (a['missing'] != 0 ||
          b['missing'] != 0 ||
          a['unique'] * b['unique'] < rows.length)
        continue;
      if (!groups.any(
        (g) => g.length == 2 && g.contains(ids[i]) && g.contains(ids[j]),
      )) {
        groups.add([ids[i], ids[j]]);
      }
    }
  }
  for (final group in groups) {
    final indices = group.map(names.indexOf).toList();
    if (group.any((n) => names.indexOf(n) != names.lastIndexOf(n))) continue;
    final covered =
        indices.every(
          (i) => schema[i]['missing'] == 0 && _identifier(names[i]),
        ) &&
        indices.any(
          (i) =>
              schema[i]['missing'] == 0 && schema[i]['unique'] == rows.length,
        );
    final seen = <String>{};
    bool valid = true;
    if (!covered)
      for (final row in rows) {
        final parts = indices
            .map((i) => (row[i] ?? '').toString().trim().toLowerCase())
            .toList();
        if (parts.any((v) => v.isEmpty) ||
            !seen.add(parts.map((v) => v.length.toString() + ':' + v).join())) {
          valid = false;
          break;
        }
      }
    if (!valid) continue;
    final columns = indices.map((i) => schema[i]['column']).toList();

    if (options.any((o) => o['label'] == columns.join(' + '))) continue;
    options.add({
      'columns': columns,
      'label': columns.join(' + '),
      'kind': 'composite',
      'recommended': true,
    });
  }
  return options;
}
