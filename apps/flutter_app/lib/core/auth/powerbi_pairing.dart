import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

const powerBiUrl = 'https://insightflow-3e8.pages.dev/?powerbi=connect';

String _random(int length) {
  final rng = Random.secure();
  return base64Url
      .encode(List.generate(length, (_) => rng.nextInt(256)))
      .replaceAll('=', '');
}

// A browser-generated 128-bit secret. Only the derived capability goes to
// the handoff service. The transaction ID alone cannot authorize a claim.
Map<String, String> _claim(String code) {
  if (code.length != 22 || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(code)) {
    throw const FormatException('Invalid pairing code');
  }
  String hash(String purpose) =>
      sha256.convert(utf8.encode('powerbi-v1-$purpose-$code')).toString();
  final id = hash('id');
  return {
    'transaction_id':
        '${id.substring(0, 8)}-${id.substring(8, 12)}-4${id.substring(13, 16)}-8${id.substring(17, 20)}-${id.substring(20, 32)}',
    'claim_capability': hash('claim'),
  };
}

class PowerBiPairing {
  PowerBiPairing(this.client, this.origin);
  final http.Client client;
  final String origin;

  Future<http.Response> _send(
    String action,
    Map<String, String> body,
    int expected,
  ) async {
    final request =
        http.Request('POST', Uri.parse('$origin/v1/excel-auth/handoff/$action'))
          ..followRedirects = false
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode(body);
    final response = await http.Response.fromStream(await client.send(request));
    if (response.statusCode != expected) {
      throw StateError('Pairing unavailable');
    }
    return response;
  }

  Future<String> issue(String access, String refresh) async {
    final code = _random(16);
    final claim = _claim(code);
    final completion = _random(32);
    await _send('create', {
      ...claim,
      'completion_capability': completion,
    }, 201).timeout(const Duration(seconds: 15));
    await _send('complete', {
      'transaction_id': claim['transaction_id']!,
      'completion_capability': completion,
      'access_token': access,
      'refresh_token': refresh,
    }, 204).timeout(const Duration(seconds: 25));
    return code;
  }

  Future<String> redeem(String code) async {
    final response = await _send(
      'claim',
      _claim(code.trim()),
      200,
    ).timeout(const Duration(seconds: 15));
    final token = jsonDecode(response.body)['refresh_token'];
    if (token is! String || token.isEmpty) {
      throw StateError('Pairing unavailable');
    }
    return token;
  }
}
