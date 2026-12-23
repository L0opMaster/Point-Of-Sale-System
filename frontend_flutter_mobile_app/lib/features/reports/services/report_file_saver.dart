import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

/// Writes an exported report file (`.xlsx`) to disk or triggers a browser
/// download on Web. Tests override [reportFileSaverProvider].
abstract class ReportFileSaver {
  /// Saves [bytes] as [filename] and returns where it was written (or
  /// [filename] on Web). Never overwrites existing files on disk.
  Future<String> save(String filename, List<int> bytes);
}

class DownloadsFileSaver implements ReportFileSaver {
  DownloadsFileSaver({this.directory});
  final Directory? directory;

  Future<Directory> _target() async {
    if (directory != null) return directory!;
    final env = Platform.environment;
    final home = Platform.isWindows ? env['USERPROFILE'] : env['HOME'];
    if ((Platform.isLinux || Platform.isMacOS || Platform.isWindows) &&
        home != null &&
        home.isNotEmpty) {
      return Directory(p.join(home, 'Downloads'));
    }
    final downloads = await getDownloadsDirectory();
    if (downloads != null) return downloads;
    return getApplicationDocumentsDirectory();
  }

  @override
  Future<String> save(String filename, List<int> bytes) async {
    if (kIsWeb && directory == null) {
      final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
      final mime = filename.toLowerCase().endsWith('.xlsx')
          ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          : 'text/csv;charset=utf-8';
      await downloadFileOnWeb(filename, data, mimeType: mime);
      return filename;
    }
    final dir = await _target();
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

final reportFileSaverProvider =
    Provider<ReportFileSaver>((ref) => DownloadsFileSaver());
