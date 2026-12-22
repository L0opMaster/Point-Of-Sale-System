import 'package:sqflite/sqflite.dart';

/// Web stub for SQLite factory resolution — offline SQLite is unsupported on Flutter Web.
DatabaseFactory createInMemoryDatabaseFactory() {
  throw UnsupportedError('Offline SQLite database is not supported on Flutter Web');
}

DatabaseFactory resolvePlatformDatabaseFactory({required final bool isWidgetTest}) {
  throw UnsupportedError('Offline SQLite database is not supported on Flutter Web');
}
