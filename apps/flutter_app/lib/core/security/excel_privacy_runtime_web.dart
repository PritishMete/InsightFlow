import 'dart:js_interop';

@JS('insightflowSecureExcelPrivacyReady')
external JSBoolean _privacyReady(JSString backendOrigin);

bool excelPrivacyRuntimeReady(String backendOrigin) {
  try {
    return _privacyReady(backendOrigin.toJS).toDart;
  } catch (_) {
    return false;
  }
}
