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
      print(brief);
      expect(brief, contains('Likely key: Transaction ID'));
      expect(brief, contains('Transaction ID + Customer ID'));
      expect(brief.split('\n').length, 2);
      expect(isSimpleKeyQuestion('show me primary key'), isTrue);
      expect(isSimpleKeyQuestion('show primary key conflicts'), isFalse);
      schema.first['unique'] = 100000;
      rows[1][0] = 1;
      expect(answer(), 'Primary key candidates: Transaction ID.');
      schema.first['missing'] = 1;
      expect(answer(), contains('No complete'));
    },
  );
}
