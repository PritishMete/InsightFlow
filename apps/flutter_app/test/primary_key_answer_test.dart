import 'package:flutter/material.dart';
import '../lib/features/neural_chat/key_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/features/dashboard/primary_key_answer.dart';

void main() {
  test(
    'Retail scan shows a concise key answer and keeps details on request',
    () {
      final rows = List<List<dynamic>>.generate(
        100000,
        (i) => [i == 1 ? 0 : i, i % 7, i % 3],
      );
      final schema = <Map<String, dynamic>>[
        for (final name in ['Transaction ID', 'Customer ID', 'Product ID'])
          {
            'column': name,
            'role': 'identifier',
            'missing': 0,
            'unique': name == 'Transaction ID'
                ? 99999
                : name == 'Customer ID'
                ? 7
                : 3,
          },
      ];
      String answer() => scanKeyAnswer({
        'duplicate_key_options': scanKeyOptions(schema, rows),
        'dataset_overview': {'rows': rows.length},
      });
      final brief = answer();
      expect(scanKeyOptions(schema, rows).map((o) => o['label']), [
        'Transaction ID',
        'Transaction ID + Customer ID',
        'Transaction ID + Product ID',
      ]);
      expect(brief, contains('Likely key: Transaction ID'));
      expect(brief, isNot(contains(' + ')));
      expect(scanKeyOptions(schema, rows).first['conflicts'], [2, 3]);
      expect(brief.split('\n').length, 1);
      expect(isSimpleKeyQuestion('show me primary key'), isTrue);
      expect(isSimpleKeyQuestion('show primary key conflicts'), isFalse);
      schema.first['unique'] = 100000;
      rows[1][0] = 1;
      expect(answer(), 'Suggested key: Transaction ID.');
      schema.first['missing'] = 1;
      schema.first['unique'] = 99999;
      rows[1][0] = null;
      expect(answer(), contains('Review missing values'));
      expect(scanKeyOptions(schema, rows).first['recommended'], isFalse);
    },
  );

  test('single identifiers and contacts must be complete and unique', () {
    expect(
      optionsForRows([
        ['Phone Number'],
        ['012'],
        ['123'],
      ]).first['label'],
      'Phone Number',
    );
    expect(
      optionsForRows([
        ['email'],
        ['A@b'],
        ['a@b'],
      ]),
      isEmpty,
    );
    expect(
      optionsForRows([
        ['Phone'],
        [''],
        ['123'],
      ]),
      isEmpty,
    );
    expect(
      optionsForRows([
        ['Transaction ID', 'Customer ID'],
        ['a', '1'],
        ['b', '1'],
      ]).first['label'],
      'Transaction ID',
    );
  });
  test('keep singles and optional pairs together', () {
    expect(
      optionsForRows([
        ['Customer ID', 'Phone'],
        ['C1', '012'],
        ['C2', '013'],
      ]).map((o) => o['label']),
      ['Customer ID', 'Phone', 'Customer ID + Phone'],
    );
  });
  test('validate natural combinations against every row', () {
    for (final header in [
      ['Employee ID', 'Date'],
      ['Order ID', 'Line Number'],
      ['Student ID', 'Subject ID', 'Exam ID'],
    ]) {
      final rows = <List<dynamic>>[
        header,
        for (var i = 0; i < (1 << header.length); i++)
          [for (var j = 0; j < header.length; j++) (i >> j) & 1],
      ];
      expect(optionsForRows(rows).single['label'], header.join(' + '));
      rows.add(rows[1]);
      expect(optionsForRows(rows), isEmpty);
    }
  });

  testWidgets('chat picker opens and returns the chosen key', (tester) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 255,
            child: KeyPicker(
              choices: const [
                {'label': 'Transaction ID', 'review': true},
                {'label': 'Phone'},
              ],
              selectedKey: null,
              onSelect: (v) => selected = v,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Review Transaction ID'), findsWidgets);
    await tester.tap(find.text('Phone').last);
    await tester.pumpAndSettle();
    expect(selected, 'Phone');
  });
}
