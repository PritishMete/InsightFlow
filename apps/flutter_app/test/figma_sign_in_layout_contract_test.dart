import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sign-in and account creation use the Liquid Glass auth surface', () {
    final signIn = File('lib/features/auth/sign_in_screen.dart').readAsStringSync();
    final signUp = File('lib/features/auth/sign_up_screen.dart').readAsStringSync();
    final glass = File('lib/features/auth/auth_glass_widgets.dart').readAsStringSync();

    expect(signIn, contains("AuthGlassScaffold(title: 'Sign in'"));
    expect(signIn, contains("AuthGlassScaffold(title: 'Create account'"));
    expect(signUp, contains('return AuthGlassScaffold('));
    expect(glass, contains('LiquidGlassScope('));
    expect(glass, contains('GlassBackgroundSource('));
    expect(glass, contains('InsightFlowDialogSurface('));
  });

  test('authentication handlers and controls remain wired', () {
    final signIn = File('lib/features/auth/sign_in_screen.dart').readAsStringSync();
    final signUp = File('lib/features/auth/sign_up_screen.dart').readAsStringSync();
    expect(signIn, contains('InsightFlowSupabaseAuthService.signInWithPassword('));
    expect(signUp, contains('InsightFlowSupabaseAuthService.signUp('));
    expect(signIn, contains("'Forgot your password?'"));
    expect(signIn, contains('value: _rememberDevice'));
    expect(signUp, contains('FigmaAuthPasswordField('));
  });
  test('auth field labels are pure white while hints remain muted', () {
    final shared = File('lib/features/auth/figma_auth_widgets.dart').readAsStringSync();
    final signIn = File('lib/features/auth/sign_in_screen.dart').readAsStringSync();
    expect(shared, contains('static const fieldLabel = Color(0xFFFFFFFF);'));
    expect(shared, contains('child: Text(text.toUpperCase(), style: const TextStyle(\n      color: FigmaAuthColors.fieldLabel,'));
    expect(signIn, contains('label,\n              style: const TextStyle(\n                color: FigmaAuthColors.fieldLabel,'));
    expect(shared, contains('hintStyle: const TextStyle(color: FigmaAuthColors.muted, fontSize: 14)'));
  });

  test('desktop sign-in controls keep the Figma component dimensions', () {
    final source =
        File('lib/features/auth/sign_in_screen.dart').readAsStringSync();

    expect(source, contains('height: 80'));
    expect(source, contains('borderRadius: BorderRadius.circular(16)'));
    expect(source, contains('height: 48'));
    expect(source, contains("label: 'Continue with Google'"));
    expect(source, contains("label: 'Sign in →'"));
    expect(source, contains('Checkbox('));
    expect(source, contains('value: _rememberDevice'));
    expect(source, contains('onChanged: disabled'));
    expect(source, contains("'Keep me signed in'"));
    expect(source, contains("'Forgot your password?'"));
    expect(source, contains('fontSize: 15'));
    expect(source, contains('WrapAlignment.spaceBetween'));
    expect(source, contains('hintStyle: const TextStyle(\n                  color: Color(0xFFA6B0C3),'));
    expect(source, isNot(contains("'☑ Keep me signed in'")));
  });
}
