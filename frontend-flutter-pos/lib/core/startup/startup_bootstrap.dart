import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Writes every startup step (and every error with its stack trace) to `startup_log.txt` next to the exe, so a PC where no window
/// appears can be diagnosed. It never throws: if the exe folder cannot be written (Program Files) it falls back to the temp folder.
class StartupLog {
  StartupLog(this.file);

  final File? file;

  static StartupLog openNextToExe() {
    if (kIsWeb) return StartupLog(null);
    for (final dir in <String?>[_exeDir(), Directory.systemTemp.path]) {
      if (dir == null) continue;
      try {
        final f = File('$dir${Platform.pathSeparator}startup_log.txt');
        f.writeAsStringSync('', mode: FileMode.append, flush: true);
        return StartupLog(f);
      } catch (_) {
        // try the next place
      }
    }
    return StartupLog(null);
  }

  static String? _exeDir() {
    try {
      return File(Platform.resolvedExecutable).parent.path;
    } catch (_) {
      return null;
    }
  }

  void _write(String line) {
    final stamp = DateTime.now().toIso8601String().replaceFirst('T', ' ');
    final text = '[$stamp] $line\n';
    debugPrint(text.trimRight());
    try {
      file?.writeAsStringSync(text, mode: FileMode.append, flush: true);
    } catch (_) {
      // the log must never be the thing that stops the app
    }
  }

  void info(String message) => _write(message);
  void step(String message) => _write('startup: $message');
  void error(String what, Object error, StackTrace? stack) => _write('ERROR $what: $error\n$stack');
}

/// Everything that runs before the first frame, made safe: each step has a time limit and a fallback, a damaged settings file is moved
/// aside, and a failure still opens a window (with the message) instead of leaving a background process.
class StartupBootstrap {
  const StartupBootstrap._();

  static const preferencesFileName = 'shared_preferences.json';

  /// Runs [action] with a time limit. On an error or a time-out it logs it and returns [fallback]; it never throws and never hangs.
  static Future<T?> step<T>(StartupLog log, String name, Future<T> Function() action,
      {Duration timeout = const Duration(seconds: 8), T? fallback}) async {
    log.step('$name ...');
    try {
      final r = await action().timeout(timeout);
      log.step('$name ready');
      return r;
    } on TimeoutException catch (e, s) {
      log.error('$name timed out after ${timeout.inSeconds == 0 ? '${timeout.inMilliseconds} ms' : '${timeout.inSeconds} s'}', e, s);
    } catch (e, s) {
      log.error(name, e, s);
    }
    return fallback;
  }

  /// If `shared_preferences.json` in [dir] is not a JSON object (a power cut leaves it full of NUL bytes), renames it to
  /// `shared_preferences.corrupt-<date-time>.json` (kept, never deleted) and returns the moved file. A good or missing file: null.
  static Future<File?> quarantineDamagedPreferences(Directory dir) async {
    final file = File('${dir.path}${Platform.pathSeparator}$preferencesFileName');
    if (!file.existsSync()) return null;
    var damaged = false;
    String rawText = '';
    try {
      rawText = utf8.decode(file.readAsBytesSync(), allowMalformed: true).trim();
      damaged = rawText.isEmpty || jsonDecode(rawText) is! Map;
    } catch (_) {
      damaged = true;
    }
    if (!damaged) return null;
    final recoveredTid = RegExp(r'POS-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
        .firstMatch(rawText)
        ?.group(0);
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final moved = await file.rename('${dir.path}${Platform.pathSeparator}shared_preferences.corrupt-$stamp.json');
    if (recoveredTid != null) {
      try {
        await file.writeAsString(jsonEncode(<String, dynamic>{'flutter.terminal_id': recoveredTid}));
      } catch (_) {}
    }
    return moved;
  }

  /// The folder the settings package uses on Windows / Linux (`getApplicationSupportDirectory`).
  static Future<void> repairPreferences(StartupLog log) async {
    if (kIsWeb || !(Platform.isWindows || Platform.isLinux)) return;
    final dir = await getApplicationSupportDirectory().timeout(const Duration(seconds: 5));
    final moved = await quarantineDamagedPreferences(dir);
    if (moved != null) {
      log.info('settings file was damaged; moved to ${moved.path} and starting with empty settings');
    }
  }

  /// Shown instead of the app when startup cannot continue: a window with the message and where the log is.
  static Widget errorApp(Object error, StartupLog log) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: SingleChildScrollView(
              child: SelectableText(
                'KAKNNEA POS could not start.\n\n$error\n\nDetails: ${log.file?.path ?? 'startup_log.txt (could not be written)'}',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ),
      );
}
