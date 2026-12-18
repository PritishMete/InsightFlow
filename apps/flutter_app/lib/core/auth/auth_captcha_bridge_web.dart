import 'dart:convert';
import 'dart:js_interop';
import 'powerbi_mode.dart';
import 'auth_captcha.dart' show PowerBiChallengeFailure;

import 'captcha_timeout.dart';
import '../config/backend_origin.dart';

import '../services/diagnostic_telemetry_service.dart';

@JS('window.InsightFlowAuthCaptcha.requestOutcome')
external JSPromise<JSString> _requestOutcome(
  JSString siteKey, JSString action, JSFunction onDiagnostic, JSString verifierOrigin,
);

@JS('window.InsightFlowAuthCaptcha.preload')
external JSPromise<JSBoolean> _preload();

Future<void> preloadAuthCaptcha() async {
  try {
    await _preload().toDart;
  } catch (_) {
    // Loading ahead is optional. The explicit challenge remains fail closed.
  }
}

// Accept only known provider code families or fixed internal lifecycle codes.
String _safeCode(Object? value) {
  if (value is! String) return 'provider_unavailable';
  if (RegExp(r'^(110100|110110|110200|110600|110620|200100|200500|300\d{3}|400020|400070|600\d{3})$').hasMatch(value)) {
    return value;
  }
  const internalCodes = {
    'hc_network_error', 'hc_challenge_error', 'hc_challenge_closed',
    'hc_challenge_expired', 'hc_internal_error', 'hc_invalid_data', 'hc_rate_limited',
    'provider_unavailable', 'script_load_failed', 'render_failed',
    'dialog_unavailable', 'challenge_timeout', 'challenge_expired',
    'interactive_timeout', 'challenge_slow', 'unsupported_browser',
    'invalid_token', 'token_too_long', 'cancelled', 'bridge_failure',
  };
  return internalCodes.contains(value) ? value : 'provider_unavailable';
}

Future<String> requestAuthCaptcha(String siteKey, String action) async {
  final correlation = InsightFlowDiagnosticTelemetry.correlationId(powerBiReport ? 'pbi-captcha' : 'captcha');
  final timer = Stopwatch()..start();
  void report(String stage, String status, [String? code]) {
    try {
      InsightFlowDiagnosticTelemetry.record(
        category: 'captcha',
        status: status,
        stage: stage,
        component: 'hcaptcha',
        operation: action,
        code: code,
        correlation: correlation,
        metadata: {'duration_ms': timer.elapsedMilliseconds},
      );
    } catch (_) {
      // Diagnostics must never alter the security decision.
    }
  }

  report('captcha_challenge_started', 'started');
  final Object? outcome;
  try {
    final raw = await _requestOutcome(
      siteKey.toJS,
      action.toJS,
      ((JSString code) {
        report('captcha_provider_event', 'warning', _safeCode(code.toDart));
      }).toJS,
      (action == 'google_sign_in'
          ? insightFlowBackendOrigin
          : const String.fromEnvironment('INSIGHTFLOW_SUPABASE_URL')).toJS,
    ).toDart;
    outcome = jsonDecode(raw.toDart);
  } catch (_) {
    report('captcha_challenge_failed', 'failed', 'bridge_failure');
    throw StateError('CAPTCHA could not connect. Check your internet connection and try again.');
  }

  if (outcome is Map && outcome['token'] is String) {
    final token = outcome['token'] as String;
    if (token.isEmpty) {
      report('captcha_challenge_cancelled', 'cancelled', 'cancelled');
      return '';
    }
    // The provider callback bounds the raw proof. Google also adds a routing tag.
    final maxLength = 16384 +
        (action == 'google_sign_in' && token.startsWith('hcaptcha:')
            ? 'hcaptcha:'.length
            : 0);
    if (token.trim().isNotEmpty && token.length <= maxLength) {
      report('captcha_challenge_completed', 'success');
      return token;
    }
    report('captcha_challenge_failed', 'failed', 'invalid_token');
    throw StateError('CAPTCHA verification failed. Please try again.');
  }
  final code = _safeCode(outcome is Map ? outcome['error'] : null);
  // Only allowlisted codes, never raw provider payloads or the verification token.
  report('captcha_challenge_failed', 'failed', code);
  if (outcome is Map && outcome['lastProviderCode'] != null) {
    report('captcha_last_provider_error', 'failed', _safeCode(outcome['lastProviderCode']));
  }
  if (powerBiReport && action == 'password_sign_in' && code == 'hc_challenge_error') {
    throw const PowerBiChallengeFailure();
  }
  final String message = switch (code) {
    '110100' || '110110' || '110200' || '400020' || '400070' =>
      'CAPTCHA configuration is unavailable for this website. Please contact support.',
    '200100' =>
      'CAPTCHA could not verify your device clock. Check the date and time, then retry.',
    'hc_network_error' || 'hc_challenge_error' || 'hc_challenge_closed' ||
    'hc_challenge_expired' || 'hc_internal_error' || 'hc_invalid_data' || 'hc_rate_limited' ||
    '200500' || 'provider_unavailable' || 'script_load_failed' || 'render_failed' =>
      'CAPTCHA could not connect. Check your internet connection and try again.',
    '110600' || '110620' || 'challenge_timeout' || 'challenge_expired' ||
    'interactive_timeout' => throw CaptchaTimeout(
        code.startsWith('110') ? code : _safeCode(outcome is Map ? outcome['lastProviderCode'] : null),
      ),
    'invalid_token' || 'token_too_long' =>
      'CAPTCHA returned an invalid response. Please start a new verification.',
    'unsupported_browser' =>
      'CAPTCHA is not supported in this browser. Try an updated browser.',
    _ => 'CAPTCHA could not be completed. Please try again.',
  };
  throw StateError(message);
}
