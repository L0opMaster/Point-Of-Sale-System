import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

bool _ffiInitialized = false;

void _ensureFfiInit() {
  if (!_ffiInitialized) {
    sqfliteFfiInit();
    _ffiInitialized = true;
  }
}

DatabaseFactory createInMemoryDatabaseFactory() {
  _ensureFfiInit();
  return databaseFactoryFfiNoIsolate;
}

DatabaseFactory resolvePlatformDatabaseFactory({required final bool isWidgetTest}) {
  if (isWidgetTest) {
    _ensureFfiInit();
    return databaseFactoryFfiNoIsolate;
  }
  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    _ensureFfiInit();
    return databaseFactoryFfi;
  }
  return databaseFactory;
}
