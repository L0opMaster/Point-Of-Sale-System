import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Writes an exported report file where the user can find it. The app had no file-saving facility (the PDF reports
/// use `Printing.sharePdf`, which only knows PDF), so CSV files go through this one small seam; tests replace it.
abstract class ReportFileSaver {
  /// Saves [bytes] as [filename] and returns where it was written. Never overwrites: an existing name gets " (1)" ...
  /// Throws [UnsupportedError] on a platform without a downloads folder, and the I/O error if the write fails.
  Future<String> save(String filename, List<int> bytes);
}

/// Saves into the user's Downloads folder (Linux / macOS: `$HOME/Downloads`, Windows: `%USERPROFILE%\Downloads`) - the
/// desktop POS is the target. [directory] overrides the folder (tests).
class DownloadsFileSaver implements ReportFileSaver {
  DownloadsFileSaver({this.directory});
  final Directory? directory;

  Directory _target() {
    if (kIsWeb) {
      throw UnsupportedError('No downloads folder on web');
    }
    if (directory != null) return directory!;
    final env = Platform.environment;
    final home = Platform.isWindows ? env['USERPROFILE'] : env['HOME'];
    if ((Platform.isLinux || Platform.isMacOS || Platform.isWindows) && home != null && home.isNotEmpty) {
      return Directory(p.join(home, 'Downloads'));
    }
    throw UnsupportedError('No downloads folder on this platform');
  }

  @override
  Future<String> save(String filename, List<int> bytes) async {
    final dir = _target();
    await dir.create(recursive: true);
    final base = p.basenameWithoutExtension(filename);
    final ext = p.extension(filename);
    var file = File(p.join(dir.path, filename));
    for (var i = 1; await file.exists(); i++) {
      file = File(p.join(dir.path, '$base ($i)$ext'));
    }
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}

final reportFileSaverProvider = Provider<ReportFileSaver>((ref) => DownloadsFileSaver());
