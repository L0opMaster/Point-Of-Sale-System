import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

/// Writes an exported report file where the user can find it. Used for CSV
/// and Excel (`.xlsx`) exports across Reports & Finance; tests replace it.
abstract class ReportFileSaver {
  /// Saves [bytes] as [filename] and returns where it was written (or
  /// [filename] on Web when downloaded by the browser). Never overwrites on
  /// disk: an existing name gets " (1)" ...
  Future<String> save(String filename, List<int> bytes);
}

/// Saves into the user's Downloads folder on Desktop (Linux / macOS /
/// Windows), app documents on mobile, or triggers a browser download on Web.
/// [directory] overrides the folder (tests).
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

final reportFileSaverProvider = Provider<ReportFileSaver>((ref) => DownloadsFileSaver());
