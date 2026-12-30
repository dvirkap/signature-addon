import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'app_theme.dart';
import 'main.dart';
import 'ui_components.dart';

class ScanEditorResult {
  final Uint8List processedBytes;
  final Uint8List originalBytes;
  final List<Offset> corners;
  final String filter;
  final int rotation;

  ScanEditorResult({
    required this.processedBytes,
    required this.originalBytes,
    required this.corners,
    required this.filter,
    required this.rotation,
  });
}

class DocumentScanEditorScreen extends StatefulWidget {
  final Uint8List imageBytes;
  final List<Offset>? initialCorners;
  final String? initialFilter;
  final int? initialRotation;

  const DocumentScanEditorScreen({
    super.key,
    required this.imageBytes,
    this.initialCorners,
    this.initialFilter,
    this.initialRotation,
  });

  static Future<List<Offset>> detectCorners(Uint8List bytes) {
    return compute(_DocumentScanEditorScreenState._detectCornersIsolate, bytes);
  }

  static Future<Uint8List> processImage({
    required Uint8List bytes,
    required int rotation,
    required String filter,
    required List<Offset> corners,
  }) {
    return compute(_DocumentScanEditorScreenState._processImageIsolate, {
      'bytes': bytes,
      'rotation': rotation,
      'filter': filter,
      'corners': corners,
    });
  }

  @override
  State<DocumentScanEditorScreen> createState() =>
      _DocumentScanEditorScreenState();
}

class _DocumentScanEditorScreenState extends State<DocumentScanEditorScreen> {
  bool _isLoading = false;
  int _rotation = 0; // 0, 90, 180, 270
  String _filter = 'original'; // 'original', 'bw', 'enhanced'
  Size _imageSize = const Size(595, 842); // Default fallback

  // 4 corners, normalized (0.0 to 1.0): [TL, TR, BL, BR]
  List<Offset> _corners = [
    const Offset(0.0, 0.0), // TL
    const Offset(1.0, 0.0), // TR
    const Offset(0.0, 1.0), // BL
    const Offset(1.0, 1.0), // BR
  ];

  int _activeCorner = -1; // 0: TL, 1: TR, 2: BL, 3: BR

  @override
  void initState() {
    super.initState();
    _rotation = ((widget.initialRotation ?? 0) % 360 + 360) % 360;
    _filter = widget.initialFilter ?? 'original';
    _loadImageSize();
    if (widget.initialCorners != null && widget.initialCorners!.length == 4) {
      _corners = List.from(widget.initialCorners!);
    } else {
      _runAutoDetection();
    }
  }

  Future<void> _loadImageSize() async {
    try {
      final size = await compute(_decodeSizeIsolate, widget.imageBytes);
      if (mounted) {
        setState(() {
          _imageSize = size;
        });
      }
    } catch (_) {}
  }

  static Size _decodeSizeIsolate(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return const Size(595, 842);
    final baked = img.bakeOrientation(decoded);
    return Size(baked.width.toDouble(), baked.height.toDouble());
  }

  Future<void> _runAutoDetection() async {
    setState(() => _isLoading = true);
    try {
      final size = await compute(_decodeSizeIsolate, widget.imageBytes);
      _imageSize = size;
      final detected = await compute(_detectCornersWithRotationIsolate, {
        'bytes': widget.imageBytes,
        'rotation': _rotation,
      });
      if (mounted) {
        setState(() {
          _corners = detected;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error running corner detection: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _resetToFullImage() {
    setState(() {
      _corners = [
        const Offset(0.0, 0.0), // TL
        const Offset(1.0, 0.0), // TR
        const Offset(0.0, 1.0), // BL
        const Offset(1.0, 1.0), // BR
      ];
    });
  }

  static List<Offset> _detectCornersIsolate(Uint8List bytes) {
    return _detectCornersWithRotationIsolate({
      'bytes': bytes,
      'rotation': 0,
    });
  }

  static List<Offset> _detectCornersWithRotationIsolate(
      Map<String, dynamic> params) {
    try {
      final Uint8List bytes = params['bytes'];
      final int rotation = (params['rotation'] as int?) ?? 0;
      img.Image? decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return _fullImageCorners;
      }
      // Bake EXIF orientation so coordinates match Flutter Image.memory rendering
      decoded = img.bakeOrientation(decoded);
      if (rotation == 90) {
        decoded = img.copyRotate(decoded, angle: 90);
      } else if (rotation == 180) {
        decoded = img.copyRotate(decoded, angle: 180);
      } else if (rotation == 270) {
        decoded = img.copyRotate(decoded, angle: 270);
      }
      return detectDocumentCornersFromImage(decoded);
    } catch (_) {
      return _fullImageCorners;
    }
  }

  void _rotateClockwise() {
    setState(() {
      _rotation = (_rotation + 90) % 360;
      // Rotate corners clockwise in normalized space so selection follows the image
      final old = List<Offset>.from(_corners);
      // (x, y) -> (1 - y, x) and remap [TL, TR, BL, BR]:
      // old BL -> new TL, old TL -> new TR, old BR -> new BL, old TR -> new BR
      _corners = [
        Offset(1.0 - old[2].dy, old[2].dx), // new TL from old BL
        Offset(1.0 - old[0].dy, old[0].dx), // new TR from old TL
        Offset(1.0 - old[3].dy, old[3].dx), // new BL from old BR
        Offset(1.0 - old[1].dy, old[1].dx), // new BR from old TR
      ];
    });
  }

  void _rotateCounterClockwise() {
    setState(() {
      _rotation = (_rotation - 90 + 360) % 360;
      // Rotate corners counter-clockwise: (x, y) -> (y, 1 - x)
      // old TR -> new TL, old BR -> new TR, old TL -> new BL, old BL -> new BR
      final old = List<Offset>.from(_corners);
      _corners = [
        Offset(old[1].dy, 1.0 - old[1].dx), // new TL from old TR
        Offset(old[3].dy, 1.0 - old[3].dx), // new TR from old BR
        Offset(old[0].dy, 1.0 - old[0].dx), // new BL from old TL
        Offset(old[2].dy, 1.0 - old[2].dx), // new BR from old BL
      ];
    });
  }

  // Pure Dart image processing in background isolate
  static Uint8List _processImageIsolate(Map<String, dynamic> params) {
    final Uint8List bytes = params['bytes'];
    final int rotation = params['rotation'];
    final String filter = params['filter'];
    final List<Offset> corners = List<Offset>.from(params['corners']);

    img.Image? image = img.decodeImage(bytes);
    if (image == null) return bytes;

    // 0. Bake EXIF orientation so pixel grid matches displayed UI coordinates
    image = img.bakeOrientation(image);

    // 1. Rotation
    if (rotation == 90) {
      image = img.copyRotate(image, angle: 90);
    } else if (rotation == 180) {
      image = img.copyRotate(image, angle: 180);
    } else if (rotation == 270) {
      image = img.copyRotate(image, angle: 270);
    }

    // Check if corners cover the full image (skip expensive warp)
    final bool isFullRect = (corners[0].dx <= 0.02 && corners[0].dy <= 0.02) &&
        (corners[1].dx >= 0.98 && corners[1].dy <= 0.02) &&
        (corners[2].dx <= 0.02 && corners[2].dy >= 0.98) &&
        (corners[3].dx >= 0.98 && corners[3].dy >= 0.98);

    img.Image warped;

    if (isFullRect) {
      warped = image;
    } else {
      // Downscale oversized image before pixel-by-pixel perspective math for smooth performance
      if (image.width > 1600 || image.height > 2200) {
        final double scale = min(1600.0 / image.width, 2200.0 / image.height);
        image = img.copyResize(
          image,
          width: (image.width * scale).round(),
          height: (image.height * scale).round(),
        );
      }
      final int curW = image.width;
      final int curH = image.height;

      // Scale corners to absolute coordinates
      final p0 = Offset(corners[0].dx * curW, corners[0].dy * curH); // TL
      final p1 = Offset(corners[1].dx * curW, corners[1].dy * curH); // TR
      final p2 = Offset(corners[2].dx * curW, corners[2].dy * curH); // BL
      final p3 = Offset(corners[3].dx * curW, corners[3].dy * curH); // BR

      // Compute target width/height
      final double widthTop = (p1 - p0).distance;
      final double widthBottom = (p3 - p2).distance;
      final double heightLeft = (p2 - p0).distance;
      final double heightRight = (p3 - p1).distance;

      int targetW = max(widthTop, widthBottom).round().clamp(100, 1600);
      int targetH = max(heightLeft, heightRight).round().clamp(100, 2200);

      if (targetW > 1400) {
        final scale = 1400.0 / targetW;
        targetW = 1400;
        targetH = (targetH * scale).round().clamp(100, 2200);
      }

      warped = img.Image(width: targetW, height: targetH);

      final hCoeffs = getPerspectiveTransform(
        0.0,
        0.0,
        targetW.toDouble(),
        0.0,
        0.0,
        targetH.toDouble(),
        targetW.toDouble(),
        targetH.toDouble(),
        p0.dx,
        p0.dy,
        p1.dx,
        p1.dy,
        p2.dx,
        p2.dy,
        p3.dx,
        p3.dy,
      );

      if (hCoeffs != null) {
        final double h00 = hCoeffs[0], h01 = hCoeffs[1], h02 = hCoeffs[2];
        final double h10 = hCoeffs[3], h11 = hCoeffs[4], h12 = hCoeffs[5];
        final double h20 = hCoeffs[6], h21 = hCoeffs[7];

        for (int y = 0; y < targetH; y++) {
          for (int x = 0; x < targetW; x++) {
            final double den = h20 * x + h21 * y + 1.0;
            final double sx = (h00 * x + h01 * y + h02) / den;
            final double sy = (h10 * x + h11 * y + h12) / den;

            if (sx >= 0 && sx < curW && sy >= 0 && sy < curH) {
              final int x0 = sx.floor();
              final int y0 = sy.floor();
              final int x1 = (x0 + 1).clamp(0, curW - 1);
              final int y1 = (y0 + 1).clamp(0, curH - 1);

              final double dx = sx - x0;
              final double dy = sy - y0;

              final p00 = image.getPixel(x0, y0);
              final p10 = image.getPixel(x1, y0);
              final p01 = image.getPixel(x0, y1);
              final p11 = image.getPixel(x1, y1);

              final double r = (1 - dx) * (1 - dy) * p00.r +
                  dx * (1 - dy) * p10.r +
                  (1 - dx) * dy * p01.r +
                  dx * dy * p11.r;

              final double g = (1 - dx) * (1 - dy) * p00.g +
                  dx * (1 - dy) * p10.g +
                  (1 - dx) * dy * p01.g +
                  dx * dy * p11.g;

              final double b = (1 - dx) * (1 - dy) * p00.b +
                  dx * (1 - dy) * p10.b +
                  (1 - dx) * dy * p01.b +
                  dx * dy * p11.b;

              final double a = (1 - dx) * (1 - dy) * p00.a +
                  dx * (1 - dy) * p10.a +
                  (1 - dx) * dy * p01.a +
                  dx * dy * p11.a;

              final targetPixel = warped.getPixel(x, y);
              targetPixel.r = r.round();
              targetPixel.g = g.round();
              targetPixel.b = b.round();
              targetPixel.a = a.round();
            }
          }
        }
      } else {
        warped = image;
      }
    }

    // 3. Filters
    if (filter == 'bw') {
      warped = img.grayscale(warped);
      warped = img.contrast(warped, contrast: 150);
    } else if (filter == 'enhanced') {
      warped = img.contrast(warped, contrast: 125);
      warped = img.adjustColor(warped, brightness: 1.15);
    }

    return Uint8List.fromList(img.encodeJpg(warped, quality: 84));
  }

  Future<void> _processAndConfirm() async {
    setState(() => _isLoading = true);
    try {
      final processedBytes = await compute(_processImageIsolate, {
        'bytes': widget.imageBytes,
        'rotation': _rotation,
        'filter': _filter,
        'corners': _corners,
      });
      if (mounted) {
        Navigator.pop(
          context,
          ScanEditorResult(
            processedBytes: processedBytes,
            originalBytes: widget.imageBytes,
            corners: _corners,
            filter: _filter,
            rotation: _rotation,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error processing scanned document: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  ColorFilter _getFilterColorFilter(String filter) {
    if (filter == 'bw') {
      return const ColorFilter.matrix(<double>[
        1.5, 1.5, 1.5, 0, -200,
        1.5, 1.5, 1.5, 0, -200,
        1.5, 1.5, 1.5, 0, -200,
        0, 0, 0, 1, 0,
      ]);
    } else if (filter == 'enhanced') {
      return const ColorFilter.matrix(<double>[
        1.2, 0, 0, 0, 10,
        0, 1.2, 0, 0, 10,
        0, 0, 1.2, 0, 10,
        0, 0, 0, 1, 0,
      ]);
    }
    return const ColorFilter.matrix(<double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  void _updateCornerSafely(int cornerIndex, Offset candidate) {
    final next = List<Offset>.from(_corners);
    next[cornerIndex] = candidate;
    // Ensure quadrilateral stays convex and non-degenerate while dragging
    if (_isQuadConvexAndValid(next[0], next[1], next[3], next[2])) {
      setState(() {
        _corners = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final isHe = appLanguage.value == 'he';
    final c = AppColors.of(context);

    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: c.canvasBg,
        appBar: AppBar(
          title: Text(getStr('scan_editor_title')),
          centerTitle: true,
          actions: [
            IconButton(
              icon: Icon(Icons.check_rounded, color: c.success, size: 28),
              onPressed: _isLoading ? null : _processAndConfirm,
              tooltip: getStr('save'),
            ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  // Top quick actions
                  Container(
                    margin:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      border: Border.all(color: c.border, width: 1),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            icon: Icon(Icons.rotate_left_rounded,
                                color: c.brandPrimary),
                            constraints: const BoxConstraints(
                                minWidth: 44, minHeight: 44),
                            onPressed: _rotateCounterClockwise,
                            tooltip: getStr('rotate_counter'),
                          ),
                          IconButton(
                            icon: Icon(Icons.rotate_right_rounded,
                                color: c.brandPrimary),
                            constraints: const BoxConstraints(
                                minWidth: 44, minHeight: 44),
                            onPressed: _rotateClockwise,
                            tooltip: getStr('rotate_clockwise'),
                          ),
                          IconButton(
                            icon: Icon(Icons.document_scanner_outlined,
                                color: c.brandPrimary),
                            constraints: const BoxConstraints(
                                minWidth: 44, minHeight: 44),
                            onPressed: _isLoading ? null : _runAutoDetection,
                            tooltip: getStr('auto_detect_corners'),
                          ),
                          IconButton(
                            icon: Icon(Icons.fullscreen_rounded,
                                color: c.brandPrimary),
                            constraints: const BoxConstraints(
                                minWidth: 44, minHeight: 44),
                            onPressed: _resetToFullImage,
                            tooltip: isHe
                                ? 'בחר את כל התמונה'
                                : 'Select Full Image',
                          ),
                          const SizedBox(width: 4),
                          _buildFilterButton(
                              'original', getStr('filter_original')),
                          const SizedBox(width: 4),
                          _buildFilterButton('bw', getStr('filter_bw')),
                          const SizedBox(width: 4),
                          _buildFilterButton(
                              'enhanced', getStr('filter_magic')),
                        ],
                      ),
                    ),
                  ),
                  // Interactive Cropping Workspace
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Center(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final boxSize = Size(
                                constraints.maxWidth, constraints.maxHeight);
                            final visibleRect = getVisibleImageRect(
                                boxSize, _imageSize, _rotation);

                            final Widget imageLayer = Positioned.fromRect(
                              rect: visibleRect,
                              child: RotatedBox(
                                quarterTurns: _rotation ~/ 90,
                                child: ColorFiltered(
                                  colorFilter: _getFilterColorFilter(_filter),
                                  child: Image.memory(
                                    widget.imageBytes,
                                    fit: BoxFit.fill,
                                    gaplessPlayback: true,
                                  ),
                                ),
                              ),
                            );

                            // Compute active corner position for magnifier loupe
                            Offset? activeCornerPx;
                            if (_activeCorner >= 0 && _activeCorner < 4) {
                              activeCornerPx = Offset(
                                visibleRect.left +
                                    _corners[_activeCorner].dx *
                                        visibleRect.width,
                                visibleRect.top +
                                    _corners[_activeCorner].dy *
                                        visibleRect.height,
                              );
                            }

                            const double loupeSize = 112.0;
                            const double loupeZoom = 2.2;
                            final bool placeLoupeLeft = activeCornerPx != null &&
                                activeCornerPx.dx > boxSize.width * 0.5;

                            return Stack(
                              children: [
                                imageLayer,
                                // Crop overlays (interactive handles)
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onPanStart: (details) {
                                      final localPos = details.localPosition;
                                      final double rx = ((localPos.dx -
                                                  visibleRect.left) /
                                              visibleRect.width)
                                          .clamp(0.0, 1.0);
                                      final double ry = ((localPos.dy -
                                                  visibleRect.top) /
                                              visibleRect.height)
                                          .clamp(0.0, 1.0);

                                      final double w = visibleRect.width;
                                      final double h = visibleRect.height;
                                      int closestIndex = -1;
                                      double minDistance = double.infinity;

                                      for (int i = 0; i < 4; i++) {
                                        final double cx = visibleRect.left +
                                            _corners[i].dx * w;
                                        final double cy = visibleRect.top +
                                            _corners[i].dy * h;
                                        final double dist =
                                            (Offset(cx, cy) - localPos)
                                                .distance;

                                        if (dist < 48.0 && dist < minDistance) {
                                          minDistance = dist;
                                          closestIndex = i;
                                        }
                                      }

                                      if (closestIndex != -1) {
                                        setState(() {
                                          _activeCorner = closestIndex;
                                        });
                                        _updateCornerSafely(
                                            closestIndex, Offset(rx, ry));
                                      }
                                    },
                                    onPanUpdate: (details) {
                                      if (_activeCorner == -1) return;
                                      final localPos = details.localPosition;

                                      final double rx = ((localPos.dx -
                                                  visibleRect.left) /
                                              visibleRect.width)
                                          .clamp(0.0, 1.0);
                                      final double ry = ((localPos.dy -
                                                  visibleRect.top) /
                                              visibleRect.height)
                                          .clamp(0.0, 1.0);

                                      _updateCornerSafely(
                                          _activeCorner, Offset(rx, ry));
                                    },
                                    onPanEnd: (_) {
                                      setState(() {
                                        _activeCorner = -1;
                                      });
                                    },
                                    onPanCancel: () {
                                      setState(() {
                                        _activeCorner = -1;
                                      });
                                    },
                                    child: CustomPaint(
                                      painter: QuadPainter(
                                        corners: _corners,
                                        imageSize: _imageSize,
                                        rotation: _rotation,
                                        activeCorner: _activeCorner,
                                      ),
                                    ),
                                  ),
                                ),
                                // Circular Magnifier Loupe while dragging a corner
                                if (activeCornerPx != null)
                                  Positioned(
                                    top: 8,
                                    left: placeLoupeLeft ? 8 : null,
                                    right: placeLoupeLeft ? null : 8,
                                    child: IgnorePointer(
                                      child: Container(
                                        width: loupeSize,
                                        height: loupeSize,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.black,
                                          border: Border.all(
                                            color: const Color(0xFF10B981),
                                            width: 2.5,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Colors.black38,
                                              blurRadius: 10,
                                              offset: Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: ClipOval(
                                          child: Stack(
                                            children: [
                                              OverflowBox(
                                                alignment: Alignment.topLeft,
                                                minWidth: boxSize.width,
                                                maxWidth: boxSize.width,
                                                minHeight: boxSize.height,
                                                maxHeight: boxSize.height,
                                                child: Transform.translate(
                                                  offset: Offset(
                                                    loupeSize / 2 -
                                                        activeCornerPx.dx *
                                                            loupeZoom,
                                                    loupeSize / 2 -
                                                        activeCornerPx.dy *
                                                            loupeZoom,
                                                  ),
                                                  child: Transform.scale(
                                                    scale: loupeZoom,
                                                    alignment:
                                                        Alignment.topLeft,
                                                    child: SizedBox(
                                                      width: boxSize.width,
                                                      height: boxSize.height,
                                                      child: Stack(
                                                        children: [imageLayer],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              // Crosshair at loupe center
                                              Center(
                                                child: Container(
                                                  width: 22,
                                                  height: 1.5,
                                                  color:
                                                      const Color(0xFF10B981),
                                                ),
                                              ),
                                              Center(
                                                child: Container(
                                                  width: 1.5,
                                                  height: 22,
                                                  color:
                                                      const Color(0xFF10B981),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_isLoading)
                AppLoadingOverlay(
                    message: isHe ? 'מעבד דף…' : 'Processing page…'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterButton(String type, String label) {
    final bool isSelected = _filter == type;
    final c = AppColors.of(context);
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: isSelected ? c.onBrandPrimary : c.textPrimary,
        backgroundColor: isSelected ? c.brandPrimary : Colors.transparent,
        minimumSize: const Size(44, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.chip)),
      ),
      onPressed: () => setState(() => _filter = type),
      child: Text(label,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
    );
  }
}

class QuadPainter extends CustomPainter {
  final List<Offset> corners; // Normalized (0.0 to 1.0): [TL, TR, BL, BR]
  final Size imageSize;
  final int rotation;
  final int activeCorner;

  QuadPainter({
    required this.corners,
    required this.imageSize,
    required this.rotation,
    this.activeCorner = -1,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final visibleRect = getVisibleImageRect(size, imageSize, rotation);

    final Offset tl = Offset(
      visibleRect.left + corners[0].dx * visibleRect.width,
      visibleRect.top + corners[0].dy * visibleRect.height,
    );
    final Offset tr = Offset(
      visibleRect.left + corners[1].dx * visibleRect.width,
      visibleRect.top + corners[1].dy * visibleRect.height,
    );
    final Offset bl = Offset(
      visibleRect.left + corners[2].dx * visibleRect.width,
      visibleRect.top + corners[2].dy * visibleRect.height,
    );
    final Offset br = Offset(
      visibleRect.left + corners[3].dx * visibleRect.width,
      visibleRect.top + corners[3].dy * visibleRect.height,
    );

    // 1. Dim overlay outside the quadrilateral
    final Path canvasPath = Path()..addRect(Rect.fromLTWH(0, 0, w, h));
    final Path quadPath = Path()
      ..moveTo(tl.dx, tl.dy)
      ..lineTo(tr.dx, tr.dy)
      ..lineTo(br.dx, br.dy)
      ..lineTo(bl.dx, bl.dy)
      ..close();

    final Path overlayPath =
        Path.combine(PathOperation.difference, canvasPath, quadPath);
    final Paint dimPaint = Paint()..color = Colors.black.withValues(alpha: 0.5);
    canvas.drawPath(overlayPath, dimPaint);

    // 2. Border lines
    final Paint borderPaint = Paint()
      ..color = const Color(0xFF10B981)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawPath(quadPath, borderPaint);

    // 3. Corner handles
    final Paint handlePaint = Paint()
      ..color = const Color(0xFF10B981)
      ..style = PaintingStyle.fill;
    final Paint handleBorderPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    final Paint activeRingPaint = Paint()
      ..color = const Color(0xFF10B981).withValues(alpha: 0.32)
      ..style = PaintingStyle.fill;

    final pts = [tl, tr, bl, br];
    for (int i = 0; i < 4; i++) {
      final pt = pts[i];
      final bool isActive = i == activeCorner;
      if (isActive) {
        canvas.drawCircle(pt, 20.0, activeRingPaint);
      }
      final double r = isActive ? 12.5 : 10.5;
      canvas.drawCircle(pt, r, handlePaint);
      canvas.drawCircle(pt, r, handleBorderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant QuadPainter oldDelegate) {
    return oldDelegate.corners != corners ||
        oldDelegate.imageSize != imageSize ||
        oldDelegate.rotation != rotation ||
        oldDelegate.activeCorner != activeCorner;
  }
}

// Global layout aspect ratio calculation for BoxFit.contain
Rect getVisibleImageRect(Size constraintSize, Size imageSize, int rotation) {
  final bool isRotated = (rotation == 90 || rotation == 270);
  final double imgW = isRotated ? imageSize.height : imageSize.width;
  final double imgH = isRotated ? imageSize.width : imageSize.height;

  final double boxW = constraintSize.width;
  final double boxH = constraintSize.height;

  final double imgRatio = imgW / imgH;
  final double boxRatio = boxW / boxH;

  double dispW, dispH;
  if (imgRatio > boxRatio) {
    dispW = boxW;
    dispH = boxW / imgRatio;
  } else {
    dispH = boxH;
    dispW = boxH * imgRatio;
  }

  final double left = (boxW - dispW) / 2;
  final double top = (boxH - dispH) / 2;

  return Rect.fromLTWH(left, top, dispW, dispH);
}

// ============================================================================
// Perspective Homography Solver
// ============================================================================

List<double>? solve8x8(List<List<double>> A, List<double> B) {
  const int n = 8;
  for (int i = 0; i < n; i++) {
    int pivot = i;
    for (int j = i + 1; j < n; j++) {
      if (A[j][i].abs() > A[pivot][i].abs()) {
        pivot = j;
      }
    }
    final tempRow = A[i];
    A[i] = A[pivot];
    A[pivot] = tempRow;
    final tempB = B[i];
    B[i] = B[pivot];
    B[pivot] = tempB;

    if (A[i][i].abs() < 1e-10) {
      return null;
    }

    for (int j = i + 1; j < n; j++) {
      final double factor = A[j][i] / A[i][i];
      for (int k = i; k < n; k++) {
        A[j][k] -= factor * A[i][k];
      }
      B[j] -= factor * B[i];
    }
  }

  final List<double> x = List.filled(n, 0.0);
  for (int i = n - 1; i >= 0; i--) {
    double sum = 0.0;
    for (int j = i + 1; j < n; j++) {
      sum += A[i][j] * x[j];
    }
    x[i] = (B[i] - sum) / A[i][i];
  }
  return x;
}

List<double>? getPerspectiveTransform(
  double x0,
  double y0,
  double x1,
  double y1,
  double x2,
  double y2,
  double x3,
  double y3,
  double u0,
  double v0,
  double u1,
  double v1,
  double u2,
  double v2,
  double u3,
  double v3,
) {
  final A = [
    [x0, y0, 1.0, 0.0, 0.0, 0.0, -x0 * u0, -y0 * u0],
    [0.0, 0.0, 0.0, x0, y0, 1.0, -x0 * v0, -y0 * v0],
    [x1, y1, 1.0, 0.0, 0.0, 0.0, -x1 * u1, -y1 * u1],
    [0.0, 0.0, 0.0, x1, y1, 1.0, -x1 * v1, -y1 * v1],
    [x2, y2, 1.0, 0.0, 0.0, 0.0, -x2 * u2, -y2 * u2],
    [0.0, 0.0, 0.0, x2, y2, 1.0, -x2 * v2, -y2 * v2],
    [x3, y3, 1.0, 0.0, 0.0, 0.0, -x3 * u3, -y3 * u3],
    [0.0, 0.0, 0.0, x3, y3, 1.0, -x3 * v3, -y3 * v3],
  ];
  final B = [u0, v0, u1, v1, u2, v2, u3, v3];
  return solve8x8(A, B);
}

// ============================================================================
// Robust Pure-Dart Document Corner Detection Pipeline
// ============================================================================
//
// Pipeline Architecture:
//   [Input RGB / Grayscale]
//      │
//      ├──► Resize longest side to ~320px
//      ├──► Separable 7x7 Morphological Closing (erases interior black text & lines)
//      ├──► 3x3 Gaussian Blur (suppresses sensor noise)
//      ├──► RGB Sobel Gradient Field (Gx, Gy, Mag)
//      │
//      ├──► Strategy 1A: Otsu Luminance Foreground Mask ──► Central CC ──► Convex Hull ──► 4-Quad
//      ├──► Strategy 1B: Border-Color Distance Mask     ──► Central CC ──► Convex Hull ──► 4-Quad
//      └──► Strategy 2:  48 Inward Rays from Perimeter  ──► RANSAC 4-Line Fit          ──► 4-Quad
//      │
//      ├──► Geometric Validation + Gradient/Contrast Scorer
//      ├──► Edge-Snap RANSAC Refinement (±4% band around winning quad edges)
//      └──► Fallback to full image [0,0..1,1] if no confident document boundary
// ============================================================================

const List<Offset> _fullImageCorners = [
  Offset(0.0, 0.0), // TL
  Offset(1.0, 0.0), // TR
  Offset(0.0, 1.0), // BL
  Offset(1.0, 1.0), // BR
];

/// Detects the 4 document corners from a decoded (orientation-baked) RGB [img.Image].
/// Returns normalized `[TL, TR, BL, BR]` offsets in `0.0..1.0`.
List<Offset> detectDocumentCornersFromImage(img.Image source) {
  if (source.width < 24 || source.height < 24) {
    return _fullImageCorners;
  }

  // Resize longest side to 320px preserving aspect ratio
  const int maxDim = 320;
  final img.Image small;
  if (source.width >= source.height && source.width > maxDim) {
    small = img.copyResize(source, width: maxDim);
  } else if (source.height > source.width && source.height > maxDim) {
    small = img.copyResize(source, height: maxDim);
  } else {
    small = source;
  }

  final int w = small.width;
  final int h = small.height;
  final int n = w * h;

  final Uint8List rChan = Uint8List(n);
  final Uint8List gChan = Uint8List(n);
  final Uint8List bChan = Uint8List(n);

  for (final p in small) {
    final int idx = p.y * w + p.x;
    rChan[idx] = p.r.round().clamp(0, 255);
    gChan[idx] = p.g.round().clamp(0, 255);
    bChan[idx] = p.b.round().clamp(0, 255);
  }

  return _detectCornersFromRgbBuffers(rChan, gChan, bChan, w, h);
}

/// Backwards-compatible grayscale entry point.
/// Returns normalized `[TL, TR, BL, BR]` offsets in `0.0..1.0`.
List<Offset> detectDocumentCorners(
  Uint8List grayBytes,
  int width,
  int height,
  int bytesPerRow,
) {
  if (width < 24 || height < 24) return _fullImageCorners;
  final int n = width * height;
  final Uint8List packed = Uint8List(n);
  for (int y = 0; y < height; y++) {
    final int rowStart = y * bytesPerRow;
    final int dstStart = y * width;
    for (int x = 0; x < width; x++) {
      final int idx = rowStart + x;
      packed[dstStart + x] = idx < grayBytes.length ? grayBytes[idx] : 0;
    }
  }
  return _detectCornersFromRgbBuffers(packed, packed, packed, width, height);
}

List<Offset> _detectCornersFromRgbBuffers(
  Uint8List rRaw,
  Uint8List gRaw,
  Uint8List bRaw,
  int w,
  int h,
) {
  final int n = w * h;
  final bool isGrayscale = identical(rRaw, gRaw) && identical(gRaw, bRaw);

  // Step 1: Separable 7x7 morphological closing (dilate then erode, radius=3)
  // Erases dark text strokes, tables, and thin borders inside white paper.
  final int closeRadius = (min(w, h) >= 200) ? 3 : 2;
  final Uint8List rClosed = _morphClose(rRaw, w, h, closeRadius);
  final Uint8List gClosed =
      isGrayscale ? rClosed : _morphClose(gRaw, w, h, closeRadius);
  final Uint8List bClosed =
      isGrayscale ? rClosed : _morphClose(bRaw, w, h, closeRadius);

  // Step 2: 3x3 Gaussian blur to smooth residual texture
  final Uint8List rBlur = _gaussianBlur3x3(rClosed, w, h);
  final Uint8List gBlur =
      isGrayscale ? rBlur : _gaussianBlur3x3(gClosed, w, h);
  final Uint8List bBlur =
      isGrayscale ? rBlur : _gaussianBlur3x3(bClosed, w, h);

  // Luminance buffer from closed+blurred RGB
  final Uint8List lum = Uint8List(n);
  for (int i = 0; i < n; i++) {
    lum[i] = ((77 * rBlur[i] + 150 * gBlur[i] + 29 * bBlur[i]) >> 8);
  }

  // Step 3: RGB Sobel gradient field (max gradient across R, G, B per pixel)
  final Float32List gradMag = Float32List(n);
  final Float32List gradGx = Float32List(n);
  final Float32List gradGy = Float32List(n);
  _computeRgbSobel(
    rBlur,
    gBlur,
    bBlur,
    w,
    h,
    isGrayscale,
    gradGx,
    gradGy,
    gradMag,
  );

  final List<List<Offset>> candidates = [];

  // Strategy 1A: Otsu Luminance Foreground Mask -> Central CC -> Hull -> 4-Quad
  final Uint8List lumMask = _buildOtsuLuminanceMask(lum, w, h);
  final quad1a = _extractQuadFromMask(lumMask, w, h);
  if (quad1a != null) candidates.add(quad1a);

  // Strategy 1B: Border-Color Distance Foreground Mask (handles white paper on colored desk)
  final Uint8List colorMask =
      _buildBorderColorDistanceMask(rBlur, gBlur, bBlur, w, h);
  final quad1b = _extractQuadFromMask(colorMask, w, h);
  if (quad1b != null) candidates.add(quad1b);

  // Strategy 2: Inward Rays from Perimeter on RGB Sobel + RANSAC 4-Line Fit
  final quad2 = _extractQuadFromInwardRays(gradGx, gradGy, gradMag, w, h);
  if (quad2 != null) candidates.add(quad2);

  // Evaluate and rank all valid candidates
  List<Offset>? bestQuad;
  double bestScore = -1.0;

  for (final cand in candidates) {
    final ordered = _orderCornersPx(cand);
    if (ordered == null) continue;
    final double score = _scoreQuadCandidate(
      ordered,
      gradGx,
      gradGy,
      gradMag,
      rBlur,
      gBlur,
      bBlur,
      w,
      h,
    );
    if (score > bestScore) {
      bestScore = score;
      bestQuad = ordered;
    }
  }

  // Minimum confidence threshold: avoids cropping full-frame documents / screenshots
  if (bestQuad == null || bestScore < 14.0) {
    return _fullImageCorners;
  }

  // Step 4: Refine the winning quad by snapping each edge to local peak gradients via RANSAC
  final refined = _refineQuadEdges(bestQuad, gradGx, gradGy, gradMag, w, h);
  if (refined != null) {
    final double refinedScore = _scoreQuadCandidate(
      refined,
      gradGx,
      gradGy,
      gradMag,
      rBlur,
      gBlur,
      bBlur,
      w,
      h,
    );
    if (refinedScore >= bestScore * 0.92) {
      bestQuad = refined;
      bestScore = refinedScore;
    }
  }

  // Normalize to 0.0..1.0 and snap near-border edges if practically full-frame
  final normalized = bestQuad
      .map(
        (p) => Offset(
          (p.dx / w).clamp(0.0, 1.0),
          (p.dy / h).clamp(0.0, 1.0),
        ),
      )
      .toList();

  final bool essentiallyFull =
      normalized[0].dx <= 0.025 &&
      normalized[0].dy <= 0.025 &&
      normalized[1].dx >= 0.975 &&
      normalized[1].dy <= 0.025 &&
      normalized[2].dx <= 0.025 &&
      normalized[2].dy >= 0.975 &&
      normalized[3].dx >= 0.975 &&
      normalized[3].dy >= 0.975;

  if (essentiallyFull) {
    return _fullImageCorners;
  }

  return normalized;
}

/// Separable morphological closing: dilate (max) followed by erode (min).
Uint8List _morphClose(Uint8List src, int w, int h, int radius) {
  final Uint8List dilated = _separableRankFilter(src, w, h, radius, isMax: true);
  return _separableRankFilter(dilated, w, h, radius, isMax: false);
}

Uint8List _separableRankFilter(
  Uint8List src,
  int w,
  int h,
  int radius, {
  required bool isMax,
}) {
  final Uint8List tmp = Uint8List(w * h);
  final Uint8List dst = Uint8List(w * h);

  // Horizontal pass
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    for (int x = 0; x < w; x++) {
      final int x0 = max(0, x - radius);
      final int x1 = min(w - 1, x + radius);
      int best = src[row + x0];
      for (int k = x0 + 1; k <= x1; k++) {
        final int v = src[row + k];
        if (isMax ? v > best : v < best) best = v;
      }
      tmp[row + x] = best;
    }
  }

  // Vertical pass
  for (int y = 0; y < h; y++) {
    final int y0 = max(0, y - radius);
    final int y1 = min(h - 1, y + radius);
    final int row = y * w;
    for (int x = 0; x < w; x++) {
      int best = tmp[y0 * w + x];
      for (int k = y0 + 1; k <= y1; k++) {
        final int v = tmp[k * w + x];
        if (isMax ? v > best : v < best) best = v;
      }
      dst[row + x] = best;
    }
  }
  return dst;
}

Uint8List _gaussianBlur3x3(Uint8List src, int w, int h) {
  final Uint8List dst = Uint8List.fromList(src);
  for (int y = 1; y < h - 1; y++) {
    final int r0 = (y - 1) * w;
    final int r1 = y * w;
    final int r2 = (y + 1) * w;
    for (int x = 1; x < w - 1; x++) {
      final int sum = src[r0 + x - 1] +
          (src[r0 + x] << 1) +
          src[r0 + x + 1] +
          (src[r1 + x - 1] << 1) +
          (src[r1 + x] << 2) +
          (src[r1 + x + 1] << 1) +
          src[r2 + x - 1] +
          (src[r2 + x] << 1) +
          src[r2 + x + 1];
      dst[r1 + x] = sum >> 4;
    }
  }
  return dst;
}

void _computeRgbSobel(
  Uint8List r,
  Uint8List g,
  Uint8List b,
  int w,
  int h,
  bool isGrayscale,
  Float32List outGx,
  Float32List outGy,
  Float32List outMag,
) {
  for (int y = 1; y < h - 1; y++) {
    final int r0 = (y - 1) * w;
    final int r1 = y * w;
    final int r2 = (y + 1) * w;
    for (int x = 1; x < w - 1; x++) {
      double bestGx = (-r[r0 + x - 1] +
              r[r0 + x + 1] -
              2 * r[r1 + x - 1] +
              2 * r[r1 + x + 1] -
              r[r2 + x - 1] +
              r[r2 + x + 1])
          .toDouble();
      double bestGy = (-r[r0 + x - 1] -
              2 * r[r0 + x] -
              r[r0 + x + 1] +
              r[r2 + x - 1] +
              2 * r[r2 + x] +
              r[r2 + x + 1])
          .toDouble();
      double bestM2 = bestGx * bestGx + bestGy * bestGy;

      if (!isGrayscale) {
        final double gxG = (-g[r0 + x - 1] +
                g[r0 + x + 1] -
                2 * g[r1 + x - 1] +
                2 * g[r1 + x + 1] -
                g[r2 + x - 1] +
                g[r2 + x + 1])
            .toDouble();
        final double gyG = (-g[r0 + x - 1] -
                2 * g[r0 + x] -
                g[r0 + x + 1] +
                g[r2 + x - 1] +
                2 * g[r2 + x] +
                g[r2 + x + 1])
            .toDouble();
        final double m2G = gxG * gxG + gyG * gyG;
        if (m2G > bestM2) {
          bestM2 = m2G;
          bestGx = gxG;
          bestGy = gyG;
        }

        final double gxB = (-b[r0 + x - 1] +
                b[r0 + x + 1] -
                2 * b[r1 + x - 1] +
                2 * b[r1 + x + 1] -
                b[r2 + x - 1] +
                b[r2 + x + 1])
            .toDouble();
        final double gyB = (-b[r0 + x - 1] -
                2 * b[r0 + x] -
                b[r0 + x + 1] +
                b[r2 + x - 1] +
                2 * b[r2 + x] +
                b[r2 + x + 1])
            .toDouble();
        final double m2B = gxB * gxB + gyB * gyB;
        if (m2B > bestM2) {
          bestM2 = m2B;
          bestGx = gxB;
          bestGy = gyB;
        }
      }

      // Normalize Sobel scale by 4 so values are roughly in 0..255 range
      final int idx = r1 + x;
      outGx[idx] = bestGx * 0.25;
      outGy[idx] = bestGy * 0.25;
      outMag[idx] = sqrt(bestM2) * 0.25;
    }
  }
}

int _computeOtsuThreshold(Uint8List data) {
  final List<int> hist = List<int>.filled(256, 0);
  final int total = data.length;
  for (int i = 0; i < total; i++) {
    hist[data[i]]++;
  }

  double sum = 0;
  for (int i = 0; i < 256; i++) {
    sum += i * hist[i];
  }

  double sumB = 0;
  int wB = 0;
  double maxBetween = -1.0;
  int threshold = 128;

  for (int t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final int wF = total - wB;
    if (wF == 0) break;

    sumB += t * hist[t];
    final double mB = sumB / wB;
    final double mF = (sum - sumB) / wF;
    final double diff = mB - mF;
    final double between = wB.toDouble() * wF.toDouble() * diff * diff;
    if (between > maxBetween) {
      maxBetween = between;
      threshold = t;
    }
  }
  return threshold;
}

Uint8List _buildOtsuLuminanceMask(Uint8List lum, int w, int h) {
  final int n = w * h;
  final int thresh = _computeOtsuThreshold(lum);

  // Determine whether center is brighter than border (typical bright paper on darker background)
  double borderSum = 0;
  int borderCount = 0;
  final int bx = max(2, (w * 0.04).round());
  final int by = max(2, (h * 0.04).round());
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (x < bx || x >= w - bx || y < by || y >= h - by) {
        borderSum += lum[y * w + x];
        borderCount++;
      }
    }
  }
  final double borderMean = borderCount > 0 ? borderSum / borderCount : 0;

  double centerSum = 0;
  int centerCount = 0;
  for (int y = (h * 0.35).round(); y < (h * 0.65).round(); y++) {
    for (int x = (w * 0.35).round(); x < (w * 0.65).round(); x++) {
      centerSum += lum[y * w + x];
      centerCount++;
    }
  }
  final double centerMean = centerCount > 0 ? centerSum / centerCount : 255;
  final bool brightForeground = centerMean >= borderMean;

  final Uint8List mask = Uint8List(n);
  if ((centerMean - borderMean).abs() < 12.0) {
    return mask; // Insufficient luminance separation
  }

  for (int i = 0; i < n; i++) {
    mask[i] = brightForeground
        ? (lum[i] >= thresh ? 1 : 0)
        : (lum[i] <= thresh ? 1 : 0);
  }
  return mask;
}

Uint8List _buildBorderColorDistanceMask(
  Uint8List r,
  Uint8List g,
  Uint8List b,
  int w,
  int h,
) {
  final int n = w * h;
  final int bx = max(2, (w * 0.04).round());
  final int by = max(2, (h * 0.04).round());

  final List<int> brList = [];
  final List<int> bgList = [];
  final List<int> bbList = [];

  for (int y = 0; y < h; y += 2) {
    for (int x = 0; x < w; x += 2) {
      if (x < bx || x >= w - bx || y < by || y >= h - by) {
        final int idx = y * w + x;
        brList.add(r[idx]);
        bgList.add(g[idx]);
        bbList.add(b[idx]);
      }
    }
  }
  if (brList.isEmpty) return Uint8List(n);

  brList.sort();
  bgList.sort();
  bbList.sort();
  final int medR = brList[brList.length ~/ 2];
  final int medG = bgList[bgList.length ~/ 2];
  final int medB = bbList[bbList.length ~/ 2];

  final Uint8List distMap = Uint8List(n);
  for (int i = 0; i < n; i++) {
    final int dr = r[i] - medR;
    final int dg = g[i] - medG;
    final int db = b[i] - medB;
    final double d = sqrt((dr * dr + dg * dg + db * db).toDouble()) * 0.58;
    distMap[i] = d.round().clamp(0, 255);
  }

  final int thresh = max(16, _computeOtsuThreshold(distMap));
  final Uint8List mask = Uint8List(n);
  for (int i = 0; i < n; i++) {
    mask[i] = distMap[i] >= thresh ? 1 : 0;
  }
  return mask;
}

/// Extracts the largest interior connected component from a binary [mask],
/// computes its convex hull, and reduces the hull to a 4-corner quadrilateral.
List<Offset>? _extractQuadFromMask(Uint8List mask, int w, int h) {
  final int n = w * h;
  final Int32List labels = Int32List(n);
  final List<int> queue = List<int>.filled(n, 0);

  int bestLabel = -1;
  int bestScore = 0;
  int currentLabel = 0;

  final int cxMin = (w * 0.25).round();
  final int cxMax = (w * 0.75).round();
  final int cyMin = (h * 0.25).round();
  final int cyMax = (h * 0.75).round();

  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int startIdx = y * w + x;
      if (mask[startIdx] == 0 || labels[startIdx] != 0) continue;

      currentLabel++;
      int head = 0;
      int tail = 0;
      queue[tail++] = startIdx;
      labels[startIdx] = currentLabel;

      int area = 0;
      int centerHits = 0;
      int borderTouches = 0;

      while (head < tail) {
        final int idx = queue[head++];
        final int px = idx % w;
        final int py = idx ~/ w;
        area++;

        if (px >= cxMin && px <= cxMax && py >= cyMin && py <= cyMax) {
          centerHits++;
        }
        if (px == 0 || px == w - 1 || py == 0 || py == h - 1) {
          borderTouches++;
        }

        // 4-connected neighbors
        if (px > 0) {
          final int ni = idx - 1;
          if (mask[ni] != 0 && labels[ni] == 0) {
            labels[ni] = currentLabel;
            queue[tail++] = ni;
          }
        }
        if (px < w - 1) {
          final int ni = idx + 1;
          if (mask[ni] != 0 && labels[ni] == 0) {
            labels[ni] = currentLabel;
            queue[tail++] = ni;
          }
        }
        if (py > 0) {
          final int ni = idx - w;
          if (mask[ni] != 0 && labels[ni] == 0) {
            labels[ni] = currentLabel;
            queue[tail++] = ni;
          }
        }
        if (py < h - 1) {
          final int ni = idx + w;
          if (mask[ni] != 0 && labels[ni] == 0) {
            labels[ni] = currentLabel;
            queue[tail++] = ni;
          }
        }
      }

      // Skip tiny components, components with no center overlap, or full-border background
      final double areaRatio = area / n;
      final double borderPerimeterRatio = borderTouches / (2.0 * (w + h));
      if (areaRatio < 0.12 ||
          areaRatio > 0.97 ||
          centerHits < 16 ||
          borderPerimeterRatio > 0.72) {
        continue;
      }

      final int score = area + centerHits * 2;
      if (score > bestScore) {
        bestScore = score;
        bestLabel = currentLabel;
      }
    }
  }

  if (bestLabel == -1) return null;

  // Collect boundary pixels of the winning component
  final List<Offset> boundaryPts = [];
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    for (int x = 0; x < w; x++) {
      final int idx = row + x;
      if (labels[idx] != bestLabel) continue;
      final bool isBoundary = x == 0 ||
          x == w - 1 ||
          y == 0 ||
          y == h - 1 ||
          labels[idx - 1] != bestLabel ||
          labels[idx + 1] != bestLabel ||
          labels[idx - w] != bestLabel ||
          labels[idx + w] != bestLabel;
      if (isBoundary) {
        boundaryPts.add(Offset(x.toDouble(), y.toDouble()));
      }
    }
  }

  if (boundaryPts.length < 4) return null;

  final hull = _computeConvexHull(boundaryPts);
  if (hull.length < 4) return null;

  return _reduceConvexHullToQuad(hull, w.toDouble(), h.toDouble());
}

/// Andrew's monotone chain convex hull (returns vertices in CCW order).
List<Offset> _computeConvexHull(List<Offset> points) {
  final pts = List<Offset>.from(points);
  pts.sort((a, b) {
    final cmpX = a.dx.compareTo(b.dx);
    return cmpX != 0 ? cmpX : a.dy.compareTo(b.dy);
  });

  double cross(Offset o, Offset a, Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);

  final List<Offset> lower = [];
  for (final p in pts) {
    while (lower.length >= 2 &&
        cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }

  final List<Offset> upper = [];
  for (int i = pts.length - 1; i >= 0; i--) {
    final p = pts[i];
    while (upper.length >= 2 &&
        cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }

  lower.removeLast();
  upper.removeLast();
  return [...lower, ...upper];
}

/// Simplifies a convex polygon down to 4 vertices by repeatedly collapsing the
/// shortest edge into the intersection of its two adjacent edges (reconstructing
/// rounded or slightly occluded corners), falling back to minimum-area vertex
/// removal when edge intersection diverges.
List<Offset>? _reduceConvexHullToQuad(
    List<Offset> hull, double imgW, double imgH) {
  final poly = List<Offset>.from(hull);
  final double marginX = imgW * 0.15;
  final double marginY = imgH * 0.15;

  while (poly.length > 4) {
    final int m = poly.length;

    // 1. Find shortest edge
    int shortestEdgeIdx = 0;
    double shortestLen = double.infinity;
    for (int i = 0; i < m; i++) {
      final double len = (poly[(i + 1) % m] - poly[i]).distance;
      if (len < shortestLen) {
        shortestLen = len;
        shortestEdgeIdx = i;
      }
    }

    // Try replacing edge (i -> i+1) with intersection of adjacent edges
    final int prevIdx = (shortestEdgeIdx - 1 + m) % m;
    final int nextIdx = (shortestEdgeIdx + 1) % m;
    final int nextNextIdx = (shortestEdgeIdx + 2) % m;

    final Offset? inter = _intersectSegmentsAsLines(
      poly[prevIdx],
      poly[shortestEdgeIdx],
      poly[nextIdx],
      poly[nextNextIdx],
    );

    final bool validIntersection = inter != null &&
        inter.dx >= -marginX &&
        inter.dx <= imgW + marginX &&
        inter.dy >= -marginY &&
        inter.dy <= imgH + marginY;

    if (validIntersection) {
      // Replace poly[shortestEdgeIdx] with inter and remove poly[nextIdx]
      poly[shortestEdgeIdx] = inter;
      poly.removeAt(nextIdx);
      continue;
    }

    // Fallback: remove vertex contributing minimum triangle area
    int minAreaIdx = 0;
    double minArea = double.infinity;
    for (int i = 0; i < m; i++) {
      final Offset a = poly[(i - 1 + m) % m];
      final Offset b = poly[i];
      final Offset c = poly[(i + 1) % m];
      final double area =
          ((b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx)).abs();
      if (area < minArea) {
        minArea = area;
        minAreaIdx = i;
      }
    }
    poly.removeAt(minAreaIdx);
  }

  return poly.length == 4 ? poly : null;
}

Offset? _intersectSegmentsAsLines(Offset a1, Offset a2, Offset b1, Offset b2) {
  final double d1x = a2.dx - a1.dx;
  final double d1y = a2.dy - a1.dy;
  final double d2x = b2.dx - b1.dx;
  final double d2y = b2.dy - b1.dy;
  final double denom = d1x * d2y - d1y * d2x;
  if (denom.abs() < 1e-6) return null;
  final double t = ((b1.dx - a1.dx) * d2y - (b1.dy - a1.dy) * d2x) / denom;
  return Offset(a1.dx + t * d1x, a1.dy + t * d1y);
}

/// Strategy 2: Casts rays INWARD from all 4 outer image borders (bypassing
/// interior text/photos completely) and fits 4 boundary lines via RANSAC.
List<Offset>? _extractQuadFromInwardRays(
  Float32List gradGx,
  Float32List gradGy,
  Float32List gradMag,
  int w,
  int h,
) {
  // Adaptive gradient threshold using 80th percentile of non-trivial gradients
  final List<double> sampleGrads = [];
  for (int y = 2; y < h - 2; y += 2) {
    final int row = y * w;
    for (int x = 2; x < w - 2; x += 2) {
      final double m = gradMag[row + x];
      if (m > 4.0) sampleGrads.add(m);
    }
  }
  if (sampleGrads.length < 30) return null;
  sampleGrads.sort();
  final double p80 = sampleGrads[(sampleGrads.length * 0.80).floor()];
  final double edgeThreshold = max(14.0, p80 * 0.72);

  const int raysPerSide = 16;
  final List<Offset> topPts = [];
  final List<Offset> bottomPts = [];
  final List<Offset> leftPts = [];
  final List<Offset> rightPts = [];

  final int maxScanY = (h * 0.44).round();
  final int maxScanX = (w * 0.44).round();

  // Top & Bottom inward rays
  for (int i = 0; i < raysPerSide; i++) {
    final int x = (w * (0.12 + 0.76 * (i / (raysPerSide - 1)))).round();

    // Top -> down
    for (int y = 2; y < maxScanY; y++) {
      final int idx = y * w + x;
      final double m = gradMag[idx];
      if (m >= edgeThreshold && gradGy[idx].abs() > gradGx[idx].abs() * 0.55) {
        // Walk to local peak along ray
        int bestY = y;
        double bestM = m;
        for (int k = y + 1; k < min(maxScanY, y + 5); k++) {
          final double mk = gradMag[k * w + x];
          if (mk > bestM) {
            bestM = mk;
            bestY = k;
          }
        }
        topPts.add(Offset(x.toDouble(), bestY.toDouble()));
        break;
      }
    }

    // Bottom -> up
    for (int y = h - 3; y > h - 1 - maxScanY; y--) {
      final int idx = y * w + x;
      final double m = gradMag[idx];
      if (m >= edgeThreshold && gradGy[idx].abs() > gradGx[idx].abs() * 0.55) {
        int bestY = y;
        double bestM = m;
        for (int k = y - 1; k > max(h - 1 - maxScanY, y - 5); k--) {
          final double mk = gradMag[k * w + x];
          if (mk > bestM) {
            bestM = mk;
            bestY = k;
          }
        }
        bottomPts.add(Offset(x.toDouble(), bestY.toDouble()));
        break;
      }
    }
  }

  // Left & Right inward rays
  for (int i = 0; i < raysPerSide; i++) {
    final int y = (h * (0.12 + 0.76 * (i / (raysPerSide - 1)))).round();

    // Left -> right
    for (int x = 2; x < maxScanX; x++) {
      final int idx = y * w + x;
      final double m = gradMag[idx];
      if (m >= edgeThreshold && gradGx[idx].abs() > gradGy[idx].abs() * 0.55) {
        int bestX = x;
        double bestM = m;
        for (int k = x + 1; k < min(maxScanX, x + 5); k++) {
          final double mk = gradMag[y * w + k];
          if (mk > bestM) {
            bestM = mk;
            bestX = k;
          }
        }
        leftPts.add(Offset(bestX.toDouble(), y.toDouble()));
        break;
      }
    }

    // Right -> left
    for (int x = w - 3; x > w - 1 - maxScanX; x--) {
      final int idx = y * w + x;
      final double m = gradMag[idx];
      if (m >= edgeThreshold && gradGx[idx].abs() > gradGy[idx].abs() * 0.55) {
        int bestX = x;
        double bestM = m;
        for (int k = x - 1; k > max(w - 1 - maxScanX, x - 5); k--) {
          final double mk = gradMag[y * w + k];
          if (mk > bestM) {
            bestM = mk;
            bestX = k;
          }
        }
        rightPts.add(Offset(bestX.toDouble(), y.toDouble()));
        break;
      }
    }
  }

  if (topPts.length < 4 ||
      bottomPts.length < 4 ||
      leftPts.length < 4 ||
      rightPts.length < 4) {
    return null;
  }

  final lineT = _fitLineRansac(topPts, inlierThreshold: 3.5);
  final lineB = _fitLineRansac(bottomPts, inlierThreshold: 3.5);
  final lineL = _fitLineRansac(leftPts, inlierThreshold: 3.5);
  final lineR = _fitLineRansac(rightPts, inlierThreshold: 3.5);

  if (lineT == null || lineB == null || lineL == null || lineR == null) {
    return null;
  }

  final tl = _intersectGeneralLines(lineT, lineL);
  final tr = _intersectGeneralLines(lineT, lineR);
  final bl = _intersectGeneralLines(lineB, lineL);
  final br = _intersectGeneralLines(lineB, lineR);

  if (tl == null || tr == null || bl == null || br == null) return null;
  return [tl, tr, bl, br];
}

/// Refines a winning quadrilateral `[TL, TR, BL, BR]` by sampling perpendicular
/// gradient peaks within ±4% around each of its 4 edges and fitting RANSAC lines.
List<Offset>? _refineQuadEdges(
  List<Offset> quad,
  Float32List gradGx,
  Float32List gradGy,
  Float32List gradMag,
  int w,
  int h,
) {
  final double searchRadius = max(4.0, min(w, h) * 0.04);

  _GeneralLine? refineEdge(Offset a, Offset b) {
    final Offset d = b - a;
    final double len = d.distance;
    if (len < 16) return null;
    final double nx = -d.dy / len;
    final double ny = d.dx / len;

    final List<Offset> peakPts = [];
    const int samples = 24;
    for (int i = 2; i < samples - 2; i++) {
      final double t = i / (samples - 1);
      final double bx = a.dx + d.dx * t;
      final double by = a.dy + d.dy * t;

      double bestResponse = 10.0;
      Offset? bestPt;

      for (double s = -searchRadius; s <= searchRadius; s += 1.0) {
        final int px = (bx + nx * s).round();
        final int py = (by + ny * s).round();
        if (px < 1 || px >= w - 1 || py < 1 || py >= h - 1) continue;
        final int idx = py * w + px;
        // Directional gradient projection along edge normal
        final double resp = (gradGx[idx] * nx + gradGy[idx] * ny).abs();
        if (resp > bestResponse) {
          bestResponse = resp;
          bestPt = Offset(px.toDouble(), py.toDouble());
        }
      }
      if (bestPt != null) {
        peakPts.add(bestPt);
      }
    }

    if (peakPts.length < 6) return null;
    return _fitLineRansac(peakPts, inlierThreshold: 2.5);
  }

  final lineT = refineEdge(quad[0], quad[1]);
  final lineR = refineEdge(quad[1], quad[3]);
  final lineB = refineEdge(quad[2], quad[3]);
  final lineL = refineEdge(quad[0], quad[2]);

  if (lineT == null || lineR == null || lineB == null || lineL == null) {
    return null;
  }

  final tl = _intersectGeneralLines(lineT, lineL);
  final tr = _intersectGeneralLines(lineT, lineR);
  final bl = _intersectGeneralLines(lineB, lineL);
  final br = _intersectGeneralLines(lineB, lineR);
  if (tl == null || tr == null || bl == null || br == null) return null;

  return _orderCornersPx([tl, tr, bl, br]);
}

/// General normalized line equation: `a*x + b*y + c = 0` with `a^2 + b^2 = 1`.
class _GeneralLine {
  final double a;
  final double b;
  final double c;
  const _GeneralLine(this.a, this.b, this.c);

  double distanceTo(Offset p) => (a * p.dx + b * p.dy + c).abs();
}

_GeneralLine? _lineFromTwoPoints(Offset p1, Offset p2) {
  final double dx = p2.dx - p1.dx;
  final double dy = p2.dy - p1.dy;
  final double len = sqrt(dx * dx + dy * dy);
  if (len < 1e-4) return null;
  final double a = -dy / len;
  final double b = dx / len;
  final double c = -(a * p1.dx + b * p1.dy);
  return _GeneralLine(a, b, c);
}

/// Deterministic RANSAC line fitting (evaluates pairs, picks max-inlier set,
/// then refits via orthogonal total least squares on the inliers).
_GeneralLine? _fitLineRansac(List<Offset> pts,
    {required double inlierThreshold}) {
  final int n = pts.length;
  if (n < 2) return null;

  List<Offset> bestInliers = const [];
  for (int i = 0; i < n; i++) {
    for (int j = i + 1; j < n; j++) {
      final line = _lineFromTwoPoints(pts[i], pts[j]);
      if (line == null) continue;
      final List<Offset> inliers = [];
      for (int k = 0; k < n; k++) {
        if (line.distanceTo(pts[k]) <= inlierThreshold) {
          inliers.add(pts[k]);
        }
      }
      if (inliers.length > bestInliers.length) {
        bestInliers = inliers;
      }
    }
  }

  if (bestInliers.length < 2) return null;

  // Orthogonal total least squares fit on inliers (2D PCA)
  double meanX = 0, meanY = 0;
  for (final p in bestInliers) {
    meanX += p.dx;
    meanY += p.dy;
  }
  meanX /= bestInliers.length;
  meanY /= bestInliers.length;

  double sxx = 0, syy = 0, sxy = 0;
  for (final p in bestInliers) {
    final double dx = p.dx - meanX;
    final double dy = p.dy - meanY;
    sxx += dx * dx;
    syy += dy * dy;
    sxy += dx * dy;
  }

  // Normal vector is the eigenvector corresponding to the smaller eigenvalue
  final double theta = 0.5 * atan2(2 * sxy, sxx - syy);
  final double a = -sin(theta);
  final double b = cos(theta);
  final double c = -(a * meanX + b * meanY);
  return _GeneralLine(a, b, c);
}

Offset? _intersectGeneralLines(_GeneralLine l1, _GeneralLine l2) {
  final double det = l1.a * l2.b - l2.a * l1.b;
  if (det.abs() < 1e-6) return null;
  final double x = (l1.b * l2.c - l2.b * l1.c) / det;
  final double y = (l2.a * l1.c - l1.a * l2.c) / det;
  return Offset(x, y);
}

/// Orders 4 pixel-space points into canonical `[TL, TR, BL, BR]`.
List<Offset>? _orderCornersPx(List<Offset> pts) {
  if (pts.length != 4) return null;
  // Compute centroid and sort clockwise around centroid
  double cx = 0, cy = 0;
  for (final p in pts) {
    cx += p.dx;
    cy += p.dy;
  }
  cx /= 4.0;
  cy /= 4.0;

  final sorted = List<Offset>.from(pts)
    ..sort((a, b) =>
        atan2(a.dy - cy, a.dx - cx).compareTo(atan2(b.dy - cy, b.dx - cx)));

  // In image coordinates (Y down), atan2 increases clockwise starting from -pi (TL area).
  // Find TL as vertex with minimum (x + y).
  int tlIdx = 0;
  double minSum = double.infinity;
  for (int i = 0; i < 4; i++) {
    final double s = sorted[i].dx + sorted[i].dy;
    if (s < minSum) {
      minSum = s;
      tlIdx = i;
    }
  }

  final Offset tl = sorted[tlIdx];
  final Offset tr = sorted[(tlIdx + 1) % 4];
  final Offset br = sorted[(tlIdx + 2) % 4];
  final Offset bl = sorted[(tlIdx + 3) % 4];

  return [tl, tr, bl, br];
}

/// Checks if a quadrilateral in cyclic order `(tl, tr, br, bl)` is strictly convex
/// and has non-trivial area.
bool _isQuadConvexAndValid(Offset tl, Offset tr, Offset br, Offset bl) {
  final pts = [tl, tr, br, bl];
  int sign = 0;
  for (int i = 0; i < 4; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % 4];
    final c = pts[(i + 2) % 4];
    final double cross =
        (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
    if (cross.abs() < 1e-6) return false;
    final int curSign = cross > 0 ? 1 : -1;
    if (sign == 0) {
      sign = curSign;
    } else if (curSign != sign) {
      return false;
    }
  }
  return true;
}

/// Scores a candidate `[TL, TR, BL, BR]` quadrilateral using strict geometric
/// validation + edge-aligned Sobel gradient strength + interior/exterior contrast.
/// Returns `-1.0` if the candidate violates any geometric invariant.
double _scoreQuadCandidate(
  List<Offset> quad,
  Float32List gradGx,
  Float32List gradGy,
  Float32List gradMag,
  Uint8List r,
  Uint8List g,
  Uint8List b,
  int w,
  int h,
) {
  final Offset tl = quad[0];
  final Offset tr = quad[1];
  final Offset bl = quad[2];
  final Offset br = quad[3];

  // 1. Bounds check (allow tiny 3% overshoot before clamping)
  final double tolX = w * 0.03;
  final double tolY = h * 0.03;
  for (final p in quad) {
    if (p.dx < -tolX ||
        p.dx > w + tolX ||
        p.dy < -tolY ||
        p.dy > h + tolY) {
      return -1.0;
    }
  }

  // 2. Strict convexity
  if (!_isQuadConvexAndValid(tl, tr, br, bl)) return -1.0;

  // 3. Area check (14%..97% of image)
  final double area = 0.5 *
      ((tl.dx * tr.dy - tr.dx * tl.dy) +
              (tr.dx * br.dy - br.dx * tr.dy) +
              (br.dx * bl.dy - bl.dx * br.dy) +
              (bl.dx * tl.dy - tl.dx * bl.dy))
          .abs();
  final double areaRatio = area / (w * h);
  if (areaRatio < 0.14 || areaRatio > 0.97) return -1.0;

  // 4. Minimum edge lengths (>= 16% of min image dimension)
  final double minEdgeLen = min(w, h) * 0.16;
  final edges = [
    [tl, tr],
    [tr, br],
    [br, bl],
    [bl, tl],
  ];
  for (final e in edges) {
    if ((e[1] - e[0]).distance < minEdgeLen) return -1.0;
  }

  // 5. Interior corner angles must be realistic perspective angles (52°..128°)
  final cyclic = [tl, tr, br, bl];
  for (int i = 0; i < 4; i++) {
    final prev = cyclic[(i + 3) % 4];
    final cur = cyclic[i];
    final next = cyclic[(i + 1) % 4];
    final v1 = prev - cur;
    final v2 = next - cur;
    final double denom = v1.distance * v2.distance;
    if (denom < 1e-4) return -1.0;
    final double cosAngle =
        ((v1.dx * v2.dx + v1.dy * v2.dy) / denom).clamp(-1.0, 1.0);
    final double angleDeg = acos(cosAngle) * 180.0 / pi;
    if (angleDeg < 52.0 || angleDeg > 128.0) return -1.0;
  }

  // 6. Sample perpendicular Sobel response & inside-vs-outside color contrast along all 4 edges
  final Offset centroid = Offset(
    (tl.dx + tr.dx + bl.dx + br.dx) / 4.0,
    (tl.dy + tr.dy + bl.dy + br.dy) / 4.0,
  );

  double totalEdgeGrad = 0.0;
  double minEdgeGrad = double.infinity;
  double totalContrast = 0.0;

  for (final e in edges) {
    final Offset a = e[0];
    final Offset bPt = e[1];
    final Offset d = bPt - a;
    final double len = d.distance;
    double nx = -d.dy / len;
    double ny = d.dx / len;
    // Orient normal pointing INWARD toward centroid
    final Offset mid = Offset((a.dx + bPt.dx) * 0.5, (a.dy + bPt.dy) * 0.5);
    if ((centroid.dx - mid.dx) * nx + (centroid.dy - mid.dy) * ny < 0) {
      nx = -nx;
      ny = -ny;
    }

    double edgeGradSum = 0.0;
    double edgeContrastSum = 0.0;
    int validSamples = 0;
    const int samples = 20;

    for (int s = 2; s < samples - 2; s++) {
      final double t = s / (samples - 1);
      final double px = a.dx + d.dx * t;
      final double py = a.dy + d.dy * t;

      // Best perpendicular gradient within ±2px of edge
      double peak = 0.0;
      for (int off = -2; off <= 2; off++) {
        final int sx = (px + nx * off).round();
        final int sy = (py + ny * off).round();
        if (sx >= 1 && sx < w - 1 && sy >= 1 && sy < h - 1) {
          final int idx = sy * w + sx;
          final double proj = (gradGx[idx] * nx + gradGy[idx] * ny).abs();
          if (proj > peak) peak = proj;
        }
      }
      edgeGradSum += peak;

      // Inside (+5px) vs outside (-5px) RGB distance
      final int inX = (px + nx * 5.0).round().clamp(0, w - 1);
      final int inY = (py + ny * 5.0).round().clamp(0, h - 1);
      final int outX = (px - nx * 5.0).round().clamp(0, w - 1);
      final int outY = (py - ny * 5.0).round().clamp(0, h - 1);
      final int inIdx = inY * w + inX;
      final int outIdx = outY * w + outX;

      final double dr = (r[inIdx] - r[outIdx]).toDouble();
      final double dg = (g[inIdx] - g[outIdx]).toDouble();
      final double db = (b[inIdx] - b[outIdx]).toDouble();
      edgeContrastSum += sqrt(dr * dr + dg * dg + db * db) * 0.58;
      validSamples++;
    }

    final double avgGrad =
        validSamples > 0 ? edgeGradSum / validSamples : 0.0;
    final double avgContrast =
        validSamples > 0 ? edgeContrastSum / validSamples : 0.0;

    totalEdgeGrad += avgGrad;
    if (avgGrad < minEdgeGrad) minEdgeGrad = avgGrad;
    totalContrast += avgContrast;
  }

  final double meanGrad = totalEdgeGrad / 4.0;
  final double meanContrast = totalContrast / 4.0;

  // Favor candidates where ALL 4 edges are strong (minEdgeGrad),
  // contrast across the border is clear, and document area is substantial.
  final double areaWeight = 0.75 + 0.35 * areaRatio;
  return (meanGrad * 0.55 + minEdgeGrad * 0.45 + meanContrast * 0.35) *
      areaWeight;
}

class Line {
  final double slope;
  final double intercept;
  final bool isVertical;

  Line(this.slope, this.intercept, {required this.isVertical});
}
