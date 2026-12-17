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
}
