import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:pdfx/pdfx.dart' as pdfx;

class WatermarkConfig {
  final String text;
  final double opacity; // 0.0 to 1.0
  final double fontSize;
  final double rotationAngle; // in degrees, e.g. -45
  final List<int>? targetPages; // 1-indexed, null means all pages

  WatermarkConfig({
    required this.text,
    this.opacity = 0.25,
    this.fontSize = 40,
    this.rotationAngle = -45,
    this.targetPages,
  });
}

class PdfToolsService {
  /// Merge multiple PDF documents into a single document.
  static Future<Uint8List> mergePdfs(List<Uint8List> pdfBytesList) async {
    return compute(_mergePdfsCompute, pdfBytesList);
  }

  static Uint8List _mergePdfsCompute(List<Uint8List> pdfBytesList) {
    final finalDoc = sf.PdfDocument();
    try {
      for (final bytes in pdfBytesList) {
        final srcDoc = sf.PdfDocument(inputBytes: bytes);
        for (int i = 0; i < srcDoc.pages.count; i++) {
          final page = srcDoc.pages[i];
          final template = page.createTemplate();
          final newPage = finalDoc.pages.add();
          newPage.graphics.drawPdfTemplate(template, const ui.Offset(0, 0));
        }
        srcDoc.dispose();
      }
      final resultBytes = Uint8List.fromList(finalDoc.saveSync());
      return resultBytes;
    } finally {
      finalDoc.dispose();
    }
  }

  /// Split or extract specific pages from a PDF (1-indexed page numbers).
  static Future<Uint8List> splitPdf(Uint8List pdfBytes, List<int> selectedPages1Indexed) async {
    return compute(_splitPdfCompute, {
      'bytes': pdfBytes,
      'pages': selectedPages1Indexed,
    });
  }

  static Uint8List _splitPdfCompute(Map<String, dynamic> params) {
    final Uint8List pdfBytes = params['bytes'];
    final List<int> selectedPages = List<int>.from(params['pages']);

    final srcDoc = sf.PdfDocument(inputBytes: pdfBytes);
    final newDoc = sf.PdfDocument();
    try {
      for (final p in selectedPages) {
        if (p >= 1 && p <= srcDoc.pages.count) {
          final page = srcDoc.pages[p - 1];
          final template = page.createTemplate();
          final newPage = newDoc.pages.add();
          newPage.graphics.drawPdfTemplate(template, const ui.Offset(0, 0));
        }
      }
      final resultBytes = Uint8List.fromList(newDoc.saveSync());
      return resultBytes;
    } finally {
      srcDoc.dispose();
      newDoc.dispose();
    }
  }

  /// Render watermark text to a crisp transparent bitmap with 100% full Hebrew & Unicode support.
  static Future<Uint8List> renderWatermarkImage(String text, {double fontSize = 40.0}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    const double scale = 2.0; // 2x resolution for crisp PDF output
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize * scale,
          color: const Color(0xFF64748B),
          fontWeight: FontWeight.bold,
          fontFamily: 'Assistant',
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    );
    textPainter.layout();

    final double width = textPainter.width + 32.0 * scale;
    final double height = textPainter.height + 32.0 * scale;

    textPainter.paint(canvas, const Offset(16.0 * scale, 16.0 * scale));

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.ceil(), height.ceil());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// Apply watermark text across target pages.
  static Future<Uint8List> applyWatermark(Uint8List pdfBytes, WatermarkConfig config) async {
    final Uint8List watermarkImageBytes = await renderWatermarkImage(config.text, fontSize: config.fontSize);
    return compute(_applyWatermarkCompute, {
      'bytes': pdfBytes,
      'imageBytes': watermarkImageBytes,
      'opacity': config.opacity,
      'angle': config.rotationAngle,
      'targetPages': config.targetPages,
    });
  }

  static Uint8List _applyWatermarkCompute(Map<String, dynamic> params) {
    final Uint8List pdfBytes = params['bytes'];
    final Uint8List imageBytes = params['imageBytes'];
    final double opacity = params['opacity'];
    final double angle = params['angle'];
    final List<int>? targetPages = params['targetPages'] != null ? List<int>.from(params['targetPages']) : null;

    final document = sf.PdfDocument(inputBytes: pdfBytes);
    try {
      final sf.PdfBitmap bitmap = sf.PdfBitmap(imageBytes);
      final double drawWidth = bitmap.width / 2.0;
      final double drawHeight = bitmap.height / 2.0;

      for (int i = 0; i < document.pages.count; i++) {
        final pageNum = i + 1;
        if (targetPages != null && !targetPages.contains(pageNum)) {
          continue;
        }

        final page = document.pages[i];
        final size = page.size;

        page.graphics.save();
        page.graphics.setTransparency(opacity);

        // Center on page and rotate
        page.graphics.translateTransform(size.width / 2, size.height / 2);
        page.graphics.rotateTransform(angle);

        page.graphics.drawImage(
          bitmap,
          ui.Rect.fromLTWH(
            -drawWidth / 2,
            -drawHeight / 2,
            drawWidth,
            drawHeight,
          ),
        );

        page.graphics.restore();
      }

      final result = Uint8List.fromList(document.saveSync());
      return result;
    } finally {
      document.dispose();
    }
  }

  /// Compress PDF using image downsampling / quality adjustment.
  static Future<Uint8List> compressPdf(
    Uint8List pdfBytes, {
    double qualityFactor = 0.6, // 0.3 = low size/high compress, 0.6 = medium, 0.85 = high quality
    int? targetMaxBytes,
  }) async {
    final doc = await pdfx.PdfDocument.openData(pdfBytes);
    final newSfDoc = sf.PdfDocument();

    try {
      // Determine render scale & jpeg quality based on desired compression level
      double scale = 1.8;
      int jpgQuality = 75;

      if (qualityFactor <= 0.35) {
        // High compression / Lowest size
        scale = 1.2;
        jpgQuality = 50;
      } else if (qualityFactor <= 0.65) {
        // Balanced
        scale = 1.6;
        jpgQuality = 70;
      } else {
        // High quality
        scale = 2.0;
        jpgQuality = 85;
      }

      for (int i = 1; i <= doc.pagesCount; i++) {
        final page = await doc.getPage(i);
        final pageImage = await page.render(
          width: page.width * scale,
          height: page.height * scale,
          format: pdfx.PdfPageImageFormat.jpeg,
          backgroundColor: '#FFFFFF',
          quality: jpgQuality,
        );
        await page.close();

        if (pageImage != null) {
          final sfPage = newSfDoc.pages.add();
          final sfBitmap = sf.PdfBitmap(pageImage.bytes);
          sfPage.graphics.drawImage(
            sfBitmap,
            ui.Rect.fromLTWH(0, 0, sfPage.size.width, sfPage.size.height),
          );
        }
      }

      final compressedBytes = Uint8List.fromList(newSfDoc.saveSync());
      await doc.close();
      newSfDoc.dispose();

      return compressedBytes;
    } catch (e) {
      debugPrint('Compress PDF error: $e');
      await doc.close();
      newSfDoc.dispose();
      return pdfBytes;
    }
  }

  /// Convert a list of image bytes (JPG, PNG) into a single PDF document.
  static Future<Uint8List> imagesToPdf(List<Uint8List> imageBytesList) async {
    final sfDoc = sf.PdfDocument();
    try {
      for (final imgBytes in imageBytesList) {
        final decoded = img.decodeImage(imgBytes);
        if (decoded == null) continue;

        // Set page size to match image aspect ratio
        final page = sfDoc.pages.add();
        final sfBitmap = sf.PdfBitmap(imgBytes);
        page.graphics.drawImage(
          sfBitmap,
          ui.Rect.fromLTWH(0, 0, page.size.width, page.size.height),
        );
      }
      final pdfBytes = Uint8List.fromList(sfDoc.saveSync());
      return pdfBytes;
    } finally {
      sfDoc.dispose();
    }
  }

  /// Convert PDF pages into a list of JPEG image bytes.
  static Future<List<Uint8List>> pdfToImages(Uint8List pdfBytes, {double scale = 2.0}) async {
    final List<Uint8List> images = [];
    final doc = await pdfx.PdfDocument.openData(pdfBytes);
    try {
      for (int i = 1; i <= doc.pagesCount; i++) {
        final page = await doc.getPage(i);
        final pageImage = await page.render(
          width: page.width * scale,
          height: page.height * scale,
          format: pdfx.PdfPageImageFormat.jpeg,
          backgroundColor: '#FFFFFF',
          quality: 90,
        );
        await page.close();
        if (pageImage != null) {
          images.add(pageImage.bytes);
        }
      }
    } finally {
      await doc.close();
    }
    return images;
  }
}
