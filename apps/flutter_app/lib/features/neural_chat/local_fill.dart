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

// Fit only repeated keys. A conflict anywhere in the known rows disqualifies
// that key, even if it was consistent in the training sample.
Map<dynamic, dynamic> _lookup(List<List> rows, int x, int y) {
  final counts = <dynamic, int>{};
  final values = <dynamic, dynamic>{};
  for (final r in rows) {
    final k = r[x];
    if (_blank(k)) continue;
    if (values.containsKey(k) && values[k] != r[y]) {
      values[k] = null;
    } else {
      values[k] = r[y];
    }
    counts[k] = (counts[k] ?? 0) + 1;
  }
  values.removeWhere((k, v) => v == null || counts[k]! < 4);
  return values;
}

bool _relationships(
  FillChoice c,
  List headers,
  List<List> train,
  List<List> test,
  List<List> known,
  List<List> missing,
) {
  final y = c.index;
  final names = headers
      .map((h) => h.toString().replaceAll('_', ' ').toLowerCase())
      .toList();
  final key = RegExp(r'\b(id|sku|code|key|name|identifier)\b');
  for (int x = 0; x < names.length; x++) {
    if (x == y || !key.hasMatch(names[x])) continue;
    final model = _lookup(train, x, y);
    if (model.length < 2 || model.values.toSet().length < 2) continue;
    final hits = test.where((r) => model[r[x]] == r[y]).length;
    final applicable = test.where((r) => model.containsKey(r[x])).length;
    if (applicable < test.length * .5 || hits < applicable * .98) continue;
    final full = _lookup(known, x, y);
    final covered = missing.where((r) => full.containsKey(r[x])).length;
    if (covered == 0) continue;
    c.selected = 'Lookup by ' + headers[x].toString();
    c.methods[c.selected] = (r) => full[r[x]];
    c.reason =
        'Verified ' +
        hits.toString() +
        '/' +
        applicable.toString() +
        ' validation rows. ' +
        covered.toString() +
        ' matched blanks.';
    return true;
  }
  if (!RegExp(r'\b(qty|quantity|units)\b').hasMatch(names[y]) ||
      !known.every((r) => r[y] is num && r[y] > 0 && r[y] % 1 == 0))
    return false;
  final amount = names.indexWhere(
    (n) => RegExp(
      r'^(total amount|amount|net sales|total|revenue|sales)$',
    ).hasMatch(n),
  );
  final price = names.indexWhere(
    (n) => RegExp(r'^(unit price|price per unit|price)$').hasMatch(n),
  );
  final discount = names.indexWhere((n) => n.contains('discount'));
  if (amount < 0 || price < 0 || amount == y || price == y) return false;
  int best = 0;
  for (final scale in [
    0,
    if (discount >= 0 && discount != y) ...[100, 1],
  ]) {
    int? estimate(List row) {
      final a = row[amount], p = row[price], d = scale == 0 ? 0 : row[discount];
      if (a is! num || p is! num || d is! num || a <= 0 || p <= 0 || d < 0)
        return null;
      final rate = scale == 0 ? 0 : d / scale;
      if (rate >= 1) return null;
      final q = a / (p * (1 - rate));
      if (!q.isFinite || q < .5 || q > 9007199254740991) return null;
      return q.round();
    }

    final hits = test.where((r) => estimate(r) == r[y]).length;
    if (hits <= best ||
        hits < test.length * .9 ||
        !missing.any((r) => estimate(r) != null))
      continue;
    best = hits;
    c.selected =
        'Total / unit price' +
        (scale == 0
            ? ''
            : scale == 100
            ? ' (discount %)'
            : ' (discount fraction)');
    c.methods[c.selected] = estimate;
    c.reason =
        'Rounded quantity. ' +
        hits.toString() +
        '/' +
        test.length.toString() +
        ' validation matches.';
  }
  return best > 0;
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
    if (_relationships(c, headers, train, test, known, missing)) continue;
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
    final fallback = c.selected;
    c.selected = 'Leave blank';
    c.reason = 'Low confidence. Review manually.';
    if (winner != null) {
      final x = winner;
      final model = _groups(known, x, y, numeric);
      if (missing.any((r) => model[r[x]] == null)) continue;
      final validation = _groups(train, x, y, numeric);
      final hits = test.where((r) => validation[r[x]] == r[y]).length;
      if (hits < test.length * .8) continue;
      c.selected =
          (numeric ? 'Median' : 'Mode') + ' by ' + headers[x].toString();
      c.methods[c.selected] = (r) => model[r[x]];
      c.reason =
          'Suggested: ' +
          c.selected +
          ' (' +
          test.length.toString() +
          ' validation rows)';
    } else if (fallback != 'Leave blank' && baseline != null) {
      final hits = test.where((r) => r[y] == baseline).length;
      if (hits >= test.length * .8 &&
          c.methods[fallback]!(missing.first) == baseline) {
        c.selected = fallback;
        c.reason =
            'Suggested: ' +
            fallback +
            ' (' +
            hits.toString() +
            '/' +
            test.length.toString() +
            ' validation matches)';
      }
    }
  }
  return result;
}
