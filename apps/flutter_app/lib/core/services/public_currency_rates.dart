import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/backend_origin.dart';
import 'currency_registry.dart';

// Deliberately accepts no arguments. The existing endpoint returns a single
// quote, so fetch the same public list for every cross-currency conversion.
Map<String, double>? _cached;
DateTime? _expires;
Future<Map<String, double>>? _pending;

Future<Map<String, double>> publicCurrencyRates() async {
  if (_cached != null && DateTime.now().isBefore(_expires!)) return _cached!;
  return _pending ??= _load().whenComplete(() => _pending = null);
}

Future<Map<String, double>> _load() async {
  final rates = {'USD': 1.0};
  final client = http.Client();
  try {
    await Future.wait(
      kCurrencyTargetRegistry.keys.where((c) => c != 'USD').map((code) async {
        try {
          final uri = Uri.parse(
            '$insightFlowBackendOrigin/currency/rates?base=USD&target=$code',
          );
          final response = await client
              .get(uri)
              .timeout(const Duration(seconds: 15));
          if (response.statusCode != 200) return;
          final body = jsonDecode(response.body);
          if (body is! Map || body['base'] != 'USD' || body['target'] != code)
            return;
          final rate = body['rate'];
          if (rate is num && rate.isFinite && rate > 0)
            rates[code] = rate.toDouble();
        } catch (_) {
          // An unavailable quote must never be replaced by a guessed rate.
        }
      }),
    );
  } finally {
    client.close();
  }
  final result = Map<String, double>.unmodifiable(rates);
  if (rates.length == kCurrencyTargetRegistry.length) {
    _cached = result;
    _expires = DateTime.now().add(const Duration(hours: 1));
  }
  return result;
}
