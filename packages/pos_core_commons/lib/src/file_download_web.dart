import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// Triggers a browser download of [bytes] named [filename] via a temporary
/// object URL and anchor click (zero external web packages needed).
Future<bool> downloadFileOnWeb(
  String filename,
  Uint8List bytes, {
  String mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
}) async {
  final options = JSObject()..['type'] = mimeType.toJS;
  final blobCtor = globalContext['Blob'] as JSFunction;
  final blob = blobCtor.callAsConstructor<JSObject>(
    <JSAny>[bytes.toJS].toJS,
    options,
  );

  final urlApi = globalContext['URL'] as JSObject;
  final objectUrl =
      urlApi.callMethod<JSString>('createObjectURL'.toJS, blob);

  final document = globalContext['document'] as JSObject;
  final anchor = document.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
  anchor['href'] = objectUrl;
  anchor['download'] = filename.toJS;
  anchor.callMethod<JSAny?>('click'.toJS);

  urlApi.callMethod<JSAny?>('revokeObjectURL'.toJS, objectUrl);
  return true;
}
