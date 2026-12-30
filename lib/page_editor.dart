import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:pdfx/pdfx.dart' as pdfx;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'app_theme.dart';
import 'document_scan_editor.dart';
import 'main.dart';
import 'premium_paywall.dart';

/// Immutable scan editing metadata preserved per PDF page during the editing
/// session so users can re-open crop/corner/filter editing losslessly even
/// after confirming the document into [EditorScreen].
class PageScanMetadata {
  final Uint8List originalBytes;
  final List<Offset> corners;
  final String filter;
  final int rotation;

  const PageScanMetadata({
    required this.originalBytes,
    required this.corners,
    required this.filter,
    required this.rotation,
  });

  PageScanMetadata copyWith({
    Uint8List? originalBytes,
    List<Offset>? corners,
    String? filter,
    int? rotation,
  }) {
    return PageScanMetadata(
      originalBytes: originalBytes ?? this.originalBytes,
      corners: corners ?? this.corners,
      filter: filter ?? this.filter,
      rotation: rotation ?? this.rotation,
    );
  }
}

/// Return value of [PageEditorScreen] carrying both the compiled PDF bytes and
/// the aligned per-page [PageScanMetadata] list for retroactive re-editing.
class PageEditorResult {
  final Uint8List pdfBytes;
  final List<PageScanMetadata?> pageScanMetadata;

  const PageEditorResult({
    required this.pdfBytes,
    required this.pageScanMetadata,
  });
}

class PageItem {
  final int originalIndex; // -1 if newly added or re-rendered from scan editor
  int rotationDegrees; // 0, 90, 180, 270 relative to original
  final bool isBlank;
  Uint8List? imageBytes;
  final Size size;

  // Retroactive scanning metadata
  final Uint8List? scanOriginalBytes;
  List<Offset>? scanCorners;
  String? scanFilter;
  int? scanRotation;

  PageItem({
    required this.originalIndex,
    this.rotationDegrees = 0,
    this.isBlank = false,
    this.imageBytes,
    required this.size,
    this.scanOriginalBytes,
    this.scanCorners,
    this.scanFilter,
    this.scanRotation,
  });
}

class PageEditorScreen extends StatefulWidget {
  final Uint8List pdfBytes;
  final bool isPro;
  final List<Uint8List>? initialSharedImages;
  final List<PageScanMetadata?>? initialPageScanMetadata;

  const PageEditorScreen({
    super.key,
    required this.pdfBytes,
    required this.isPro,
    this.initialSharedImages,
    this.initialPageScanMetadata,
  });

  @override
  State<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends State<PageEditorScreen> {
  bool _isLoading = true;
  List<PageItem> _pages = [];
  late sf.PdfDocument _originalDoc;
  List<Uint8List?> _pageThumbnails = [];

  static Uint8List _capSourceImageIsolate(Uint8List bytes) {
    try {
      img.Image? decoded = img.decodeImage(bytes);
      if (decoded == null) return bytes;
      decoded = img.bakeOrientation(decoded);
      const int maxDim = 2400;
      if (decoded.width <= maxDim && decoded.height <= maxDim) {
        // Still re-encode only if EXIF orientation needed baking
        return Uint8List.fromList(img.encodeJpg(decoded, quality: 90));
      }
      final img.Image resized = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: maxDim)
          : img.copyResize(decoded, height: maxDim);
      return Uint8List.fromList(img.encodeJpg(resized, quality: 88));
    } catch (_) {
      return bytes;
    }
  }

  File _getFileFromPath(String path) {
    if (path.startsWith('file://')) {
      return File.fromUri(Uri.parse(path));
    }
    return File(path);
  }

  Future<String> _resolvePath(String path) async {
    if (path.startsWith('content://')) {
      try {
        const channel = MethodChannel('com.freesignpdf.app/intent');
        final String? resolvedPath =
            await channel.invokeMethod('resolveContentUri', {'uri': path});
        if (resolvedPath != null) {
          return resolvedPath;
        }
      } catch (e) {
        debugPrint('Error resolving content URI: $e');
      }
    } else if (path.startsWith('file://')) {
      try {
        return Uri.parse(path).toFilePath();
      } catch (e) {
        debugPrint('Error parsing file URI: $e');
      }
    }
    return path;
  }

  @override
  void initState() {
    super.initState();
    _loadPdfData();
  }

  Future<void> _loadPdfData() async {
    try {
      if (widget.initialSharedImages != null &&
          widget.initialSharedImages!.isNotEmpty) {
        // Initialize to empty document to avoid LateInitializationError during dispose
        _originalDoc = sf.PdfDocument();
        final List<PageItem> items = [];
        for (int i = 0; i < widget.initialSharedImages!.length; i++) {
          final rawBytes = widget.initialSharedImages![i];
          // Normalize EXIF orientation and cap huge camera images at 2400px for low RAM usage
          final bytes = await compute(_capSourceImageIsolate, rawBytes);

          // 1. Detect corners automatically
          final corners = await DocumentScanEditorScreen.detectCorners(bytes);

          // 2. Process image with default enhancement filter
          final processedBytes = await DocumentScanEditorScreen.processImage(
            bytes: bytes,
            rotation: 0,
            filter: 'enhanced',
            corners: corners,
          );

          final sf.PdfBitmap bitmap = sf.PdfBitmap(processedBytes);
          final double imgW = bitmap.width.toDouble();
          final double imgH = bitmap.height.toDouble();
          final Size pageSize = (imgW > imgH)
              ? const Size(842, 595)
              : const Size(595, 842);

          items.add(PageItem(
            originalIndex: -1,
            imageBytes: processedBytes,
            size: pageSize,
            scanOriginalBytes: bytes,
            scanCorners: corners,
            scanFilter: 'enhanced',
            scanRotation: 0,
          ));
        }
        if (mounted) {
          setState(() {
            _pages = items;
            _isLoading = false;
          });
        }
        return;
      }

      _originalDoc = sf.PdfDocument(inputBytes: widget.pdfBytes);
      final List<PageItem> items = [];
      final initialMeta = widget.initialPageScanMetadata;
      for (int i = 0; i < _originalDoc.pages.count; i++) {
        final page = _originalDoc.pages[i];
        final PageScanMetadata? meta =
            (initialMeta != null && i < initialMeta.length)
                ? initialMeta[i]
                : null;
        items.add(PageItem(
          originalIndex: i,
          size: Size(page.size.width, page.size.height),
          rotationDegrees: 0,
          scanOriginalBytes: meta?.originalBytes,
          scanCorners: meta != null ? List<Offset>.from(meta.corners) : null,
          scanFilter: meta?.filter,
          scanRotation: meta?.rotation,
        ));
      }
      if (mounted) {
        setState(() {
          _pages = items;
          _pageThumbnails = List.filled(_originalDoc.pages.count, null);
          _isLoading = false;
        });
      }
      _renderThumbnails();
    } catch (e) {
      debugPrint('Error loading PDF in page editor: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading document: $e')),
        );
        Navigator.pop(context);
      }
    }
  }

  Future<void> _renderThumbnails() async {
    try {
      final pdfxDoc = await pdfx.PdfDocument.openData(widget.pdfBytes);
      for (int i = 0; i < _originalDoc.pages.count; i++) {
        final page = await pdfxDoc.getPage(i + 1);
        final pageImage = await page.render(
          width: page.width * 1.5,
          height: page.height * 1.5,
          format: pdfx.PdfPageImageFormat.png,
        );
        await page.close();
        if (mounted) {
          setState(() {
            _pageThumbnails[i] = pageImage?.bytes;
          });
        }
      }
      await pdfxDoc.close();
    } catch (e) {
      debugPrint('Error rendering thumbnails: $e');
    }
  }

  /// Renders a single PDF page from [widget.pdfBytes] at high resolution so
  /// any existing PDF page can be cropped, deskewed, filtered, and rotated
  /// inside [DocumentScanEditorScreen].
  Future<Uint8List?> _renderHighResPdfPage(int originalIndex) async {
    pdfx.PdfDocument? pdfxDoc;
    try {
      pdfxDoc = await pdfx.PdfDocument.openData(widget.pdfBytes);
      final page = await pdfxDoc.getPage(originalIndex + 1);
      final double maxSide = math.max(page.width, page.height);
      final double scale =
          maxSide > 0 ? math.min(2.5, 1800.0 / maxSide) : 2.0;
      final pageImage = await page.render(
        width: (page.width * scale).roundToDouble(),
        height: (page.height * scale).roundToDouble(),
        format: pdfx.PdfPageImageFormat.png,
        backgroundColor: '#FFFFFF',
      );
      await page.close();
      return pageImage?.bytes;
    } catch (e) {
      debugPrint('Error rendering high-res page $originalIndex: $e');
      return null;
    } finally {
      try {
        await pdfxDoc?.close();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    try {
      _originalDoc.dispose();
    } catch (_) {}
    super.dispose();
  }

  // Rotate a page by 90 degrees clockwise
  void _rotatePageClockwise(int index) {
    setState(() {
      _pages[index].rotationDegrees =
          (_pages[index].rotationDegrees + 90) % 360;
    });
  }

  // Rotate a page by 90 degrees counter-clockwise
  void _rotatePageCounterClockwise(int index) {
    setState(() {
      _pages[index].rotationDegrees =
          (_pages[index].rotationDegrees - 90 + 360) % 360;
    });
  }

  // Delete page at index
  void _deletePage(int index) {
    setState(() {
      _pages.removeAt(index);
    });
  }

  // Add a blank A4 page at a specific index
  void _addBlankPage(int index) {
    setState(() {
      _pages.insert(
        index,
        PageItem(
          originalIndex: -1,
          isBlank: true,
          size: const Size(595, 842), // Standard A4 points
        ),
      );
    });
  }

  // Scan one or more new pages via native flutter_doc_scanner (PDF mode)
  Future<void> _scanNewPages(int insertIndex) async {
    if (!widget.isPro) {
      PremiumPaywall.show(context);
      return;
    }

    try {
      // Use PDF scanning mode for reliable results on Android
      final PdfScanResult? result =
          await FlutterDocScanner().getScannedDocumentAsPdf(
        page: 20,
      );
      if (result == null) return;

      debugPrint('SCANNER PDF URI IN EDITOR: ${result.pdfUri}');

      // Resolve the content:// URI to a local file path
      final String resolvedPath = await _resolvePath(result.pdfUri);
      final File pdfFile = _getFileFromPath(resolvedPath);
      final bool exists = await pdfFile.exists();
      debugPrint('Resolved editor PDF path: ${pdfFile.path}, exists: $exists');

      if (!exists) {
        debugPrint('Warning: scanned PDF not found');
        return;
      }

      final Uint8List pdfBytes = await pdfFile.readAsBytes();
      debugPrint('Read ${pdfBytes.length} bytes from scanned PDF in editor');

      // Open the scanned PDF and render each page as an image
      final pdfxDoc = await pdfx.PdfDocument.openData(pdfBytes);
      final int pageCount = pdfxDoc.pagesCount;
      debugPrint('Scanned PDF has $pageCount pages');

      final List<PageItem> newItems = [];
      for (int i = 1; i <= pageCount; i++) {
        try {
          final pdfxPage = await pdfxDoc.getPage(i);
          final double pgW = pdfxPage.width;
          final double pgH = pdfxPage.height;

          // Render at 2x for quality
          final pageImage = await pdfxPage.render(
            width: pgW * 2,
            height: pgH * 2,
            format: pdfx.PdfPageImageFormat.png,
          );
          await pdfxPage.close();

          if (pageImage?.bytes != null) {
            final Uint8List imgBytes = pageImage!.bytes;
            final Size pageSize = (pgW > pgH)
                ? const Size(842, 595)
                : const Size(595, 842);

            newItems.add(PageItem(
              originalIndex: -1,
              imageBytes: imgBytes,
              size: pageSize,
              scanOriginalBytes: imgBytes,
              scanCorners: const [
                Offset(0.0, 0.0),
                Offset(1.0, 0.0),
                Offset(0.0, 1.0),
                Offset(1.0, 1.0),
              ],
              scanFilter: 'original',
              scanRotation: 0,
            ));
            debugPrint(
                'Added page $i from scanned PDF (${imgBytes.length} bytes)');
          }
        } catch (pageErr) {
          debugPrint('Error rendering page $i: $pageErr');
        }
      }
      await pdfxDoc.close();

      if (newItems.isNotEmpty && mounted) {
        setState(() {
          for (int i = 0; i < newItems.length; i++) {
            _pages.insert(insertIndex + i, newItems[i]);
          }
        });
      }
    } catch (e, stack) {
      debugPrint('Error scanning pages: $e\n$stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('שגיאה בסריקה: $e')),
        );
      }
    }
  }

  // Pick and add image page from gallery
  Future<void> _addImagePage(int index, ImageSource source) async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: source,
      maxWidth: 1800,
      maxHeight: 2400,
    );
    if (image != null) {
      final rawBytes = await image.readAsBytes();
      final bytes = await compute(_capSourceImageIsolate, rawBytes);
      if (!mounted) return;

      // Navigate to the DocumentScanEditorScreen to crop/enhance
      final ScanEditorResult? result = await Navigator.push<ScanEditorResult>(
        context,
        MaterialPageRoute(
          builder: (context) => DocumentScanEditorScreen(imageBytes: bytes),
        ),
      );

      if (result != null) {
        if (!mounted) return;
        final sf.PdfBitmap bitmap = sf.PdfBitmap(result.processedBytes);
        final double imgW = bitmap.width.toDouble();
        final double imgH = bitmap.height.toDouble();
        final Size pageSize = (imgW > imgH)
            ? const Size(842, 595)
            : const Size(595, 842);

        setState(() {
          _pages.insert(
            index,
            PageItem(
              originalIndex: -1,
              imageBytes: result.processedBytes,
              size: pageSize,
              scanOriginalBytes: result.originalBytes,
              scanCorners: result.corners,
              scanFilter: result.filter,
              scanRotation: result.rotation,
            ),
          );
        });
      }
    }
  }

  /// Opens [DocumentScanEditorScreen] for ANY non-blank page:
  /// - If [item.scanOriginalBytes] exists: lossless retroactive edit on original photo.
  /// - Otherwise (existing PDF page or annotated page): renders the PDF page at
  ///   high resolution via `pdfx` so full corner/crop/filter/rotation editing works.
  Future<void> _openRetroactiveScanEditor(int index, PageItem item) async {
    if (item.isBlank) return;

    Uint8List? sourceBytes = item.scanOriginalBytes;
    List<Offset>? initialCorners = item.scanCorners;
    String? initialFilter = item.scanFilter;
    int initialRotation = ((item.scanRotation ?? 0) + item.rotationDegrees) % 360;

    if (sourceBytes == null) {
      if (item.imageBytes != null) {
        sourceBytes = item.imageBytes;
        initialCorners ??= const [
          Offset(0.0, 0.0),
          Offset(1.0, 0.0),
          Offset(0.0, 1.0),
          Offset(1.0, 1.0),
        ];
        initialFilter ??= 'original';
        initialRotation = item.rotationDegrees % 360;
      } else if (item.originalIndex != -1) {
        setState(() => _isLoading = true);
        sourceBytes = await _renderHighResPdfPage(item.originalIndex);
        if (mounted) setState(() => _isLoading = false);
        if (sourceBytes == null || !mounted) return;
        // pdfx already applies the PDF page's native /Rotate metadata when rendering,
        // so pass only any extra unsaved PageEditor rotationDegrees.
        initialCorners = const [
          Offset(0.0, 0.0),
          Offset(1.0, 0.0),
          Offset(0.0, 1.0),
          Offset(1.0, 1.0),
        ];
        initialFilter = 'original';
        initialRotation = item.rotationDegrees % 360;
      } else {
        return;
      }
    }

    if (!mounted) return;
    final ScanEditorResult? result = await Navigator.push<ScanEditorResult>(
      context,
      MaterialPageRoute(
        builder: (context) => DocumentScanEditorScreen(
          imageBytes: sourceBytes!,
          initialCorners: initialCorners,
          initialFilter: initialFilter,
          initialRotation: initialRotation,
        ),
      ),
    );

    if (result != null && mounted) {
      final sf.PdfBitmap bitmap = sf.PdfBitmap(result.processedBytes);
      final double imgW = bitmap.width.toDouble();
      final double imgH = bitmap.height.toDouble();
      final Size pageSize = (imgW > imgH)
          ? const Size(842, 595)
          : const Size(595, 842);

      setState(() {
        // Set originalIndex: -1 and rotationDegrees: 0 because the new rasterized
        // processedBytes already include all rotation & crop — prevents double-rotation!
        _pages[index] = PageItem(
          originalIndex: -1,
          rotationDegrees: 0,
          isBlank: false,
          imageBytes: result.processedBytes,
          size: pageSize,
          scanOriginalBytes: result.originalBytes,
          scanCorners: result.corners,
          scanFilter: result.filter,
          scanRotation: result.rotation,
        );
      });
    }
  }

  // Helper to compile edits and save
  Future<void> _saveChanges() async {
    if (_pages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot save empty document.')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final sf.PdfDocument targetDoc = sf.PdfDocument();
      final List<PageScanMetadata?> outMetadata = [];

      for (final item in _pages) {
        final section = targetDoc.sections!.add();
        section.pageSettings.margins.all = 0;

        final double width = item.size.width;
        final double height = item.size.height;
        final double minDim = width < height ? width : height;
        final double maxDim = width > height ? width : height;
        section.pageSettings.size = Size(minDim, maxDim);

        if (width > height) {
          section.pageSettings.orientation = sf.PdfPageOrientation.landscape;
        } else {
          section.pageSettings.orientation = sf.PdfPageOrientation.portrait;
        }

        // Calculate rotation BEFORE adding the page to section
        final sf.PdfPageRotateAngle initialRotation = (item.originalIndex != -1)
            ? _originalDoc.pages[item.originalIndex].rotation
            : sf.PdfPageRotateAngle.rotateAngle0;

        sf.PdfPageRotateAngle finalRotation = initialRotation;
        if (item.rotationDegrees != 0) {
          finalRotation = _addRotation(initialRotation, item.rotationDegrees);
        }

        // Set section rotation BEFORE adding page
        section.pageSettings.rotate = finalRotation;

        sf.PdfPage page = section.pages.add();

        if (item.isBlank) {
          // Empty page
        } else if (item.imageBytes != null) {
          final sf.PdfBitmap bitmap = sf.PdfBitmap(item.imageBytes!);
          page.graphics.drawImage(
            bitmap,
            Rect.fromLTWH(
                0, 0, page.getClientSize().width, page.getClientSize().height),
          );
        } else {
          final sourcePage = _originalDoc.pages[item.originalIndex];
          final template = sourcePage.createTemplate();
          page.graphics.drawPdfTemplate(template, Offset.zero, sourcePage.size);
        }

        // Preserve scan metadata for retroactive re-editing in EditorScreen
        if (!item.isBlank && item.scanOriginalBytes != null) {
          final int combinedRotation =
              ((item.scanRotation ?? 0) + item.rotationDegrees) % 360;
          outMetadata.add(PageScanMetadata(
            originalBytes: item.scanOriginalBytes!,
            corners: List<Offset>.from(
              item.scanCorners ??
                  const [
                    Offset(0.0, 0.0),
                    Offset(1.0, 0.0),
                    Offset(0.0, 1.0),
                    Offset(1.0, 1.0),
                  ],
            ),
            filter: item.scanFilter ?? 'original',
            rotation: combinedRotation,
          ));
        } else {
          outMetadata.add(null);
        }
      }

      final List<int> savedBytes = targetDoc.saveSync();
      targetDoc.dispose();

      if (mounted) {
        Navigator.pop(
          context,
          PageEditorResult(
            pdfBytes: Uint8List.fromList(savedBytes),
            pageScanMetadata: outMetadata,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error saving page edits: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving changes: $e')),
        );
      }
    }
  }

  sf.PdfPageRotateAngle _addRotation(
      sf.PdfPageRotateAngle current, int degrees) {
    int currentDegrees = 0;
    switch (current) {
      case sf.PdfPageRotateAngle.rotateAngle0:
        currentDegrees = 0;
        break;
      case sf.PdfPageRotateAngle.rotateAngle90:
        currentDegrees = 90;
        break;
      case sf.PdfPageRotateAngle.rotateAngle180:
        currentDegrees = 180;
        break;
      case sf.PdfPageRotateAngle.rotateAngle270:
        currentDegrees = 270;
        break;
    }
    int finalDegrees = (currentDegrees + degrees) % 360;
    switch (finalDegrees) {
      case 90:
        return sf.PdfPageRotateAngle.rotateAngle90;
      case 180:
        return sf.PdfPageRotateAngle.rotateAngle180;
      case 270:
        return sf.PdfPageRotateAngle.rotateAngle270;
      default:
        return sf.PdfPageRotateAngle.rotateAngle0;
    }
  }

  void _showAddPageOptions(int index) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Directionality(
        textDirection:
            appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.note_add_outlined),
                title: Text(getStr('insert_blank')),
                onTap: () {
                  Navigator.pop(context);
                  _addBlankPage(index);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: Text(getStr('scan_page')),
                onTap: () {
                  Navigator.pop(context);
                  _scanNewPages(index);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(getStr('gallery')),
                onTap: () {
                  Navigator.pop(context);
                  _addImagePage(index, ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPageCard(int index, PageItem item) {
    final bool isLandscape = (item.size.width > item.size.height);
    final int displayRotation = item.rotationDegrees;
    final bool isEffectivelyLandscape =
        (displayRotation == 90 || displayRotation == 270)
            ? !isLandscape
            : isLandscape;

    Widget previewWidget;
    if (item.isBlank) {
      previewWidget = Container(
        color: Colors.white,
        child: Center(
          child: Icon(
            Icons.insert_drive_file_outlined,
            size: 32,
            color: Colors.grey[400],
          ),
        ),
      );
    } else if (item.imageBytes != null) {
      previewWidget = Image.memory(
        item.imageBytes!,
        fit: BoxFit.contain,
      );
    } else if (item.originalIndex != -1 &&
        item.originalIndex < _pageThumbnails.length &&
        _pageThumbnails[item.originalIndex] != null) {
      previewWidget = Image.memory(
        _pageThumbnails[item.originalIndex]!,
        fit: BoxFit.contain,
      );
    } else {
      previewWidget = Container(
        color: Colors.grey[100],
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final c = AppColors.of(context);
    return Card(
      key: ValueKey(item),
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: c.border, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 8.0),
        child: Row(
          children: [
            // 1. Drag Handle
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
                child: Icon(Icons.drag_indicator, color: c.textSecondary),
              ),
            ),
            // 2. Thumbnail
            SizedBox(
              width: 58,
              height: 78,
              child: Center(
                child: AspectRatio(
                  aspectRatio: isEffectivelyLandscape ? 1.414 : 0.707,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: c.border),
                    ),
                    child: RotatedBox(
                      quarterTurns: item.rotationDegrees ~/ 90,
                      child: previewWidget,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // 3. Info + Action buttons stacked cleanly to prevent narrow-screen overflow
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${getStr('page_indicator_simple')} ${index + 1}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: c.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (item.isBlank)
                        Text(
                          getStr('insert_blank'),
                          style:
                              TextStyle(color: c.textSecondary, fontSize: 11.5),
                        )
                      else if (item.scanOriginalBytes != null ||
                          item.imageBytes != null)
                        Text(
                          getStr('scan_page'),
                          style:
                              TextStyle(color: c.textSecondary, fontSize: 11.5),
                        )
                      else if (isLandscape)
                        Text(
                          appLanguage.value == 'he'
                              ? 'לרוחב'
                              : 'Landscape',
                          style:
                              TextStyle(color: c.textSecondary, fontSize: 11.5),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  // 4. Full action buttons (always includes crop/corners/filters on non-blank pages)
                  Wrap(
                    spacing: 2,
                    children: [
                      if (!item.isBlank)
                        IconButton(
                          icon: Icon(Icons.crop_rounded,
                              size: 20, color: c.brandPrimary),
                          constraints: const BoxConstraints(
                              minWidth: 44, minHeight: 44),
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              _openRetroactiveScanEditor(index, item),
                          tooltip: getStr('edit_scan_page'),
                        ),
                      IconButton(
                        icon: Icon(Icons.rotate_left_rounded,
                            size: 20, color: c.textPrimary),
                        constraints:
                            const BoxConstraints(minWidth: 44, minHeight: 44),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _rotatePageCounterClockwise(index),
                        tooltip: getStr('rotate_counter'),
                      ),
                      IconButton(
                        icon: Icon(Icons.rotate_right_rounded,
                            size: 20, color: c.textPrimary),
                        constraints:
                            const BoxConstraints(minWidth: 44, minHeight: 44),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _rotatePageClockwise(index),
                        tooltip: getStr('rotate_clockwise'),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 20, color: c.danger),
                        constraints:
                            const BoxConstraints(minWidth: 44, minHeight: 44),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deletePage(index),
                        tooltip: getStr('delete_page'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _proxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final double animValue = Curves.easeInOut.transform(animation.value);
        final double scale = 1.0 + animValue * 0.03;
        return Transform.scale(
          scale: scale,
          child: child,
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('page_editor_title')),
          centerTitle: true,
          actions: [
            if (!_isLoading)
              IconButton(
                icon: const Icon(Icons.check),
                onPressed: _saveChanges,
                tooltip: getStr('apply_changes'),
              ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: ReorderableListView.builder(
                  physics: const BouncingScrollPhysics(),
                  proxyDecorator: _proxyDecorator,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _pages.length,
                  itemBuilder: (context, index) {
                    return _buildPageCard(index, _pages[index]);
                  },
                  onReorder: (int oldIndex, int newIndex) {
                    setState(() {
                      if (oldIndex < newIndex) {
                        newIndex -= 1;
                      }
                      final PageItem item = _pages.removeAt(oldIndex);
                      _pages.insert(newIndex, item);
                    });
                  },
                ),
              ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddPageOptions(_pages.length),
          icon: const Icon(Icons.add),
          label: Text(getStr('scan_page')),
        ),
      ),
    );
  }
}
