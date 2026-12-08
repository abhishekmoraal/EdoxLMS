import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// -- Printable A4 pages for the gate: page 1 the IN QR (entrance), page 2 the OUT QR (exit).
class XAttendanceQrPdf {
  XAttendanceQrPdf._();

  static Future<Uint8List> build({
    required String libraryName,
    required String inCode,
    required String outCode,
    required int version,
  }) {
    final doc = pw.Document(title: 'Attendance QR - $libraryName');
    for (final (label, place, hint, code, color) in [
      ('IN', 'Place at the entrance', 'Scan when you arrive (check in).', inCode, PdfColors.green700),
      ('OUT', 'Place at the exit', 'Scan when you leave (check out).', outCode, PdfColors.orange800),
    ]) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(48),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(libraryName, style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 16),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 32, vertical: 8),
                decoration: pw.BoxDecoration(color: color, borderRadius: pw.BorderRadius.circular(8)),
                child: pw.Text(
                  label,
                  style: pw.TextStyle(fontSize: 40, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(hint, style: const pw.TextStyle(fontSize: 18)),
              pw.SizedBox(height: 28),
              pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: code, width: 320, height: 320),
              pw.SizedBox(height: 28),
              pw.Text(
                'Open the EDOX app, tap Scan and point the camera at this code.',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 14),
              ),
              pw.Spacer(),
              pw.Text(
                '$place · QR version $version',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
              ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }
}
