import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// -- A printable A4 page with the library's attendance QR, for the gate.
class XAttendanceQrPdf {
  XAttendanceQrPdf._();

  static Future<Uint8List> build({required String libraryName, required String code, required int version}) {
    final doc = pw.Document(title: 'Attendance QR - $libraryName');
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(48),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(libraryName, style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.Text('Scan to mark attendance', style: const pw.TextStyle(fontSize: 18)),
            pw.SizedBox(height: 32),
            pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: code, width: 340, height: 340),
            pw.SizedBox(height: 32),
            pw.Text(
              'Open the EDOX app, tap Scan and point the camera at this code.\n'
              'Scan once when you arrive and once when you leave.',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 14),
            ),
            pw.Spacer(),
            pw.Text('QR version $version', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
          ],
        ),
      ),
    );
    return doc.save();
  }
}
