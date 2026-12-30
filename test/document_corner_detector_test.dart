import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:signature_addon/document_scan_editor.dart';

/// Draws a filled convex quadrilateral on [canvas] using point-in-polygon testing.
void _fillQuad(
  img.Image canvas,
  List<Offset> quad, // [TL, TR, BR, BL] in pixel coords
  img.Color color,
) {
  double cross(Offset a, Offset b, Offset p) =>
      (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);

  for (int y = 0; y < canvas.height; y++) {
    for (int x = 0; x < canvas.width; x++) {
      final p = Offset(x + 0.5, y + 0.5);
      final c0 = cross(quad[0], quad[1], p);
      final c1 = cross(quad[1], quad[2], p);
      final c2 = cross(quad[2], quad[3], p);
      final c3 = cross(quad[3], quad[0], p);
      final allPos = c0 >= 0 && c1 >= 0 && c2 >= 0 && c3 >= 0;
      final allNeg = c0 <= 0 && c1 <= 0 && c2 <= 0 && c3 <= 0;
      if (allPos || allNeg) {
        canvas.setPixel(x, y, color);
      }
    }
  }
}

/// Draws realistic dense black text-like lines inside a normalized rectangle
/// to verify the corner detector does NOT stop on internal text strokes.
void _drawDenseTextLines(img.Image canvas, Rect docRect) {
  final black = img.ColorRgb8(20, 20, 20);
  final int left = (docRect.left + docRect.width * 0.1).round();
  final int right = (docRect.right - docRect.width * 0.1).round();
  final int top = (docRect.top + docRect.height * 0.1).round();
  final int bottom = (docRect.bottom - docRect.height * 0.1).round();

  for (int y = top; y < bottom; y += 16) {
    // Draw 3px tall text stroke segments with word gaps
    for (int dy = 0; dy < 3 && y + dy < bottom; dy++) {
      for (int x = left; x < right; x++) {
        if ((x - left) % 28 < 22) {
          canvas.setPixel(x, y + dy, black);
        }
      }
    }
  }
}

void _expectCornersClose(
  List<Offset> detected,
  List<Offset> expected, {
  double maxError = 0.04,
}) {
  expect(detected.length, 4);
  for (int i = 0; i < 4; i++) {
    final dist = (detected[i] - expected[i]).distance;
    expect(
      dist,
      lessThan(maxError),
      reason: 'Corner $i expected ${expected[i]}, got ${detected[i]} (dist=${dist.toStringAsFixed(4)})',
    );
  }
}

void main() {
  group('Document corner detection CV pipeline', () {
    test('detects white text-heavy document on dark desk without stopping on text', () {
      const int w = 360;
      const int h = 480;
      final image = img.Image(width: w, height: h);
      img.fill(image, color: img.ColorRgb8(45, 42, 38)); // dark desk

      final docRect = Rect.fromLTWH(w * 0.15, h * 0.12, w * 0.70, h * 0.76);
      img.fillRect(
        image,
        x1: docRect.left.round(),
        y1: docRect.top.round(),
        x2: docRect.right.round(),
        y2: docRect.bottom.round(),
        color: img.ColorRgb8(245, 245, 242),
      );
      _drawDenseTextLines(image, docRect);

      final corners = detectDocumentCornersFromImage(image);
      _expectCornersClose(
        corners,
        const [
          Offset(0.15, 0.12),
          Offset(0.85, 0.12),
          Offset(0.15, 0.88),
          Offset(0.85, 0.88),
        ],
        maxError: 0.035,
      );
    });

    test('detects white document on colored beige wooden desk (RGB chroma contrast)', () {
      const int w = 360;
      const int h = 480;
      final image = img.Image(width: w, height: h);
      // Warm wooden desk with moderate brightness (close to light gray)
      img.fill(image, color: img.ColorRgb8(198, 154, 108));

      final docRect = Rect.fromLTWH(w * 0.14, h * 0.15, w * 0.72, h * 0.70);
      img.fillRect(
        image,
        x1: docRect.left.round(),
        y1: docRect.top.round(),
        x2: docRect.right.round(),
        y2: docRect.bottom.round(),
        color: img.ColorRgb8(246, 247, 248),
      );
      _drawDenseTextLines(image, docRect);

      final corners = detectDocumentCornersFromImage(image);
      _expectCornersClose(
        corners,
        const [
          Offset(0.14, 0.15),
          Offset(0.86, 0.15),
          Offset(0.14, 0.85),
          Offset(0.86, 0.85),
        ],
        maxError: 0.04,
      );
    });

    test('detects perspective trapezoid / tilted document accurately', () {
      const int w = 360;
      const int h = 480;
      final image = img.Image(width: w, height: h);
      img.fill(image, color: img.ColorRgb8(52, 58, 66));

      final tl = Offset(w * 0.22, h * 0.14);
      final tr = Offset(w * 0.80, h * 0.18);
      final br = Offset(w * 0.88, h * 0.86);
      final bl = Offset(w * 0.12, h * 0.82);
      _fillQuad(image, [tl, tr, br, bl], img.ColorRgb8(244, 244, 240));
      // Add internal text lines inside inner bounding box
      _drawDenseTextLines(image, Rect.fromLTWH(w * 0.26, h * 0.22, w * 0.50, h * 0.55));

      final corners = detectDocumentCornersFromImage(image);
      _expectCornersClose(
        corners,
        const [
          Offset(0.22, 0.14),
          Offset(0.80, 0.18),
          Offset(0.12, 0.82),
          Offset(0.88, 0.86),
        ],
        maxError: 0.045,
      );
    });

    test('falls back cleanly to full image [0..1] when document already fills frame', () {
      const int w = 320;
      const int h = 440;
      final image = img.Image(width: w, height: h);
      img.fill(image, color: img.ColorRgb8(250, 250, 250));
      _drawDenseTextLines(image, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));

      final corners = detectDocumentCornersFromImage(image);
      _expectCornersClose(
        corners,
        const [
          Offset(0.0, 0.0),
          Offset(1.0, 0.0),
          Offset(0.0, 1.0),
          Offset(1.0, 1.0),
        ],
        maxError: 0.001,
      );
    });

    test('bakes EXIF orientation=6 before detecting corners on sideways camera photo', () async {
      // Raw landscape buffer (480x360) with EXIF Orientation=6 (rotate 90° CW -> 360x480 portrait)
      const int rawW = 480;
      const int rawH = 360;
      final raw = img.Image(width: rawW, height: rawH);
      img.fill(raw, color: img.ColorRgb8(40, 40, 45));
      // Place document in raw coords: x in [0.15..0.85], y in [0.20..0.80]
      img.fillRect(
        raw,
        x1: (rawW * 0.15).round(),
        y1: (rawH * 0.20).round(),
        x2: (rawW * 0.85).round(),
        y2: (rawH * 0.80).round(),
        color: img.ColorRgb8(245, 245, 245),
      );
      raw.exif.imageIfd.orientation = 6;
      final jpgBytes = Uint8List.fromList(img.encodeJpg(raw, quality: 92));

      // After 90° CW rotation: old Y [0.20..0.80] becomes new X [0.20..0.80],
      // old X [0.15..0.85] becomes new Y [0.15..0.85].
      final corners = await DocumentScanEditorScreen.detectCorners(jpgBytes);
      _expectCornersClose(
        corners,
        const [
          Offset(0.20, 0.15),
          Offset(0.80, 0.15),
          Offset(0.20, 0.85),
          Offset(0.80, 0.85),
        ],
        maxError: 0.04,
      );
    });

    test('backwards-compatible grayscale detectDocumentCorners works accurately', () {
      const int w = 240;
      const int h = 320;
      final gray = Uint8List(w * h);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final inPage = x >= w * 0.15 && x <= w * 0.85 && y >= h * 0.12 && y <= h * 0.88;
          gray[y * w + x] = inPage ? 240 : 40;
        }
      }
      final corners = detectDocumentCorners(gray, w, h, w);
      _expectCornersClose(
        corners,
        const [
          Offset(0.15, 0.12),
          Offset(0.85, 0.12),
          Offset(0.15, 0.88),
          Offset(0.85, 0.88),
        ],
        maxError: 0.04,
      );
    });
  });
}
