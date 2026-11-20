import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// -- CSV files (open in Excel / Google Sheets). Shared on phones, downloaded on the web.
class XExportHelper {
  XExportHelper._();

  /// Builds CSV text. Values with commas, quotes or new lines are quoted.
  static String toCsv(List<String> headers, List<List<Object?>> rows) {
    String cell(Object? value) {
      final text = value?.toString() ?? '';
      if (text.contains(RegExp(r'[",\n\r]'))) return '"${text.replaceAll('"', '""')}"';
      return text;
    }

    final buffer = StringBuffer()..writeln(headers.map(cell).join(','));
    for (final row in rows) {
      buffer.writeln(row.map(cell).join(','));
    }
    return buffer.toString();
  }

  /// Several tables in one file, each under its own title line.
  static String sectionsToCsv(Map<String, (List<String>, List<List<Object?>>)> sections) {
    final buffer = StringBuffer();
    sections.forEach((title, table) {
      buffer
        ..writeln(title)
        ..write(toCsv(table.$1, table.$2))
        ..writeln();
    });
    return buffer.toString();
  }

  static Future<void> shareCsv(String fileName, String csv) async {
    // UTF-8 BOM so Excel shows ₹ and names correctly.
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'text/csv', name: fileName)],
        fileNameOverrides: [fileName],
        subject: fileName,
      ),
    );
  }
}
