import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liquid_glass_widgets/core/auth/powerbi_pairing.dart';

void main() {
  test(
    'capabilities are independent, code stays local and failed claims fail closed',
    () async {
      late Map created;
      int claims = 0;
      final service = PowerBiPairing(
        MockClient((request) async {
          expect(request.url.query, isEmpty);
          final body = jsonDecode(request.body) as Map;
          switch (request.url.pathSegments.last) {
            case 'create':
              created = body;
              expect(created['completion_capability'], hasLength(43));
              expect(
                created['claim_capability'],
                isNot(created['completion_capability']),
              );
              return http.Response('', 201);
            case 'complete':
              expect(body['transaction_id'], created['transaction_id']);
              expect(
                body['completion_capability'],
                created['completion_capability'],
              );
              expect(body.containsKey('claim_capability'), false);
              return http.Response('', 204);
            case 'claim':
              expect(body, {
                'transaction_id': created['transaction_id'],
                'claim_capability': created['claim_capability'],
              });
              return ++claims == 1
                  ? http.Response('{"refresh_token":"rotated"}', 200)
                  : http.Response('', 404);
            default:
              throw StateError('unexpected route');
          }
        }),
        'https://example.org',
      );
      final code = await service.issue('access', 'refresh');
      expect(code, hasLength(22));
      expect(created.values, isNot(contains(code)));
      await expectLater(service.redeem('bad'), throwsFormatException);
      expect(await service.redeem(code), 'rotated');
      await expectLater(service.redeem(code), throwsStateError);
    },
  );
}
