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

  test('Retail composite lookup rejects a corrupted pair', () {
    final rows = <List>[
      ['Region', 'Tier', 'Class'],
      for (int i = 0; i < 300; i++) [i % 2, i % 3, 'C${i % 2}${i % 3}'],
      [0, 0, ''],
      [1, 1, ''],
    ];
    rows[1][2] = 'corrupt';
    final choice = learnFills(rows).single;
    expect(choice.predict(rows.last), 'C11');
    expect(choice.predict(rows[301]), isNull);
  });
  for (final spec in [
    ('Airbnb', 'Nights', 'Rate', 'Booking cost', 0),
    ('HR', 'Base', 'Bonus', 'Compensation', 1),
    ('Banking', 'Opening', 'Withdrawal', 'Balance', 2),
    ('Inventory', 'Stock', 'Pack size', 'Packs', 3),
  ]) {
    test('Synthetic ${spec.$1} formula', () {
      num calc(num x, num y) => [x * y, x + y, x - y, x / y][spec.$5];
      final rows = <List>[
        [spec.$2, spec.$3, spec.$4],
        for (int i = 1; i <= 300; i++) [i, 2 + i % 7, calc(i, 2 + i % 7)],
        [14, 7, ''],
      ];
      expect(learnFills(rows).single.predict(rows.last), calc(14, 7));
    });
  }
  test('Healthcare synthetic threshold on continuous values', () {
    final rows = <List>[
      ['Score', 'Band'],
      for (int i = 0; i < 300; i++) [i, i < 150 ? 'Low' : 'High'],
      [230, ''],
    ];
    expect(learnFills(rows).single.predict(rows.last), 'High');
  });

  test('customer history uses repeated transactions beyond short sample', () {
    final rows = <List>[
      ['Customer ID', 'Plan'],
      for (int i = 0; i < 12000; i++)
        ['C' + (i % 1501).toString(), (i % 1501).isEven ? 'Gold' : 'Silver'],
      ['C6', ''],
      ['C9999', ''],
    ];
    final pick = learnFills(rows).single;
    expect(pick.selected, contains('Customer history'));
    expect(pick.predict(rows[12001]), 'Gold');
    expect(pick.predict(rows.last), isNull);
  });
  test('unreliable history does not guess', () {
    final rows = <List>[
      ['Customer ID', 'Age'],
      for (int i = 0; i < 2500; i++) ['C' + (i % 101).toString(), 18 + i % 53],
      ['C2', ''],
    ];
    final pick = learnFills(rows).single;
    expect(pick.selected, 'Leave blank');
    expect(pick.reason, contains('history'));
  });
  test(
    'joint evidence can validate a classifier without guessing on weak rows',
    () {
      final rows = <List>[
        ['A', 'B', 'C', 'Outcome'],
        for (int i = 0; i < 3000; i++)
          [
            for (int j = 0; j < 3; j++) (i % 2 + (i % 7 == j ? 1 : 0)) % 2,
            i.isEven ? 'Left' : 'Right',
          ],
        [1, 1, 1, ''],
        [1, 1, 0, ''],
      ];
      final pick = learnFills(rows).single;
      expect(pick.selected, 'Local classifier');
      expect(pick.predict(rows[3001]), 'Right');
      expect(pick.predict(rows.last), isNull);
    },
  );
}
