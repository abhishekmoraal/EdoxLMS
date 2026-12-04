// Draws the placeholder images in assets/images/ and assets/icons/ (logo, app icon, Google and Apple icons).
// Run:  flutter test tool/make_placeholder_images_test.dart
// Replace any of them with the real file of the same name (see assets/README.md); then run this no more.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const green = Color(0xFF1E9E6A); // XColors.primary
const white = Color(0xFFFFFFFF);

/// An open book in white, inside a box of [size] at [origin].
void drawBook(Canvas canvas, Offset origin, double size) {
  Offset p(double x, double y) => origin + Offset(x * size, y * size);
  final paint = Paint()..color = white;
  canvas.drawPath(Path()..addPolygon([p(0.12, 0.22), p(0.47, 0.30), p(0.47, 0.84), p(0.12, 0.76)], true), paint);
  canvas.drawPath(Path()..addPolygon([p(0.88, 0.22), p(0.53, 0.30), p(0.53, 0.84), p(0.88, 0.76)], true), paint);
  // Bookmark ribbon.
  canvas.drawPath(
    Path()..addPolygon([p(0.62, 0.27), p(0.70, 0.29), p(0.70, 0.52), p(0.66, 0.47), p(0.62, 0.50)], true),
    Paint()..color = green,
  );
}

Future<void> save(String path, int size, void Function(Canvas canvas, double s) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  draw(canvas, size.toDouble());
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets('draw placeholder images', (tester) async {
    await tester.runAsync(() async {
      // Logo: green rounded square with the book (transparent corners).
      await save('assets/images/edox_logo.png', 512, (c, s) {
        c.drawRRect(
          RRect.fromRectAndRadius(Offset.zero & Size(s, s), Radius.circular(s * 0.22)),
          Paint()..color = green,
        );
        drawBook(c, Offset(s * 0.14, s * 0.12), s * 0.72);
      });
      // App icon source: full square (iOS rounds the corners itself; no transparency allowed).
      await save('assets/images/app_icon.png', 1024, (c, s) {
        c.drawRect(Offset.zero & Size(s, s), Paint()..color = green);
        drawBook(c, Offset(s * 0.17, s * 0.15), s * 0.66);
      });
      // Adaptive icon / Android 12 splash foreground: the book only, inside the safe middle area.
      await save('assets/images/app_icon_foreground.png', 1024, (c, s) {
        drawBook(c, Offset(s * 0.27, s * 0.25), s * 0.46);
      });
      // Google "G": four colour arcs and the blue bar (replace with Google's official asset when available).
      await save('assets/icons/google.png', 192, (c, s) {
        final center = Offset(s / 2, s / 2);
        final radius = s * 0.34, width = s * 0.17;
        final rect = Rect.fromCircle(center: center, radius: radius);
        double rad(double deg) => deg * math.pi / 180;
        void arc(double from, double to, Color color) => c.drawArc(
          rect,
          rad(from),
          rad(to - from),
          false,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = width,
        );
        arc(0, 45, const Color(0xFF4285F4));
        arc(45, 135, const Color(0xFF34A853));
        arc(135, 205, const Color(0xFFFBBC05));
        arc(205, 318, const Color(0xFFEA4335));
        c.drawRect(
          Rect.fromLTRB(center.dx, center.dy - width / 2, center.dx + radius + width / 2, center.dy + width / 2),
          Paint()..color = const Color(0xFF4285F4),
        );
      });
      // Apple: a neutral placeholder until the official Apple logo is added.
      await save('assets/icons/apple.png', 192, (c, s) {
        c.drawCircle(Offset(s / 2, s / 2), s * 0.42, Paint()..color = const Color(0xFF111111));
        c.drawCircle(Offset(s / 2, s * 0.56), s * 0.18, Paint()..color = white);
        c.drawCircle(Offset(s * 0.58, s * 0.28), s * 0.06, Paint()..color = white);
      });
    });
  });
}
