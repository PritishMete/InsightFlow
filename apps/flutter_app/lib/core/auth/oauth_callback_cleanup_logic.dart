const oauthCallbackKeys = <String>{
  'code',
  'state',
  'error',
  'error_code',
  'error_description',
  'error_uri',
};

// Supabase can put errors after #. Keep routes and unrelated values intact.
String _withoutCallbackError(String fragment) {
  if (fragment.isEmpty || fragment.startsWith('/')) return fragment;
  final fields = fragment.split('&');
  try {
    String key(String field) => Uri.decodeQueryComponent(field.split('=').first);
    if (!fields.map(key).any((name) => name == 'error' || name == 'error_code')) {
      return fragment;
    }
    return fields.where((field) => !oauthCallbackKeys.contains(key(field))).join('&');
  } on FormatException {
    return fragment;
  }
}

/// Applies callback cleanup and invokes [replaceState] only when an OAuth
/// callback parameter was present. This is platform-neutral so it can be
/// behaviorally tested without a browser.
bool cleanOAuthCallbackUrlFromUri(
  Uri current,
  void Function(String relativeUrl) replaceState,
) {
  final retained = <String, List<String>>{};
  for (final entry in current.queryParametersAll.entries) {
    if (!oauthCallbackKeys.contains(entry.key)) {
      retained[entry.key] = List<String>.from(entry.value);
    }
  }
  final fragment = _withoutCallbackError(current.fragment);
  if (retained.length == current.queryParametersAll.length &&
      fragment == current.fragment) {
    return false;
  }

  final cleaned = current.replace(queryParameters: retained);
  final relativeUrl =
      '${cleaned.path}${cleaned.query.isEmpty ? '' : '?${cleaned.query}'}'
      '${fragment.isNotEmpty ? '#$fragment' : ''}';
  replaceState(relativeUrl);
  return true;
}

/// Supabase also sends access_denied for an expired email link. The specific
/// code must win over that generic error, in either the query or fragment.
String? insightFlowRedirectError(Uri uri) {
  final query = uri.queryParameters;
  final fragment = uri.fragment.trim();
  Map<String, String> hash = const {};
  if (fragment.isNotEmpty) {
    try {
      hash = Uri.splitQueryString(
        fragment.startsWith('#') ? fragment.substring(1) : fragment,
      );
    } on FormatException {
      // An unrelated fragment must not hide a valid query error.
    }
  }
  final errors = <String>{
    for (final params in [query, hash])
      for (final key in ['error_code', 'error'])
        if ((params[key] ?? '').isNotEmpty) params[key]!.toLowerCase(),
  };
  if (errors.isEmpty) return null;
  if (errors.contains('otp_expired')) {
    return 'This email link has expired or was already used. '
        'To sign in, enter your email and select Send magic link. '
        'Open the newest email in this browser.';
  }
  if (errors.contains('user_cancelled') || errors.contains('user_canceled')) {
    return 'Google sign-in was cancelled. You can try again or use email and password.';
  }
  if (errors.contains('access_denied')) {
    return 'Sign-in was cancelled or denied. Please try again.';
  }
  return 'Sign-in could not be completed. Please try again or use email and password.';
}
