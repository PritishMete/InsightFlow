import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../lib/core/auth/supabase_auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'password sign-in uses the password grant and handles rejection',
    () async {
      SharedPreferences.setMockInitialValues({});
      var calls = 0;
      await Supabase.initialize(
        url: 'https://test.invalid',
        publishableKey: 'fixture',
        authOptions: const FlutterAuthClientOptions(
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUri: false,
        ),
        httpClient: MockClient((r) async {
          expect(r.url.host, 'test.invalid');
          expect(r.url.queryParameters['grant_type'], 'password');
          expect(r.method, 'POST');
          final body = jsonDecode(r.body);
          expect(body['email'], 'fixture@example.invalid');
          expect(body['password'], 'fixture-only');
          calls++;
          if (calls == 1)
            return http.Response(
              '{"error":"invalid_grant","error_description":"Invalid login credentials"}',
              400,
            );
          return http.Response(
            jsonEncode({
              'access_token': 'fixture-access',
              'refresh_token': 'fixture-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'fake-id',
                'aud': 'authenticated',
                'email': 'fixture@example.invalid',
                'created_at': '2026-01-01T00:00:00Z',
                'email_confirmed_at': '2026-01-01T00:00:00Z',
                'app_metadata': {},
                'user_metadata': {},
              },
            }),
            200,
          );
        }),
      );
      addTearDown(() => Supabase.instance.dispose());
      Future<AuthResponse> attempt() =>
          InsightFlowSupabaseAuthService.signInWithPassword(
            email: 'fixture@example.invalid',
            password: 'fixture-only',
          );
      await expectLater(attempt(), throwsA(isA<AuthException>()));
      expect(InsightFlowSupabaseAuthService.currentSession, isNull);
      expect((await attempt()).user?.id, 'fake-id');
      expect(InsightFlowSupabaseAuthService.currentUser?.emailVerified, isTrue);
      expect(calls, 2);
    },
  );
}
