import 'dart:io';
import 'dart:ui';

/// Result of mapping a viewport touch point onto a specific PDF page
/// in normalized (0.0..1.0) physical LTR page coordinates.
class PdfTouchTarget {
  /// 1-based page number.
  final int pageNumber;

  /// Normalized horizontal coordinate on the visual page (0.0 = left, 1.0 = right).
  final double rx;

  /// Normalized vertical coordinate on the visual page (0.0 = top, 1.0 = bottom).
  final double ry;

  const PdfTouchTarget({
    required this.pageNumber,
    required this.rx,
    required this.ry,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PdfTouchTarget &&
          other.pageNumber == pageNumber &&
          other.rx == rx &&
          other.ry == ry;

  @override
  int get hashCode => Object.hash(pageNumber, rx, ry);

  @override
  String toString() => 'PdfTouchTarget(page=$pageNumber, rx=$rx, ry=$ry)';
}

/// Computes the visual (screen-space, physical LTR) bounding [Rect] of page
/// [pageIndex] (0-based) inside the PDF viewer viewport.
///
/// Shared by both the floating signature overlay positioning (`_getPageStart`)
/// and long-press touch resolution (`resolvePdfTouchToPage`) so that placing a
/// signature at a touch point is the exact algebraic inverse of rendering it.
Rect? computePageVisualRect({
  required int pageIndex,
  required Size viewportSize,
  required List<Size> pageSizes,
  required List<int> pageRotations,
  required double zoomLevel,
  required Offset scrollOffset,
  double pageSpacing = 12.0,
}) {
  if (pageSizes.isEmpty ||
      pageIndex < 0 ||
      pageIndex >= pageSizes.length ||
      viewportSize.width <= 0 ||
      viewportSize.height <= 0) {
    return null;
  }

  final double safeZoom = zoomLevel > 0 ? zoomLevel : 1.0;
  final double wViewport = viewportSize.width;
  final double hViewport = viewportSize.height;

  double unzoomedCumulativeY = 0.0;
  double unzoomedTotalHeight = 0.0;
  double targetWUnzoomed = 0.0;
  double targetHUnzoomed = 0.0;

  for (int i = 0; i < pageSizes.length; i++) {
    final Size sz = pageSizes[i];
    final int rot = i < pageRotations.length ? pageRotations[i] : 0;
    final bool rotated90or270 = rot == 90 || rot == 270;
    final double wPdf = rotated90or270 ? sz.height : sz.width;
    final double hPdf = rotated90or270 ? sz.width : sz.height;
    if (wPdf <= 0 || hPdf <= 0) continue;

    final double fitScale = wViewport / wPdf;
    final double wUnzoomed = wPdf * fitScale;
    final double hUnzoomed = hPdf * fitScale;

    if (i < pageIndex) {
      unzoomedCumulativeY += hUnzoomed + pageSpacing;
    } else if (i == pageIndex) {
      targetWUnzoomed = wUnzoomed;
      targetHUnzoomed = hUnzoomed;
    }

    unzoomedTotalHeight += hUnzoomed;
    if (i < pageSizes.length - 1) {
      unzoomedTotalHeight += pageSpacing;
    }
  }

  if (targetWUnzoomed <= 0 || targetHUnzoomed <= 0) {
    return null;
  }

  final double wPageZoomed = targetWUnzoomed * safeZoom;
  final double hPageZoomed = targetHUnzoomed * safeZoom;
  final double totalZoomedHeight = unzoomedTotalHeight * safeZoom;

  final double xPageStart = wViewport > wPageZoomed
      ? (wViewport - wPageZoomed) / 2.0
      : -scrollOffset.dx * safeZoom;

  final double yPageStart = totalZoomedHeight < hViewport
      ? (hViewport - totalZoomedHeight) / 2.0 + unzoomedCumulativeY * safeZoom
      : (unzoomedCumulativeY - scrollOffset.dy) * safeZoom;

  return Rect.fromLTWH(xPageStart, yPageStart, wPageZoomed, hPageZoomed);
}

/// Resolves a physical LTR [localPosition] inside the PDF viewer viewport
/// to the containing PDF page (1-based) and normalized `(rx, ry)` coordinates.
///
/// Returns `null` if [pageSizes] is empty or the touch is outside all pages
/// (beyond a small edge tolerance on the vertical gap between pages).
PdfTouchTarget? resolvePdfTouchToPage({
  required Offset localPosition,
  required Size viewportSize,
  required List<Size> pageSizes,
  required List<int> pageRotations,
  required double zoomLevel,
  required Offset scrollOffset,
  double pageSpacing = 12.0,
}) {
  if (pageSizes.isEmpty ||
      viewportSize.width <= 0 ||
      viewportSize.height <= 0) {
    return null;
  }

  int? closestPageIndex;
  Rect? closestRect;
  double closestVerticalDistance = double.infinity;

  for (int i = 0; i < pageSizes.length; i++) {
    final Rect? rect = computePageVisualRect(
      pageIndex: i,
      viewportSize: viewportSize,
      pageSizes: pageSizes,
      pageRotations: pageRotations,
      zoomLevel: zoomLevel,
      scrollOffset: scrollOffset,
      pageSpacing: pageSpacing,
    );
    if (rect == null || rect.width <= 0 || rect.height <= 0) continue;

    final bool insideY =
        localPosition.dy >= rect.top && localPosition.dy <= rect.bottom;
    final bool insideX =
        localPosition.dx >= rect.left && localPosition.dx <= rect.right;

    if (insideX && insideY) {
      final double rx =
          ((localPosition.dx - rect.left) / rect.width).clamp(0.0, 1.0);
      final double ry =
          ((localPosition.dy - rect.top) / rect.height).clamp(0.0, 1.0);
      return PdfTouchTarget(pageNumber: i + 1, rx: rx, ry: ry);
    }

    if (insideX) {
      final double distY = localPosition.dy < rect.top
          ? rect.top - localPosition.dy
          : localPosition.dy - rect.bottom;
      if (distY < closestVerticalDistance) {
        closestVerticalDistance = distY;
        closestPageIndex = i;
        closestRect = rect;
      }
    }
  }

  // Allow snapping if the user long-pressed right on the narrow gap between pages
  final double maxGapSnap =
      (pageSpacing * (zoomLevel > 0 ? zoomLevel : 1.0)) + 8.0;
  if (closestPageIndex != null &&
      closestRect != null &&
      closestVerticalDistance <= maxGapSnap) {
    final double rx =
        ((localPosition.dx - closestRect.left) / closestRect.width)
            .clamp(0.0, 1.0);
    final double ry =
        ((localPosition.dy - closestRect.top) / closestRect.height)
            .clamp(0.0, 1.0);
    return PdfTouchTarget(
      pageNumber: closestPageIndex + 1,
      rx: rx,
      ry: ry,
    );
  }

  return null;
}

/// Sanitizes a user-entered document name into a safe filesystem base name
/// (without the `.pdf` extension). Returns an empty string if invalid.
String sanitizeDocumentBaseName(String raw) {
  String cleaned = raw.trim();
  // Strip any trailing .pdf extensions (case-insensitive, even repeated)
  final pdfSuffix = RegExp(r'(\.pdf)+$', caseSensitive: false);
  cleaned = cleaned.replaceAll(pdfSuffix, '').trim();

  // Remove filesystem-illegal characters and ASCII control characters
  cleaned = cleaned.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), ' ');
  // Collapse multiple whitespace into single space
  cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Strip leading/trailing dots which can create hidden files or invalid names
  cleaned = cleaned.replaceAll(RegExp(r'^\.+|\.+$'), '').trim();

  if (cleaned.isEmpty) return '';
  if (cleaned.length > 120) {
    cleaned = cleaned.substring(0, 120).trim();
  }
  return cleaned;
}

/// Ensures [name] ends with `.pdf` without duplicating the extension.
String ensurePdfExtension(String name) {
  final base = sanitizeDocumentBaseName(name);
  if (base.isEmpty) return 'document.pdf';
  return '$base.pdf';
}

/// Computes a collision-free file path inside [archiveDir] for [baseName].
/// If `baseName.pdf` is already taken by another file (different from [currentPath]),
/// appends ` (2)`, ` (3)`, etc. to avoid overwriting an existing document.
Future<String> resolveUniqueArchiveFilePath(
  Directory archiveDir,
  String baseName, {
  String? currentPath,
}) async {
  final safeBase = sanitizeDocumentBaseName(baseName);
  final effectiveBase = safeBase.isEmpty ? 'document' : safeBase;
  final sep = Platform.pathSeparator;
  final normalizedCurrent = currentPath != null ? File(currentPath).path : null;

  String candidate = '${archiveDir.path}$sep$effectiveBase.pdf';
  if (normalizedCurrent != null && candidate == normalizedCurrent) {
    return candidate;
  }
  if (!await File(candidate).exists()) {
    return candidate;
  }

  for (int suffix = 2; suffix < 10000; suffix++) {
    candidate = '${archiveDir.path}$sep$effectiveBase ($suffix).pdf';
    if (normalizedCurrent != null && candidate == normalizedCurrent) {
      return candidate;
    }
    if (!await File(candidate).exists()) {
      return candidate;
    }
  }

  final ts = DateTime.now().millisecondsSinceEpoch;
  return '${archiveDir.path}$sep${effectiveBase}_$ts.pdf';
}
