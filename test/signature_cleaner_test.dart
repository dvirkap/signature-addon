import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/signature_cleaner.dart';

void _setPixel(Uint8List rgba, int width, int x, int y, int r, int g, int b, int a) {
  final int off = (y * width + x) * 4;
  rgba[off] = r;
  rgba[off + 1] = g;
  rgba[off + 2] = b;
  rgba[off + 3] = a;
}

int _alphaAt(Uint8List rgba, int width, int x, int y) {
  return rgba[(y * width + x) * 4 + 3];
}

void main() {
  group('SignatureCleaner', () {
    test('removes heavy shadow gradient while preserving thin blue signature on both halves', () {
      const int w = 200;
      const int h = 100;
      final Uint8List rgba = Uint8List(w * h * 4);
      final List<({int x, int y})> litInk = [];
      final List<({int x, int y})> shadowInk = [];
      final List<({int x, int y})> litPaper = [];
      final List<({int x, int y})> shadowPaper = [];

      // Steep shadow gradient: left half bright paper (~235), right half shadowed (~130).
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final double t = x / (w - 1);
          final int baseR = (235 - 105 * t).round();
          final int baseG = (232 - 104 * t).round();
          final int baseB = (228 - 103 * t).round();

          // Slight realistic paper grain (+/- 2).
          final int grain = ((x * 13 + y * 7) % 5) - 2;
          final int pr = (baseR + grain).clamp(0, 255);
          final int pg = (baseG + grain).clamp(0, 255);
          final int pb = (baseB + grain).clamp(0, 255);

          // 3px-wide horizontal blue ink stroke across both lit and shadowed regions.
          final bool isStroke = x >= 20 && x <= 180 && y >= 49 && y <= 51;
          if (isStroke) {
            if (x < w ~/ 2) {
              _setPixel(rgba, w, x, y, 70, 95, 165, 255);
              litInk.add((x: x, y: y));
            } else {
              _setPixel(rgba, w, x, y, 40, 55, 100, 255);
              shadowInk.add((x: x, y: y));
            }
          } else {
            _setPixel(rgba, w, x, y, pr, pg, pb, 255);
            if (y < 30 || y > 70) {
              if (x < w ~/ 2) {
                litPaper.add((x: x, y: y));
              } else {
                shadowPaper.add((x: x, y: y));
              }
            }
          }
        }
      }

      final analysis = SignatureCleaner.analyzeCroppedRgba(
        fullRgba: rgba,
        fullWidth: w,
        fullHeight: h,
        cropLeft: 0,
        cropTop: 0,
        cropRight: w - 1,
        cropBottom: h - 1,
      );
      final cleaned = SignatureCleaner.renderCleanedPixels(
        analysis,
        fineTune: 0.0,
        inkColor: SignatureInkColor.original,
      );

      final double litPaperRemoved =
          litPaper.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) == 0).length /
              litPaper.length;
      final double shadowPaperRemoved =
          shadowPaper.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) == 0).length /
              shadowPaper.length;
      final double litInkKept =
          litInk.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) >= 180).length /
              litInk.length;
      final double shadowInkKept =
          shadowInk.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) >= 180).length /
              shadowInk.length;

      expect(litPaperRemoved, greaterThan(0.99));
      expect(shadowPaperRemoved, greaterThan(0.99));
      expect(litInkKept, greaterThan(0.95));
      expect(shadowInkKept, greaterThan(0.95));
    });

    test('preserves faint blue ballpoint ink and red stamp ink', () {
      const int w = 160;
      const int h = 80;
      final Uint8List rgba = Uint8List(w * h * 4);
      final List<({int x, int y})> blueInk = [];
      final List<({int x, int y})> redInk = [];
      final List<({int x, int y})> paper = [];

      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final bool isBlue = x >= 20 && x <= 140 && y >= 22 && y <= 24;
          final bool isRed = x >= 20 && x <= 140 && y >= 54 && y <= 57;
          if (isBlue) {
            _setPixel(rgba, w, x, y, 160, 180, 215, 255);
            blueInk.add((x: x, y: y));
          } else if (isRed) {
            _setPixel(rgba, w, x, y, 205, 115, 115, 255);
            redInk.add((x: x, y: y));
          } else {
            _setPixel(rgba, w, x, y, 235, 230, 220, 255);
            if (y < 12 || y > 68) {
              paper.add((x: x, y: y));
            }
          }
        }
      }

      final analysis = SignatureCleaner.analyzeCroppedRgba(
        fullRgba: rgba,
        fullWidth: w,
        fullHeight: h,
        cropLeft: 0,
        cropTop: 0,
        cropRight: w - 1,
        cropBottom: h - 1,
      );
      final cleaned = SignatureCleaner.renderCleanedPixels(analysis, fineTune: 0.0);

      final double paperCleared =
          paper.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) == 0).length /
              paper.length;
      final double blueKept =
          blueInk.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) > 0).length /
              blueInk.length;
      final double redKept =
          redInk.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) > 0).length /
              redInk.length;

      expect(paperCleared, greaterThan(0.99));
      expect(blueKept, greaterThan(0.90));
      expect(redKept, greaterThan(0.90));
    });

    test('preserves already-transparent gallery PNG background and dark ink', () {
      const int w = 100;
      const int h = 60;
      final Uint8List rgba = Uint8List(w * h * 4);
      final List<({int x, int y})> ink = [];

      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final bool isInk = x >= 20 && x <= 80 && y >= 28 && y <= 31;
          if (isInk) {
            _setPixel(rgba, w, x, y, 15, 23, 42, 255);
            ink.add((x: x, y: y));
          } else {
            _setPixel(rgba, w, x, y, 0, 0, 0, 0);
          }
        }
      }

      final analysis = SignatureCleaner.analyzeCroppedRgba(
        fullRgba: rgba,
        fullWidth: w,
        fullHeight: h,
        cropLeft: 0,
        cropTop: 0,
        cropRight: w - 1,
        cropBottom: h - 1,
      );
      final cleaned = SignatureCleaner.renderCleanedPixels(analysis, fineTune: 0.0);

      int bgNonZero = 0;
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final bool isInk = x >= 20 && x <= 80 && y >= 28 && y <= 31;
          if (!isInk && _alphaAt(cleaned.pixels, cleaned.width, x, y) != 0) {
            bgNonZero++;
          }
        }
      }
      final int inkKept = ink.where((p) => _alphaAt(cleaned.pixels, cleaned.width, p.x, p.y) >= 240).length;

      expect(bgNonZero, 0);
      expect(inkKept, ink.length);
    });

    test('fineTune slider lowers/raises visibility monotonically on faint smudges', () {
      const int w = 120;
      const int h = 60;
      final Uint8List rgba = Uint8List(w * h * 4);

      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          if (y >= 26 && y <= 34 && x >= 15 && x <= 55) {
            // Very faint mark (~12% darker than paper)
            _setPixel(rgba, w, x, y, 206, 206, 206, 255);
          } else if (y >= 26 && y <= 34 && x >= 65 && x <= 105) {
            // Moderate mark (~28% darker than paper)
            _setPixel(rgba, w, x, y, 170, 170, 170, 255);
          } else {
            _setPixel(rgba, w, x, y, 235, 235, 235, 255);
          }
        }
      }

      final analysis = SignatureCleaner.analyzeCroppedRgba(
        fullRgba: rgba,
        fullWidth: w,
        fullHeight: h,
        cropLeft: 0,
        cropTop: 0,
        cropRight: w - 1,
        cropBottom: h - 1,
      );

      int countOpaque(CleanedRgbaResult res) {
        int c = 0;
        for (int i = 3; i < res.pixels.length; i += 4) {
          if (res.pixels[i] > 0) c++;
        }
        return c;
      }

      final keptMore = countOpaque(SignatureCleaner.renderCleanedPixels(analysis, fineTune: -0.7));
      final auto = countOpaque(SignatureCleaner.renderCleanedPixels(analysis, fineTune: 0.0));
      final cleanedMore = countOpaque(SignatureCleaner.renderCleanedPixels(analysis, fineTune: 0.7));

      expect(keptMore, greaterThanOrEqualTo(auto));
      expect(auto, greaterThanOrEqualTo(cleanedMore));
      expect(keptMore, greaterThan(cleanedMore));
    });

    test('autoTrim tightly crops transparent borders around ink with padding', () {
      const int w = 200;
      const int h = 120;
      final Uint8List rgba = Uint8List(w * h * 4);

      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final bool isInk = x >= 80 && x <= 120 && y >= 50 && y <= 70;
          if (isInk) {
            _setPixel(rgba, w, x, y, 20, 20, 20, 255);
          } else {
            _setPixel(rgba, w, x, y, 240, 240, 240, 255);
          }
        }
      }

      final analysis = SignatureCleaner.analyzeCroppedRgba(
        fullRgba: rgba,
        fullWidth: w,
        fullHeight: h,
        cropLeft: 0,
        cropTop: 0,
        cropRight: w - 1,
        cropBottom: h - 1,
      );
      final trimmed = SignatureCleaner.renderCleanedPixels(
        analysis,
        fineTune: 0.0,
        autoTrim: true,
        trimPadding: 6,
      );

      // Ink width is 41 (80..120) + 12 padding = 53; height is 21 (50..70) + 12 padding = 33.
      expect(trimmed.width, 53);
      expect(trimmed.height, 33);
    });
  });
}
