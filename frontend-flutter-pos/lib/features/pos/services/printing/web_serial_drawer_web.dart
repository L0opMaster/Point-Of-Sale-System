import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

bool isWebSerialSupported() {
  try {
    final JSAny? navAny = globalContext.getProperty('navigator'.toJS);
    if (navAny == null || navAny.isUndefinedOrNull) return false;
    final JSAny? serialAny = (navAny as JSObject).getProperty('serial'.toJS);
    return serialAny != null && !serialAny.isUndefinedOrNull;
  } catch (_) {
    return false;
  }
}

JSObject? _serialObject() {
  if (!isWebSerialSupported()) return null;
  final JSObject nav = globalContext.getProperty<JSObject>('navigator'.toJS);
  return nav.getProperty<JSObject>('serial'.toJS);
}

Future<bool> requestWebSerialPort() async {
  final JSObject? serial = _serialObject();
  if (serial == null) return false;
  try {
    final JSPromise<JSAny?> promise =
        serial.callMethodVarArgs<JSPromise<JSAny?>>('requestPort'.toJS);
    final JSAny? port = await promise.toDart;
    return port != null && !port.isUndefinedOrNull;
  } catch (_) {
    return false;
  }
}

Future<bool> trySendWebSerialBytes(final List<int> bytes) async {
  final JSObject? serial = _serialObject();
  if (serial == null) return false;
  try {
    final JSPromise<JSArray<JSAny?>> portsPromise =
        serial.callMethodVarArgs<JSPromise<JSArray<JSAny?>>>('getPorts'.toJS);
    final List<JSAny?> ports = (await portsPromise.toDart).toDart;
    if (ports.isEmpty) return false;
    final JSObject port = ports.first as JSObject;

    final JSObject options = JSObject()..setProperty('baudRate'.toJS, 9600.toJS);
    bool openedHere = false;
    try {
      await port
          .callMethodVarArgs<JSPromise<JSAny?>>('open'.toJS, <JSAny?>[options])
          .toDart;
      openedHere = true;
    } catch (_) {
      // Port may already be open in writable state.
    }

    final JSAny? writableAny = port.getProperty('writable'.toJS);
    if (writableAny == null || writableAny.isUndefinedOrNull) return false;
    final JSObject writable = writableAny as JSObject;
    final JSObject writer = writable.callMethodVarArgs<JSObject>('getWriter'.toJS);
    try {
      final JSUint8Array payload = Uint8List.fromList(bytes).toJS;
      await writer
          .callMethodVarArgs<JSPromise<JSAny?>>('write'.toJS, <JSAny?>[payload])
          .toDart;
      return true;
    } finally {
      try {
        writer.callMethodVarArgs<JSAny?>('releaseLock'.toJS);
      } catch (_) {}
      if (openedHere) {
        try {
          await port.callMethodVarArgs<JSPromise<JSAny?>>('close'.toJS).toDart;
        } catch (_) {}
      }
    }
  } catch (_) {
    return false;
  }
}
