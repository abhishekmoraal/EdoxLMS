import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// -- One sheet of an Excel file: a bold header row, then rows of text, numbers or nothing (an empty cell).
class XSheet {
  const XSheet({required this.name, required this.headers, required this.rows, this.rupeeColumns = const {}});

  final String name;
  final List<String> headers;
  final List<List<Object?>> rows;

  /// Column indexes shown as ₹ amounts (Indian grouping, e.g. ₹1,49,999.00).
  final Set<int> rupeeColumns;
}

/// -- Writes a small .xlsx (Office Open XML) file. Text is stored as inline strings, so ₹ and Hindi names keep their
/// characters; null values are left as empty cells.
class XXlsxHelper {
  XXlsxHelper._();

  static const _rupeeFormat =
      '[&gt;=10000000]&quot;₹&quot;##\\,##\\,##\\,##0.00;[&gt;=100000]&quot;₹&quot;##\\,##\\,##0.00;&quot;₹&quot;##,##0.00';

  static Uint8List build(List<XSheet> sheets) {
    final archive = Archive();
    void add(String path, String xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    add('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join('\n')}
</Types>''');
    add('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
    add('xl/workbook.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets>${[for (var i = 0; i < sheets.length; i++) '<sheet name="${_escape(_sheetName(sheets[i].name))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}</sheets>
</workbook>''');
    add('xl/_rels/workbook.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
${[for (var i = 1; i <= sheets.length; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join('\n')}
<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''');
    // Styles: 0 normal, 1 bold (header), 2 ₹ amount.
    add('xl/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="1"><numFmt numFmtId="164" formatCode="$_rupeeFormat"/></numFmts>
<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>
</styleSheet>''');
    for (var i = 0; i < sheets.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', _sheetXml(sheets[i]));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _sheetXml(XSheet sheet) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<cols>');
    for (var c = 0; c < sheet.headers.length; c++) {
      final longest = [
        sheet.headers[c],
        for (final row in sheet.rows)
          if (c < row.length) '${row[c] ?? ''}',
      ].map((t) => t.length).fold(0, (a, b) => a > b ? a : b);
      final width = (longest + 4).clamp(10, 50);
      buffer.write('<col min="${c + 1}" max="${c + 1}" width="$width" customWidth="1"/>');
    }
    buffer.write('</cols><sheetData>');

    void row(int index, List<Object?> values, {bool header = false}) {
      buffer.write('<row r="$index">');
      for (var c = 0; c < values.length; c++) {
        final value = values[c];
        final ref = '${_column(c)}$index';
        if (value == null || (value is String && value.trim().isEmpty)) continue; // empty cell
        if (value is num && !header) {
          final style = sheet.rupeeColumns.contains(c) ? ' s="2"' : '';
          buffer.write('<c r="$ref"$style><v>$value</v></c>');
        } else {
          buffer.write(
            '<c r="$ref" t="inlineStr"${header ? ' s="1"' : ''}><is><t xml:space="preserve">'
            '${_escape(value.toString())}</t></is></c>',
          );
        }
      }
      buffer.write('</row>');
    }

    row(1, sheet.headers, header: true);
    for (var r = 0; r < sheet.rows.length; r++) {
      row(r + 2, sheet.rows[r]);
    }
    buffer.write('</sheetData></worksheet>');
    return buffer.toString();
  }

  /// 0 -> A, 25 -> Z, 26 -> AA
  static String _column(int index) {
    var n = index + 1;
    var name = '';
    while (n > 0) {
      final r = (n - 1) % 26;
      name = String.fromCharCode(65 + r) + name;
      n = (n - 1) ~/ 26;
    }
    return name;
  }

  /// Excel sheet names: at most 31 characters, without : \ / ? * [ ]
  static String _sheetName(String name) {
    final clean = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ');
    return clean.length > 31 ? clean.substring(0, 31) : clean;
  }

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
}
