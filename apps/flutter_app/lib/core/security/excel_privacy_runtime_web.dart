import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

@JS('insightflowSecureExcelPrivacyReady')
external JSBoolean _privacyReady(JSString backendOrigin);

bool excelPrivacyRuntimeReady(String backendOrigin) {
  try {
    return _privacyReady(backendOrigin.toJS).toDart;
  } catch (_) {
    return false;
  }
}

@JS('insightflowStartSyntheticPrivacyAudit')
external JSBoolean? _startSyntheticAudit();

@JS('insightflowFinishSyntheticPrivacyAudit')
external JSString _finishSyntheticAudit(JSBoolean completed);

Future<bool> startExcelSyntheticPrivacyAudit() async {
  try {
    return _startSyntheticAudit()?.toDart ?? false;
  } on Object {
    final loaded = Completer<void>();
    final script = web.HTMLScriptElement()..src = 'excel_privacy_audit.js';
    script.addEventListener(
      'load',
      ((web.Event _) {
        if (!loaded.isCompleted) loaded.complete();
      }).toJS,
    );
    script.addEventListener(
      'error',
      ((web.Event _) {
        if (!loaded.isCompleted)
          loaded.completeError(StateError('Audit unavailable.'));
      }).toJS,
    );
    web.document.head!.append(script);
    try {
      await loaded.future.timeout(const Duration(seconds: 10));
      return _startSyntheticAudit()?.toDart ?? false;
    } on Object {
      return false;
    }
  }
}

String finishExcelSyntheticPrivacyAudit(bool completed) {
  try {
    return _finishSyntheticAudit(completed.toJS).toDart;
  } on Object {
    return '{"result":"unverified","requests":[]}';
  }
}
