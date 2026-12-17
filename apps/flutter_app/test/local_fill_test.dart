import 'package:flutter_test/flutter_test.dart';
import '../lib/features/neural_chat/local_fill.dart';

void main() {
  test(
    'learns on known rows, preserves observed cells and supports opting out',
    () {
      final rows = <List>[
        ['ID', 'Team', 'Salary', 'Shift'],
        for (int i = 0; i < 60; i++)
          [
            i,
            i.isEven ? 'A' : 'B',
            i.isEven ? 100 : 400,
            i.isEven ? 'Day' : 'Night',
          ],
        ['', 'B', '', ''],
      ];
      final choices = learnFills(rows);
      expect(choices.first.methods.length, 1);
      expect(choices[1].selected, 'Median by Team');
      expect(choices[1].predict(rows.last), 400);
      expect(choices[2].predict(rows.last), 'Night');
      expect(choices[1].predict(rows[1]), isNull);
      choices[1].selected = 'Leave blank';
      expect(choices[1].predict(rows.last), isNull);
      expect(rows.last, ['', 'B', '', '']);
    },
  );
  test('median, mean, mode, empty and unsafe columns', () {
    final choices = learnFills([
      ['Amount', 'Category', 'Phone Number', 'Empty', 'Notes'],
      [1, 'a', 123, '', '=1'],
      [1, 'b', 345, '', '=1'],
      [7, 'a', 345, '', '=1'],
      [null, 'a', '', '', ''],
      [2, '', 345, '', ''],
    ]);
    expect(choices.first.predict([null]), 1.5);
    expect(choices.first.methods.length, 4);
    expect(choices[1].predict([1, '']), 'a');
    expect(choices.skip(2).every((c) => c.methods.length == 1), true);
    expect(
      learnFills([
        ['A'],
        [1],
        [''],
      ]),
      isEmpty,
    );
  });

  test('repeated identifiers can predict, conflicting keys abstain', () {
    final rows = <List>[
      ['Product ID', 'Brand', 'Age'],
      for (int i = 0; i < 100; i++)
        [
          'P' + (i % 3).toString(),
          ['One', 'Two', 'Three'][i % 3],
          18 + i % 40,
        ],
      ['P0', '', ''],
      ['P1', '', ''],
      ['P9', '', ''],
    ];
    rows[98][1] = 'Conflict';
    final picks = learnFills(rows);
    expect(picks.first.selected, 'Lookup by Product ID');
    expect(picks.first.predict(rows[101]), 'One');
    expect(picks.first.predict(rows[102]), isNull);
    expect(picks.first.predict(rows.last), isNull);
    expect(picks.last.selected, 'Leave blank');
    expect(picks.last.methods.length, greaterThan(1));
  });
  test('learn discount formula and avoid invalid divisors', () {
    final rows = <List>[
      ['Total Amount', 'Price per Unit', 'Discount Percentage', 'Quantity'],
      for (int i = 0; i < 100; i++) [8 * (4 + i % 3), 10, 20, 4 + i % 3],
      [40, 10, 20, ''],
      [40, 0, 20, ''],
      [40, 10, 100, ''],
    ];
    final pick = learnFills(rows).single;
    expect(pick.predict(rows[101]), 5);
    expect(pick.predict(rows[102]), isNull);
    expect(pick.predict(rows.last), isNull);
  });
}
