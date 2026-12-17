import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Submits [data] to the Windows spooler as one RAW document.
///
/// Windows only. Throws [StateError] with the Win32 error code when any step
/// of the spool sequence fails (printer name not found, access denied, ...).
Future<void> spoolRawToWindowsPrinter(
    String printerName, Uint8List data, String docName) async {
  if (!Platform.isWindows) {
    throw UnsupportedError('Raw Windows printing is only available on Windows');
  }

  final namePtr = printerName.toNativeUtf16();
  final docNamePtr = docName.toNativeUtf16();
  final dataTypePtr = 'RAW'.toNativeUtf16();
  final handle = calloc<IntPtr>();
  final docInfo = calloc<DOC_INFO_1>();
  final buffer = calloc<Uint8>(data.length);
  final written = calloc<Uint32>();
  var opened = false;
  var docStarted = false;
  var pageStarted = false;

  StateError fail(String step) =>
      StateError('Windows printer "$printerName": $step failed '
          '(error ${GetLastError()})');

  try {
    if (OpenPrinter(namePtr, handle, nullptr) == 0) throw fail('OpenPrinter');
    opened = true;

    docInfo.ref
      ..pDocName = docNamePtr
      ..pOutputFile = nullptr
      ..pDatatype = dataTypePtr;
    if (StartDocPrinter(handle.value, 1, docInfo) == 0) {
      throw fail('StartDocPrinter');
    }
    docStarted = true;
    if (StartPagePrinter(handle.value) == 0) throw fail('StartPagePrinter');
    pageStarted = true;

    buffer.asTypedList(data.length).setAll(0, data);
    if (WritePrinter(handle.value, buffer, data.length, written) == 0 ||
        written.value != data.length) {
      throw fail('WritePrinter');
    }
  } finally {
    if (pageStarted) EndPagePrinter(handle.value);
    if (docStarted) EndDocPrinter(handle.value);
    if (opened) ClosePrinter(handle.value);
    calloc.free(namePtr);
    calloc.free(docNamePtr);
    calloc.free(dataTypePtr);
    calloc.free(handle);
    calloc.free(docInfo);
    calloc.free(buffer);
    calloc.free(written);
  }
}
