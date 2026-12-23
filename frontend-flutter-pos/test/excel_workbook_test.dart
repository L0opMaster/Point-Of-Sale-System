import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:xml/xml.dart';

void main() {
  test('ExcelWorkbook produces a valid multi-sheet OOXML .xlsx archive', () {
    final wb = ExcelWorkbook();
    final sheet1 = wb.addSheet('Sales Summary: 2026/12?');
    sheet1.addTitle('Sales Summary', '2026-12-01 to 2026-12-23');
    sheet1.addBlankRow();
    sheet1.addTable(
      ['Date', 'Orders', 'Net Sales', 'Active'],
      [
        ['2026-12-22', 12, 48000.5, true],
        ['2026-12-23', 5, 19500, false],
      ],
      totals: ['Total', 17, 67500.5, null],
    );

    final sheet2 = wb.addSheet('សង្ខេប & Khmer');
    sheet2.addKeyValueSection('Summary', const [
      MapEntry('ប្រាក់ចំណូល', 120000),
      MapEntry('Note <special>', 'A & B "quoted"'),
    ]);

    // Duplicate sheet name gets disambiguated and clamped to 31 chars.
    final sheet3 = wb.addSheet('Sales Summary: 2026/12?');
    expect(sheet3.name, isNot(sheet1.name));
    expect(sheet3.name.length, lessThanOrEqualTo(31));

    final bytes = wb.encode();
    final archive = ZipDecoder().decodeBytes(bytes);

    final fileNames = archive.files.map((f) => f.name).toSet();
    expect(fileNames, containsAll([
      '[Content_Types].xml',
      '_rels/.rels',
      'xl/workbook.xml',
      'xl/_rels/workbook.xml.rels',
      'xl/styles.xml',
      'xl/sharedStrings.xml',
      'xl/worksheets/sheet1.xml',
      'xl/worksheets/sheet2.xml',
      'xl/worksheets/sheet3.xml',
    ]));

    // Every XML entry must parse cleanly.
    for (final file in archive.files) {
      final xmlText = utf8.decode(file.content as List<int>);
      expect(() => XmlDocument.parse(xmlText), returnsNormally,
          reason: '${file.name} must be well-formed XML');
    }

    final sharedStringsXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/sharedStrings.xml').content
          as List<int>,
    );
    expect(sharedStringsXml, contains('Sales Summary'));
    expect(sharedStringsXml, contains('ប្រាក់ចំណូល'));
    expect(sharedStringsXml, contains('A &amp; B "quoted"'));

    final sheet1Xml = utf8.decode(
      archive.files
          .firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml')
          .content as List<int>,
    );
    final doc = XmlDocument.parse(sheet1Xml);
    final numCells = doc
        .findAllElements('c')
        .where((c) => c.getAttribute('t') == null)
        .map((c) => c.findElements('v').firstOrNull?.innerText)
        .whereType<String>()
        .toList();
    expect(numCells, containsAll(['12', '48000.5', '5', '19500', '17', '67500.5']));
  });
}
