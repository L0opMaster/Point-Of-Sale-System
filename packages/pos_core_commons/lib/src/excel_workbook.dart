import 'dart:convert';
import 'dart:typed_data';

/// Lightweight, dependency-free OOXML (`.xlsx`) workbook builder shared across
/// POS and Admin Web so every Report and Finance screen can export real Excel
/// workbooks on desktop, mobile, and web browsers without external packages.
class ExcelWorkbook {
  final List<ExcelSheet> _sheets = <ExcelSheet>[];

  /// Adds a worksheet with [name] (sanitized for Excel's 31-char and invalid
  /// character rules, deduplicated if another sheet already claimed the name).
  ExcelSheet addSheet(String name) {
    final safeBase = _sanitizeSheetName(name);
    var candidate = safeBase;
    var suffix = 2;
    while (_sheets.any((s) => s.name.toLowerCase() == candidate.toLowerCase())) {
      final tag = ' ($suffix)';
      final maxBase = 31 - tag.length;
      candidate =
          '${safeBase.length > maxBase ? safeBase.substring(0, maxBase) : safeBase}$tag';
      suffix++;
    }
    final sheet = ExcelSheet._(candidate);
    _sheets.add(sheet);
    return sheet;
  }

  /// Encodes this workbook as a standard `.xlsx` file (`Uint8List`).
  Uint8List encode() {
    if (_sheets.isEmpty) {
      addSheet('Report');
    }

    final sharedStrings = <String>[];
    final sharedStringIndex = <String, int>{};

    int internString(String value) {
      final clean = _sanitizeXmlText(value);
      final existing = sharedStringIndex[clean];
      if (existing != null) return existing;
      final index = sharedStrings.length;
      sharedStrings.add(clean);
      sharedStringIndex[clean] = index;
      return index;
    }

    final entries = <_ZipEntry>[];

    // 1. [Content_Types].xml
    final ct = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
      ..write('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
      ..write('<Default Extension="xml" ContentType="application/xml"/>')
      ..write('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
      ..write('<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>')
      ..write('<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>');
    for (var i = 0; i < _sheets.length; i++) {
      ct.write(
        '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    ct.write('</Types>');
    entries.add(_ZipEntry.utf8('[Content_Types].xml', ct.toString()));

    // 2. _rels/.rels
    entries.add(_ZipEntry.utf8(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
    ));

    // 3. xl/worksheets/sheet{i}.xml (interns all strings first)
    for (var i = 0; i < _sheets.length; i++) {
      final xml = _sheets[i]._toWorksheetXml(internString);
      entries.add(_ZipEntry.utf8('xl/worksheets/sheet${i + 1}.xml', xml));
    }

    // 4. xl/workbook.xml
    final wb = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..write('<sheets>');
    for (var i = 0; i < _sheets.length; i++) {
      wb.write(
        '<sheet name="${_escapeXmlAttr(_sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
      );
    }
    wb.write('</sheets></workbook>');
    entries.add(_ZipEntry.utf8('xl/workbook.xml', wb.toString()));

    // 5. xl/_rels/workbook.xml.rels
    final wbRels = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (var i = 0; i < _sheets.length; i++) {
      wbRels.write(
        '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>',
      );
    }
    final stylesId = _sheets.length + 1;
    final stringsId = _sheets.length + 2;
    wbRels
      ..write('<Relationship Id="rId$stylesId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>')
      ..write('<Relationship Id="rId$stringsId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>')
      ..write('</Relationships>');
    entries.add(_ZipEntry.utf8('xl/_rels/workbook.xml.rels', wbRels.toString()));

    // 6. xl/styles.xml
    entries.add(_ZipEntry.utf8('xl/styles.xml', _stylesXml));

    // 7. xl/sharedStrings.xml
    final ss = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="${sharedStrings.length}" uniqueCount="${sharedStrings.length}">');
    for (final s in sharedStrings) {
      ss.write('<si><t xml:space="preserve">${_escapeXmlText(s)}</t></si>');
    }
    ss.write('</sst>');
    entries.add(_ZipEntry.utf8('xl/sharedStrings.xml', ss.toString()));

    return _ZipWriter.encode(entries);
  }

  static String _sanitizeSheetName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
    if (cleaned.isEmpty) return 'Report';
    return cleaned.length > 31 ? cleaned.substring(0, 31).trim() : cleaned;
  }

  static const String _stylesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="5">'
      '<font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="14"/><color rgb="FF1B5E20"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FF0F172A"/><name val="Calibri"/></font>'
      '<font><i/><sz val="10"/><color rgb="FF64748B"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="5">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF1B5E20"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFE8F5E9"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF1F5F9"/></patternFill></fill>'
      '</fills>'
      '<borders count="3">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left/><right/><top style="thin"><color rgb="FF1B5E20"/></top><bottom style="double"><color rgb="FF1B5E20"/></bottom><diagonal/></border>'
      '<border><left/><right/><top/><bottom style="thin"><color rgb="FFCBD5E1"/></bottom><diagonal/></border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="6">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="0" fontId="2" fillId="2" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
      '<xf numFmtId="0" fontId="3" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
      '<xf numFmtId="0" fontId="3" fillId="4" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
      '<xf numFmtId="0" fontId="4" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';
}

enum _RowStyle { normal, title, subtitle, section, header, total }

class _ExcelRow {
  const _ExcelRow(this.cells, this.style);

  final List<Object?> cells;
  final _RowStyle style;

  int get xfIndex {
    switch (style) {
      case _RowStyle.normal:
        return 0;
      case _RowStyle.title:
        return 1;
      case _RowStyle.header:
        return 2;
      case _RowStyle.total:
        return 3;
      case _RowStyle.section:
        return 4;
      case _RowStyle.subtitle:
        return 5;
    }
  }
}

/// One worksheet inside an [ExcelWorkbook].
class ExcelSheet {
  ExcelSheet._(this.name);

  final String name;
  final List<_ExcelRow> _rows = <_ExcelRow>[];

  void addTitle(String title, [String? subtitle]) {
    _rows.add(_ExcelRow(<Object?>[title], _RowStyle.title));
    if (subtitle != null && subtitle.trim().isNotEmpty) {
      _rows.add(_ExcelRow(<Object?>[subtitle], _RowStyle.subtitle));
    }
  }

  void addBlankRow() => _rows.add(const _ExcelRow(<Object?>[], _RowStyle.normal));

  void addSection(String heading) =>
      _rows.add(_ExcelRow(<Object?>[heading], _RowStyle.section));

  void addHeaders(List<String> headers) =>
      _rows.add(_ExcelRow(List<Object?>.from(headers), _RowStyle.header));

  void addRow(List<Object?> cells) =>
      _rows.add(_ExcelRow(List<Object?>.from(cells), _RowStyle.normal));

  void addTotalRow(List<Object?> cells) =>
      _rows.add(_ExcelRow(List<Object?>.from(cells), _RowStyle.total));

  void addKeyValueSection(
    String heading,
    List<MapEntry<String, Object?>> rows,
  ) {
    addSection(heading);
    for (final entry in rows) {
      addRow(<Object?>[entry.key, entry.value]);
    }
  }

  void addTable(
    List<String> headers,
    List<List<Object?>> rows, {
    List<Object?>? totals,
  }) {
    addHeaders(headers);
    for (final row in rows) {
      addRow(row);
    }
    if (totals != null) {
      addTotalRow(totals);
    }
  }

  String _toWorksheetXml(int Function(String) internString) {
    var maxCols = 1;
    for (final row in _rows) {
      if (row.cells.length > maxCols) maxCols = row.cells.length;
    }

    final colWidths = List<double>.filled(maxCols, 12.0);
    for (final row in _rows) {
      // Title/subtitle sit in column A; don't stretch column A unnecessarily wide
      // just for a long report subtitle.
      if (row.style == _RowStyle.title || row.style == _RowStyle.subtitle) {
        continue;
      }
      for (var c = 0; c < row.cells.length; c++) {
        final len = _displayLength(row.cells[c]);
        final target = (len + 4).clamp(10, 48).toDouble();
        if (target > colWidths[c]) {
          colWidths[c] = target;
        }
      }
    }

    final buf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<cols>');
    for (var c = 0; c < colWidths.length; c++) {
      buf.write(
        '<col min="${c + 1}" max="${c + 1}" width="${colWidths[c].toStringAsFixed(1)}" customWidth="1"/>',
      );
    }
    buf.write('</cols><sheetData>');

    for (var r = 0; r < _rows.length; r++) {
      final row = _rows[r];
      final rowNumber = r + 1;
      if (row.cells.isEmpty) {
        buf.write('<row r="$rowNumber"/>');
        continue;
      }
      buf.write('<row r="$rowNumber">');
      final xf = row.xfIndex;
      final styleAttr = xf == 0 ? '' : ' s="$xf"';
      for (var c = 0; c < row.cells.length; c++) {
        final value = row.cells[c];
        final cellRef = '${_columnLetter(c)}$rowNumber';
        if (value == null) {
          if (xf != 0) {
            buf.write('<c r="$cellRef"$styleAttr/>');
          }
          continue;
        }
        if (value is num) {
          if (value.isFinite) {
            buf.write('<c r="$cellRef"$styleAttr><v>$value</v></c>');
          } else {
            final idx = internString(value.toString());
            buf.write('<c r="$cellRef"$styleAttr t="s"><v>$idx</v></c>');
          }
        } else if (value is bool) {
          buf.write(
            '<c r="$cellRef"$styleAttr t="b"><v>${value ? 1 : 0}</v></c>',
          );
        } else if (value is DateTime) {
          final formatted = _formatDateTime(value);
          final idx = internString(formatted);
          buf.write('<c r="$cellRef"$styleAttr t="s"><v>$idx</v></c>');
        } else {
          final idx = internString(value.toString());
          buf.write('<c r="$cellRef"$styleAttr t="s"><v>$idx</v></c>');
        }
      }
      buf.write('</row>');
    }

    buf.write('</sheetData></worksheet>');
    return buf.toString();
  }

  static int _displayLength(Object? value) {
    if (value == null) return 0;
    if (value is num) {
      if (value is int) return value.toString().length;
      return value.toStringAsFixed(2).length;
    }
    if (value is DateTime) return 16;
    return value.toString().length;
  }

  static String _formatDateTime(DateTime dt) {
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${dt.year}-${two(dt.month)}-${two(dt.day)}';
    if (dt.hour == 0 && dt.minute == 0 && dt.second == 0) return date;
    return '$date ${two(dt.hour)}:${two(dt.minute)}';
  }

  static String _columnLetter(int zeroBasedIndex) {
    var n = zeroBasedIndex + 1;
    final chars = <int>[];
    while (n > 0) {
      final rem = (n - 1) % 26;
      chars.add(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return String.fromCharCodes(chars.reversed);
  }
}

String _sanitizeXmlText(String value) {
  // Strip XML 1.0 illegal control characters while preserving tab, LF, CR.
  return value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
}

String _escapeXmlText(String value) => _sanitizeXmlText(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _escapeXmlAttr(String value) => _escapeXmlText(value)
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

class _ZipEntry {
  _ZipEntry(this.nameBytes, this.data, this.crc32);

  factory _ZipEntry.utf8(String path, String content) {
    final nameBytes = Uint8List.fromList(utf8.encode(path));
    final data = Uint8List.fromList(utf8.encode(content));
    return _ZipEntry(nameBytes, data, _crc32(data));
  }

  final Uint8List nameBytes;
  final Uint8List data;
  final int crc32;
}

class _ZipWriter {
  static Uint8List encode(List<_ZipEntry> entries) {
    final out = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    var offset = 0;

    for (final entry in entries) {
      final localHeader = ByteData(30);
      localHeader.setUint32(0, 0x04034B50, Endian.little);
      localHeader.setUint16(4, 20, Endian.little);
      localHeader.setUint16(6, 0x0800, Endian.little); // UTF-8 flag
      localHeader.setUint16(8, 0, Endian.little); // STORE
      localHeader.setUint16(10, 0, Endian.little);
      localHeader.setUint16(12, 0, Endian.little);
      localHeader.setUint32(14, entry.crc32, Endian.little);
      localHeader.setUint32(18, entry.data.length, Endian.little);
      localHeader.setUint32(22, entry.data.length, Endian.little);
      localHeader.setUint16(26, entry.nameBytes.length, Endian.little);
      localHeader.setUint16(28, 0, Endian.little);

      out.add(localHeader.buffer.asUint8List());
      out.add(entry.nameBytes);
      out.add(entry.data);

      final cdHeader = ByteData(46);
      cdHeader.setUint32(0, 0x02014B50, Endian.little);
      cdHeader.setUint16(4, 20, Endian.little);
      cdHeader.setUint16(6, 20, Endian.little);
      cdHeader.setUint16(8, 0x0800, Endian.little);
      cdHeader.setUint16(10, 0, Endian.little);
      cdHeader.setUint16(12, 0, Endian.little);
      cdHeader.setUint16(14, 0, Endian.little);
      cdHeader.setUint32(16, entry.crc32, Endian.little);
      cdHeader.setUint32(20, entry.data.length, Endian.little);
      cdHeader.setUint32(24, entry.data.length, Endian.little);
      cdHeader.setUint16(28, entry.nameBytes.length, Endian.little);
      cdHeader.setUint16(30, 0, Endian.little);
      cdHeader.setUint16(32, 0, Endian.little);
      cdHeader.setUint16(34, 0, Endian.little);
      cdHeader.setUint16(36, 0, Endian.little);
      cdHeader.setUint32(38, 0, Endian.little);
      cdHeader.setUint32(42, offset, Endian.little);

      central.add(cdHeader.buffer.asUint8List());
      central.add(entry.nameBytes);

      offset += 30 + entry.nameBytes.length + entry.data.length;
    }

    final centralBytes = central.takeBytes();
    out.add(centralBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054B50, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, entries.length, Endian.little);
    eocd.setUint16(10, entries.length, Endian.little);
    eocd.setUint32(12, centralBytes.length, Endian.little);
    eocd.setUint32(16, offset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);
    out.add(eocd.buffer.asUint8List());

    return out.takeBytes();
  }
}

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var j = 0; j < 8; j++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table[i] = c;
  }
  return table;
}();

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (var i = 0; i < bytes.length; i++) {
    crc = _crcTable[(crc ^ bytes[i]) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
