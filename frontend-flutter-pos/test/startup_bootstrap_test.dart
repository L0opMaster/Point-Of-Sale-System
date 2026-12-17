import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/startup/startup_bootstrap.dart';

// A settings file damaged by a power cut (full of NUL bytes) must not stop the app: it is moved aside and the app starts with empty settings.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('kaknnea_startup_'));
  tearDown(() => dir.deleteSync(recursive: true));

  File prefs() => File('${dir.path}${Platform.pathSeparator}shared_preferences.json');

  test('a file full of empty bytes is renamed, kept, and the original name is free', () async {
    prefs().writeAsBytesSync(List<int>.filled(64, 0));
    final moved = await StartupBootstrap.quarantineDamagedPreferences(dir);
    expect(moved, isNotNull);
    expect(prefs().existsSync(), isFalse);
    expect(moved!.existsSync(), isTrue);
    expect(moved.path, contains('shared_preferences.corrupt-'));
    expect(moved.readAsBytesSync().length, 64, reason: 'kept, never deleted');
  });

  test('a good file is left alone', () async {
    prefs().writeAsStringSync('{"flutter.language":"en"}');
    expect(await StartupBootstrap.quarantineDamagedPreferences(dir), isNull);
    expect(prefs().readAsStringSync(), '{"flutter.language":"en"}');
  });

  test('no file is fine', () async {
    expect(await StartupBootstrap.quarantineDamagedPreferences(dir), isNull);
  });

  test('JSON that is not an object is damaged too', () async {
    prefs().writeAsStringSync('[1,2]');
    expect(await StartupBootstrap.quarantineDamagedPreferences(dir), isNotNull);
  });

  test('the log is written to the file, with errors and stack traces', () async {
    final log = StartupLog(File('${dir.path}${Platform.pathSeparator}startup_log.txt'));
    log.step('hello');
    log.error('boom', StateError('x'), StackTrace.current);
    final text = File('${dir.path}${Platform.pathSeparator}startup_log.txt').readAsStringSync();
    expect(text, contains('startup: hello'));
    expect(text, contains('ERROR boom'));
    expect(text, contains('Bad state: x'));
    expect(text, contains('#0'));
  });

  test('a step that never finishes times out instead of hanging', () async {
    final log = StartupLog(null);
    final r = await StartupBootstrap.step<int>(log, 'slow', () => Completer<int>().future, timeout: const Duration(milliseconds: 50), fallback: 7);
    expect(r, 7);
  });
}
