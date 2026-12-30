import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

enum SignatureInkColor {
  original,
  black,
  blue,
}

class CleanedRgbaResult {
  final Uint8List pixels;
  final int width;
  final int height;

  const CleanedRgbaResult({
    required this.pixels,
    required this.width,
    required this.height,
  });
}

/// Cached per-crop analysis enabling instant slider & ink-color updates.
class SignatureInkAnalysis {
  final int width;
  final int height;
  final Uint8List srcPixels;
  final Float32List inkSignal;
  final Uint8List bgRgb;
  final double autoLowCut;
  final double autoHighCut;

  const SignatureInkAnalysis({
    required this.width,
    required this.height,
    required this.srcPixels,
    required this.inkSignal,
    required this.bgRgb,
    required this.autoLowCut,
    required this.autoHighCut,
  });
}

/// Pure-Dart signature background cleaner using:
/// 1) Local illumination surface estimation (morphological max dilation + box blur)
/// 2) Combined luminance drop + channel absorption + chromatic ink signal
/// 3) Auto-calibration via background noise floor (MAD) and Otsu thresholding
class SignatureCleaner {
  SignatureCleaner._();

  static SignatureInkAnalysis analyzeCroppedRgba({
    required Uint8List fullRgba,
    required int fullWidth,
    required int fullHeight,
    required int cropLeft,
    required int cropTop,
    required int cropRight,
    required int cropBottom,
    int bgGridMaxDim = 160,
  }) {
    final int left = cropLeft.clamp(0, fullWidth - 1);
    final int top = cropTop.clamp(0, fullHeight - 1);
    final int right = cropRight.clamp(left, fullWidth - 1);
    final int bottom = cropBottom.clamp(top, fullHeight - 1);

    final int w = right - left + 1;
    final int h = bottom - top + 1;
    final int pixelCount = w * h;

    // Copy cropped RGBA region.
    final Uint8List srcPixels = Uint8List(pixelCount * 4);
    for (int y = 0; y < h; y++) {
      final int srcRowStart = ((top + y) * fullWidth + left) * 4;
      final int dstRowStart = y * w * 4;
      srcPixels.setRange(dstRowStart, dstRowStart + w * 4, fullRgba, srcRowStart);
    }

    // 1. Downsample cropped image to RGB background estimation grid.
    // Already-transparent pixels (a < 10) are treated as white paper (255,255,255)
    // and semi-transparent pixels are composited over white so transparent gallery PNGs
    // never mistake dark ink for background.
    final int maxDim = max(w, h);
    final double gridScale = maxDim > bgGridMaxDim ? (bgGridMaxDim / maxDim) : 1.0;
    final int gridW = max(4, (w * gridScale).round());
    final int gridH = max(4, (h * gridScale).round());
    final int gridSize = gridW * gridH;

    final Float32List gridR = Float32List(gridSize);
    final Float32List gridG = Float32List(gridSize);
    final Float32List gridB = Float32List(gridSize);

    for (int gy = 0; gy < gridH; gy++) {
      final int y0 = (gy * h) ~/ gridH;
      final int y1 = max(y0 + 1, ((gy + 1) * h) ~/ gridH).clamp(y0 + 1, h);
      for (int gx = 0; gx < gridW; gx++) {
        final int x0 = (gx * w) ~/ gridW;
        final int x1 = max(x0 + 1, ((gx + 1) * w) ~/ gridW).clamp(x0 + 1, w);

        double sumR = 0.0;
        double sumG = 0.0;
        double sumB = 0.0;
        int count = 0;

        for (int sy = y0; sy < y1; sy++) {
          final int rowBase = sy * w * 4;
          for (int sx = x0; sx < x1; sx++) {
            final int off = rowBase + sx * 4;
            final int a = srcPixels[off + 3];
            if (a < 10) {
              sumR += 255.0;
              sumG += 255.0;
              sumB += 255.0;
            } else if (a < 255) {
              final double af = a / 255.0;
              final double inv = 1.0 - af;
              sumR += srcPixels[off] * af + 255.0 * inv;
              sumG += srcPixels[off + 1] * af + 255.0 * inv;
              sumB += srcPixels[off + 2] * af + 255.0 * inv;
            } else {
              sumR += srcPixels[off];
              sumG += srcPixels[off + 1];
              sumB += srcPixels[off + 2];
            }
            count++;
          }
        }

        final int gIdx = gy * gridW + gx;
        final double invC = count > 0 ? (1.0 / count) : 1.0;
        gridR[gIdx] = sumR * invC;
        gridG[gIdx] = sumG * invC;
        gridB[gIdx] = sumB * invC;
      }
    }

    // 2. Lightweight 3x3 separable box blur to suppress single-pixel camera noise.
    _boxBlurSeparable(gridR, gridW, gridH, 1);
    _boxBlurSeparable(gridG, gridW, gridH, 1);
    _boxBlurSeparable(gridB, gridW, gridH, 1);

    // 3. Separable 2D morphological closing (max dilation -> min erosion) using O(N) monotonic deque.
    // Dilation removes thin dark ink strokes; matching erosion restores the true local
    // illumination slope so steep shadows never get biased upward.
    final int dilateRadius = (min(gridW, gridH) * 0.14).round().clamp(10, 32);
    _maxDilateSeparable(gridR, gridW, gridH, dilateRadius);
    _maxDilateSeparable(gridG, gridW, gridH, dilateRadius);
    _maxDilateSeparable(gridB, gridW, gridH, dilateRadius);

    _minErodeSeparable(gridR, gridW, gridH, dilateRadius);
    _minErodeSeparable(gridG, gridW, gridH, dilateRadius);
    _minErodeSeparable(gridB, gridW, gridH, dilateRadius);

    // 4. Two passes of light separable box blur for a smooth local illumination surface.
    final int smoothRadius = (dilateRadius * 0.35).round().clamp(3, 10);
    for (int pass = 0; pass < 2; pass++) {
      _boxBlurSeparable(gridR, gridW, gridH, smoothRadius);
      _boxBlurSeparable(gridG, gridW, gridH, smoothRadius);
      _boxBlurSeparable(gridB, gridW, gridH, smoothRadius);
    }

    // 5. Solid-stamp safeguard: prevent thick filled ink centers from hollowing out.
    final List<double> lumList = List<double>.filled(gridSize, 0.0);
    for (int i = 0; i < gridSize; i++) {
      lumList[i] = 0.299 * gridR[i] + 0.587 * gridG[i] + 0.114 * gridB[i];
    }
    lumList.sort();
    final double medianBgL = lumList[gridSize ~/ 2];
    final double minAllowedL = max(55.0, medianBgL * 0.55);

    for (int i = 0; i < gridSize; i++) {
      final double l = 0.299 * gridR[i] + 0.587 * gridG[i] + 0.114 * gridB[i];
      if (l < minAllowedL) {
        if (l > 1.0) {
          final double scale = minAllowedL / l;
          gridR[i] = (gridR[i] * scale).clamp(15.0, 255.0);
          gridG[i] = (gridG[i] * scale).clamp(15.0, 255.0);
          gridB[i] = (gridB[i] * scale).clamp(15.0, 255.0);
        } else {
          gridR[i] = minAllowedL;
          gridG[i] = minAllowedL;
          gridB[i] = minAllowedL;
        }
      } else {
        gridR[i] = gridR[i].clamp(15.0, 255.0);
        gridG[i] = gridG[i].clamp(15.0, 255.0);
        gridB[i] = gridB[i].clamp(15.0, 255.0);
      }
    }

    // 6. Bilinearly sample background per pixel & compute combined ink signal.
    final Float32List inkSignal = Float32List(pixelCount);
    final Uint8List bgRgb = Uint8List(pixelCount * 3);
    final Int32List histogram = Int32List(256);
    int opaqueCount = 0;

    final double xRatio = w > 1 ? ((gridW - 1) / (w - 1)) : 0.0;
    final double yRatio = h > 1 ? ((gridH - 1) / (h - 1)) : 0.0;

    for (int y = 0; y < h; y++) {
      final double gyf = y * yRatio;
      final int gy0 = gyf.floor().clamp(0, gridH - 1);
      final int gy1 = min(gy0 + 1, gridH - 1);
      final double dy = gyf - gy0;
      final double invDy = 1.0 - dy;
      final int row0 = gy0 * gridW;
      final int row1 = gy1 * gridW;

      for (int x = 0; x < w; x++) {
        final double gxf = x * xRatio;
        final int gx0 = gxf.floor().clamp(0, gridW - 1);
        final int gx1 = min(gx0 + 1, gridW - 1);
        final double dx = gxf - gx0;
        final double invDx = 1.0 - dx;

        final double w00 = invDx * invDy;
        final double w10 = dx * invDy;
        final double w01 = invDx * dy;
        final double w11 = dx * dy;

        final int i00 = row0 + gx0;
        final int i10 = row0 + gx1;
        final int i01 = row1 + gx0;
        final int i11 = row1 + gx1;

        final double bgR = (w00 * gridR[i00] + w10 * gridR[i10] + w01 * gridR[i01] + w11 * gridR[i11]).clamp(15.0, 255.0);
        final double bgG = (w00 * gridG[i00] + w10 * gridG[i10] + w01 * gridG[i01] + w11 * gridG[i11]).clamp(15.0, 255.0);
        final double bgB = (w00 * gridB[i00] + w10 * gridB[i10] + w01 * gridB[i01] + w11 * gridB[i11]).clamp(15.0, 255.0);

        final int idx = y * w + x;
        final int bgOff = idx * 3;
        bgRgb[bgOff] = bgR.round();
        bgRgb[bgOff + 1] = bgG.round();
        bgRgb[bgOff + 2] = bgB.round();

        final int off = idx * 4;
        final int a = srcPixels[off + 3];
        if (a < 10) {
          inkSignal[idx] = 0.0;
          continue;
        }

        final double r = srcPixels[off].toDouble();
        final double g = srcPixels[off + 1].toDouble();
        final double b = srcPixels[off + 2].toDouble();

        final double bgL = 0.299 * bgR + 0.587 * bgG + 0.114 * bgB;
        final double l = 0.299 * r + 0.587 * g + 0.114 * b;

        final double nR = (r / bgR).clamp(0.0, 1.5);
        final double nG = (g / bgG).clamp(0.0, 1.5);
        final double nB = (b / bgB).clamp(0.0, 1.5);

        final double lumDrop = ((bgL - l) / max(bgL, 30.0)).clamp(0.0, 1.0);
        final double minN = min(nR, min(nG, nB));
        final double maxN = max(nR, max(nG, nB));
        final double channelDrop = (1.0 - minN).clamp(0.0, 1.0);
        final double chromaDiff = (maxN - minN).clamp(0.0, 1.0);

        final double signal = max(lumDrop, 0.85 * channelDrop + 0.25 * chromaDiff).clamp(0.0, 1.0);
        inkSignal[idx] = signal;

        final int bin = (signal * 255.0).round().clamp(0, 255);
        histogram[bin]++;
        opaqueCount++;
      }
    }

    // 7. Auto-calibrate lowCut / highCut using background median/MAD and Otsu threshold.
    double autoLowCut = 0.10;
    double autoHighCut = 0.24;

    if (opaqueCount >= 16) {
      final int half = opaqueCount ~/ 2;
      int cum = 0;
      int medianBin = 0;
      for (int i = 0; i < 256; i++) {
        cum += histogram[i];
        if (cum >= half) {
          medianBin = i;
          break;
        }
      }
      final double bgMedian = medianBin / 255.0;

      // Approximate MAD from histogram distance to medianBin.
      int madCum = 0;
      int madBin = 0;
      for (int d = 0; d < 256; d++) {
        if (d == 0) {
          madCum += histogram[medianBin];
        } else {
          if (medianBin - d >= 0) madCum += histogram[medianBin - d];
          if (medianBin + d < 256) madCum += histogram[medianBin + d];
        }
        if (madCum >= half) {
          madBin = d;
          break;
        }
      }
      final double bgMAD = madBin / 255.0;
      final double noiseCutoff = (bgMedian + 3.5 * max(bgMAD, 0.012)).clamp(0.06, 0.22);

      final double otsuCut = _computeOtsuThreshold(histogram, opaqueCount);

      autoLowCut = max(noiseCutoff, min(otsuCut * 0.48, noiseCutoff * 1.4)).clamp(0.07, 0.22);
      autoHighCut = max(autoLowCut + 0.09, otsuCut * 0.82).clamp(autoLowCut + 0.08, 0.44);
    }

    return SignatureInkAnalysis(
      width: w,
      height: h,
      srcPixels: srcPixels,
      inkSignal: inkSignal,
      bgRgb: bgRgb,
      autoLowCut: autoLowCut,
      autoHighCut: autoHighCut,
    );
  }

  static CleanedRgbaResult renderCleanedPixels(
    SignatureInkAnalysis analysis, {
    double fineTune = 0.0,
    SignatureInkColor inkColor = SignatureInkColor.original,
    bool autoTrim = false,
    int trimPadding = 6,
  }) {
    final int w = analysis.width;
    final int h = analysis.height;
    final int pixelCount = w * h;
    final Uint8List src = analysis.srcPixels;
    final Float32List signal = analysis.inkSignal;
    final Uint8List bgRgb = analysis.bgRgb;

    final double ft = fineTune.clamp(-1.0, 1.0);
    double lowCut;
    double highCut;

    if (ft < 0.0) {
      // Negative fineTune keeps more faint ink details.
      final double factor = 1.0 + ft; // 1.0 -> 0.0
      lowCut = 0.025 + (analysis.autoLowCut - 0.025) * factor;
      highCut = 0.075 + (analysis.autoHighCut - 0.075) * factor;
    } else {
      // Positive fineTune cleans background noise more aggressively.
      lowCut = analysis.autoLowCut + 0.22 * ft;
      highCut = analysis.autoHighCut + 0.26 * ft;
    }
    lowCut = lowCut.clamp(0.02, 0.85);
    highCut = max(lowCut + 0.05, highCut).clamp(0.07, 0.96);
    final double invRange = 1.0 / (highCut - lowCut);

    final Uint8List out = Uint8List(pixelCount * 4);

    int minX = w;
    int maxX = -1;
    int minY = h;
    int maxY = -1;

    for (int y = 0; y < h; y++) {
      final int rowIdx = y * w;
      for (int x = 0; x < w; x++) {
        final int idx = rowIdx + x;
        final int off = idx * 4;
        final int origA = src[off + 3];
        if (origA < 10) {
          continue;
        }

        final double s = signal[idx];
        if (s <= lowCut) {
          continue;
        }

        final double t = ((s - lowCut) * invRange).clamp(0.0, 1.0);
        final double smooth = t * t * (3.0 - 2.0 * t);
        final int alpha = (smooth * origA).round().clamp(0, 255);
        if (alpha == 0) {
          continue;
        }

        if (alpha >= 16) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }

        switch (inkColor) {
          case SignatureInkColor.black:
            out[off] = 15;
            out[off + 1] = 23;
            out[off + 2] = 42;
            break;
          case SignatureInkColor.blue:
            out[off] = 16;
            out[off + 1] = 37;
            out[off + 2] = 122;
            break;
          case SignatureInkColor.original:
            final int bgOff = idx * 3;
            final double bgR = max(15.0, bgRgb[bgOff].toDouble());
            final double bgG = max(15.0, bgRgb[bgOff + 1].toDouble());
            final double bgB = max(15.0, bgRgb[bgOff + 2].toDouble());
            final double normR = (src[off] / bgR * 255.0).clamp(0.0, 255.0);
            final double normG = (src[off + 1] / bgG * 255.0).clamp(0.0, 255.0);
            final double normB = (src[off + 2] / bgB * 255.0).clamp(0.0, 255.0);
            out[off] = (normR * 0.88).round().clamp(0, 255);
            out[off + 1] = (normG * 0.88).round().clamp(0, 255);
            out[off + 2] = (normB * 0.88).round().clamp(0, 255);
            break;
        }
        out[off + 3] = alpha;
      }
    }

    if (autoTrim && maxX >= minX && maxY >= minY) {
      final int tLeft = max(0, minX - trimPadding);
      final int tTop = max(0, minY - trimPadding);
      final int tRight = min(w - 1, maxX + trimPadding);
      final int tBottom = min(h - 1, maxY + trimPadding);
      final int tW = tRight - tLeft + 1;
      final int tH = tBottom - tTop + 1;

      if (tW > 0 && tH > 0 && (tW != w || tH != h)) {
        final Uint8List trimmed = Uint8List(tW * tH * 4);
        for (int ty = 0; ty < tH; ty++) {
          final int srcStart = ((tTop + ty) * w + tLeft) * 4;
          final int dstStart = ty * tW * 4;
          trimmed.setRange(dstStart, dstStart + tW * 4, out, srcStart);
        }
        return CleanedRgbaResult(pixels: trimmed, width: tW, height: tH);
      }
    }

    return CleanedRgbaResult(pixels: out, width: w, height: h);
  }

  static double _computeOtsuThreshold(Int32List histogram, int total) {
    double sumAll = 0.0;
    for (int i = 0; i < 256; i++) {
      sumAll += i * histogram[i];
    }

    double sumB = 0.0;
    int weightB = 0;
    double maxVariance = -1.0;
    int bestThreshold = 32;

    for (int t = 0; t < 256; t++) {
      weightB += histogram[t];
      if (weightB == 0) continue;
      final int weightF = total - weightB;
      if (weightF == 0) break;

      sumB += t * histogram[t];
      final double meanB = sumB / weightB;
      final double meanF = (sumAll - sumB) / weightF;
      final double diff = meanB - meanF;
      final double variance = weightB.toDouble() * weightF.toDouble() * diff * diff;

      if (variance > maxVariance) {
        maxVariance = variance;
        bestThreshold = t;
      }
    }

    return bestThreshold / 255.0;
  }

  static void _boxBlurSeparable(Float32List data, int w, int h, int radius) {
    if (radius <= 0 || w <= 0 || h <= 0) return;
    final Float32List temp = Float32List(w * h);

    // Horizontal pass.
    for (int y = 0; y < h; y++) {
      final int row = y * w;
      double sum = 0.0;
      int count = 0;

      final int initEnd = min(w - 1, radius);
      for (int x = 0; x <= initEnd; x++) {
        sum += data[row + x];
        count++;
      }

      for (int x = 0; x < w; x++) {
        temp[row + x] = sum / count;
        final int removeIdx = x - radius;
        if (removeIdx >= 0) {
          sum -= data[row + removeIdx];
          count--;
        }
        final int addIdx = x + radius + 1;
        if (addIdx < w) {
          sum += data[row + addIdx];
          count++;
        }
      }
    }

    // Vertical pass.
    for (int x = 0; x < w; x++) {
      double sum = 0.0;
      int count = 0;

      final int initEnd = min(h - 1, radius);
      for (int y = 0; y <= initEnd; y++) {
        sum += temp[y * w + x];
        count++;
      }

      for (int y = 0; y < h; y++) {
        data[y * w + x] = sum / count;
        final int removeIdx = y - radius;
        if (removeIdx >= 0) {
          sum -= temp[removeIdx * w + x];
          count--;
        }
        final int addIdx = y + radius + 1;
        if (addIdx < h) {
          sum += temp[addIdx * w + x];
          count++;
        }
      }
    }
  }

  static void _maxDilateSeparable(Float32List data, int w, int h, int radius) {
    if (radius <= 0 || w <= 0 || h <= 0) return;
    final Float32List temp = Float32List(w * h);
    final Queue<int> deque = Queue<int>();

    // Horizontal pass using O(N) monotonic deque.
    for (int y = 0; y < h; y++) {
      final int row = y * w;
      deque.clear();

      int added = 0;
      final int initEnd = min(w, radius + 1);
      while (added < initEnd) {
        final double val = data[row + added];
        while (deque.isNotEmpty && data[row + deque.last] <= val) {
          deque.removeLast();
        }
        deque.addLast(added);
        added++;
      }

      for (int x = 0; x < w; x++) {
        final int winStart = x - radius;
        while (deque.isNotEmpty && deque.first < winStart) {
          deque.removeFirst();
        }
        temp[row + x] = data[row + deque.first];

        if (added < w) {
          final double val = data[row + added];
          while (deque.isNotEmpty && data[row + deque.last] <= val) {
            deque.removeLast();
          }
          deque.addLast(added);
          added++;
        }
      }
    }

    // Vertical pass using O(N) monotonic deque.
    for (int x = 0; x < w; x++) {
      deque.clear();

      int added = 0;
      final int initEnd = min(h, radius + 1);
      while (added < initEnd) {
        final double val = temp[added * w + x];
        while (deque.isNotEmpty && temp[deque.last * w + x] <= val) {
          deque.removeLast();
        }
        deque.addLast(added);
        added++;
      }

      for (int y = 0; y < h; y++) {
        final int winStart = y - radius;
        while (deque.isNotEmpty && deque.first < winStart) {
          deque.removeFirst();
        }
        data[y * w + x] = temp[deque.first * w + x];

        if (added < h) {
          final double val = temp[added * w + x];
          while (deque.isNotEmpty && temp[deque.last * w + x] <= val) {
            deque.removeLast();
          }
          deque.addLast(added);
          added++;
        }
      }
    }
  }

  static void _minErodeSeparable(Float32List data, int w, int h, int radius) {
    if (radius <= 0 || w <= 0 || h <= 0) return;
    final Float32List temp = Float32List(w * h);
    final Queue<int> deque = Queue<int>();

    // Horizontal pass using O(N) monotonic deque.
    for (int y = 0; y < h; y++) {
      final int row = y * w;
      deque.clear();

      int added = 0;
      final int initEnd = min(w, radius + 1);
      while (added < initEnd) {
        final double val = data[row + added];
        while (deque.isNotEmpty && data[row + deque.last] >= val) {
          deque.removeLast();
        }
        deque.addLast(added);
        added++;
      }

      for (int x = 0; x < w; x++) {
        final int winStart = x - radius;
        while (deque.isNotEmpty && deque.first < winStart) {
          deque.removeFirst();
        }
        temp[row + x] = data[row + deque.first];

        if (added < w) {
          final double val = data[row + added];
          while (deque.isNotEmpty && data[row + deque.last] >= val) {
            deque.removeLast();
          }
          deque.addLast(added);
          added++;
        }
      }
    }

    // Vertical pass using O(N) monotonic deque.
    for (int x = 0; x < w; x++) {
      deque.clear();

      int added = 0;
      final int initEnd = min(h, radius + 1);
      while (added < initEnd) {
        final double val = temp[added * w + x];
        while (deque.isNotEmpty && temp[deque.last * w + x] >= val) {
          deque.removeLast();
        }
        deque.addLast(added);
        added++;
      }

      for (int y = 0; y < h; y++) {
        final int winStart = y - radius;
        while (deque.isNotEmpty && deque.first < winStart) {
          deque.removeFirst();
        }
        data[y * w + x] = temp[deque.first * w + x];

        if (added < h) {
          final double val = temp[added * w + x];
          while (deque.isNotEmpty && temp[deque.last * w + x] >= val) {
            deque.removeLast();
          }
          deque.addLast(added);
          added++;
        }
      }
    }
  }
}

/// Top-level isolate entry point for `compute(...)`.
CleanedRgbaResult cleanSignatureRgbaIsolate(Map<String, dynamic> params) {
  final Uint8List fullRgba = params['fullRgba'] as Uint8List;
  final int fullWidth = params['fullWidth'] as int;
  final int fullHeight = params['fullHeight'] as int;
  final int cropLeft = params['cropLeft'] as int;
  final int cropTop = params['cropTop'] as int;
  final int cropRight = params['cropRight'] as int;
  final int cropBottom = params['cropBottom'] as int;
  final double fineTune = (params['fineTune'] as num?)?.toDouble() ?? 0.0;
  final int inkColorIndex = (params['inkColorIndex'] as int?) ?? 0;
  final bool autoTrim = (params['autoTrim'] as bool?) ?? true;
  final int bgGridMaxDim = (params['bgGridMaxDim'] as int?) ?? 200;

  final analysis = SignatureCleaner.analyzeCroppedRgba(
    fullRgba: fullRgba,
    fullWidth: fullWidth,
    fullHeight: fullHeight,
    cropLeft: cropLeft,
    cropTop: cropTop,
    cropRight: cropRight,
    cropBottom: cropBottom,
    bgGridMaxDim: bgGridMaxDim,
  );

  final inkColor = SignatureInkColor.values[
      inkColorIndex.clamp(0, SignatureInkColor.values.length - 1)];

  return SignatureCleaner.renderCleanedPixels(
    analysis,
    fineTune: fineTune,
    inkColor: inkColor,
    autoTrim: autoTrim,
  );
}
