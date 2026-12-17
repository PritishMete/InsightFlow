bool _blank(dynamic v) => v == null || v.toString().trim().isEmpty;
final _sensitive = RegExp(
  r'\b(id|ids|key|email|phone|mobile|date|time|dob|zip|postal|code|account|number|name|address|url|link|sku|ssn|password|identifier|serial|year)\b|[a-z]Id$|ID$',
  caseSensitive: false,
);

class FillChoice {
  final int index, count;
  final String name;
  final methods = <String, dynamic Function(List)>{'Leave blank': (_) => null};
  String selected = 'Leave blank';
  String reason = 'Review manually';
  FillChoice(this.index, this.name, this.count);
  dynamic predict(List row) =>
      _blank(row[index]) ? methods[selected]!(row) : null;
}

num _median(List<num> values) {
  values.sort();
  final m = values.length ~/ 2;
  return values.length.isOdd ? values[m] : values[m - 1] / 2 + values[m] / 2;
}

dynamic _mode(List values) {
  final counts = <dynamic, int>{};
  for (final v in values) {
    counts[v] = (counts[v] ?? 0) + 1;
  }
  final top = counts.values.reduce((a, b) => a > b ? a : b);
  final winners = counts.keys.where((v) => counts[v] == top);
  return winners.length == 1 ? winners.first : null;
}

// Learn only from known cells. Small groups and unseen categories abstain.
Map<dynamic, dynamic> _groups(List<List> rows, int x, int y, bool numeric) {
  final groups = <dynamic, List>{};
  for (final r in rows) {
    if (_blank(r[x])) continue;
    (groups[r[x]] ??= []).add(r[y]);
    if (groups.length > 100) return {};
  }
  return {
    for (final e in groups.entries)
      if (e.value.length >= 4)
        e.key: numeric ? _median(e.value.cast<num>()) : _mode(e.value),
  };
}

List<FillChoice> learnFills(List<List> matrix) {
  if (matrix.length < 2) return [];
  final headers = matrix.first;
  if (matrix.any((r) => r.length != headers.length)) return [];
  final data = matrix.skip(1).where((r) => r.any((v) => !_blank(v))).toList();
  final result = <FillChoice>[];
  for (int y = 0; y < headers.length; y++) {
    final missing = data.where((r) => _blank(r[y])).toList();
    if (missing.isEmpty) continue;
    final name = headers[y].toString();
    final c = FillChoice(y, name, missing.length);
    result.add(c);
    if (_sensitive.hasMatch(name.replaceAll('_', ' ')) || _blank(headers[y]))
      continue;
    final known = data.where((r) => !_blank(r[y])).toList();
    if (known.length < 3) continue;
    final values = known.map((r) => r[y]).toList();
    final numeric = values.every((v) => v is num && v.isFinite);
    if (numeric) {
      final nums = values.cast<num>();
      final mean = nums.fold<double>(0, (s, v) => s + v / nums.length);
      if (mean.isFinite) c.methods['Mean ($mean)'] = (_) => mean;
      final median = _median(nums);
      c.methods['Median ($median)'] = (_) => median;
      c.selected = c.methods.keys.last;
    } else if (!values.every(
          (v) => v is String && !RegExp(r'^\s*[=+@-]').hasMatch(v),
        ) ||
        values.toSet().length > 100 ||
        values.toSet().length > known.length / 2) {
      continue;
    }
    final mode = _mode(values);
    if (mode != null) {
      c.methods['Mode ($mode)'] = (_) => mode;
      if (!numeric) c.selected = c.methods.keys.last;
    }
    if (c.methods.length > 1) c.reason = 'Suggested: ' + c.selected;
    if (known.length < 30) continue;
    final train = <List>[], test = <List>[];
    for (int i = 0; i < known.length && i < 5000; i++) {
      (i % 5 == 0 ? test : train).add(known[i]);
    }
    final targets = train.map((r) => r[y]).toList();
    final baseline = numeric ? _median(targets.cast<num>()) : _mode(targets);
    double loss(dynamic a, dynamic b) => numeric
        ? ((a as num).toDouble() - (b as num)).abs()
        : a == b
        ? 0
        : 1;
    final base = test.fold<double>(0, (s, r) => s + loss(r[y], baseline));
    var best = base;
    int? winner;
    for (int x = 0; x < headers.length && x < 32; x++) {
      if (x == y ||
          _sensitive.hasMatch(headers[x].toString().replaceAll('_', ' ')))
        continue;
      final model = _groups(train, x, y, numeric);
      if (model.length < 2 ||
          missing.any((r) => model[r[x]] == null) ||
          test.any((r) => model[r[x]] == null))
        continue;
      final error = test.fold<double>(0, (s, r) => s + loss(r[y], model[r[x]]));
      if (error < best && error < base * .9) {
        best = error;
        winner = x;
      }
    }
    if (winner != null) {
      final x = winner;
      final model = _groups(known, x, y, numeric);
      if (missing.any((r) => model[r[x]] == null)) continue;
      c.selected =
          (numeric ? 'Median' : 'Mode') + ' by ' + headers[x].toString();
      c.methods[c.selected] = (r) => model[r[x]];
      c.reason =
          'Suggested: ' +
          c.selected +
          ' (' +
          test.length.toString() +
          ' validation rows)';
    }
  }
  return result;
}
