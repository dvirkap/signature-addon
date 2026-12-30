import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_theme.dart';
import 'main.dart' show appLanguage, getStr, isRtl;

/// Represents a single stroke drawn on the canvas (either pen or eraser).
class DrawStroke {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final bool isEraser;

  DrawStroke({
    required this.points,
    required this.color,
    required this.strokeWidth,
    this.isEraser = false,
  });
}

class SignatureDrawScreen extends StatefulWidget {
  const SignatureDrawScreen({super.key});

  @override
  State<SignatureDrawScreen> createState() => _SignatureDrawScreenState();
}

class _SignatureDrawScreenState extends State<SignatureDrawScreen> {
  // Drawing state
  final List<DrawStroke> _strokes = [];
  final List<DrawStroke> _redoStack = [];
  DrawStroke? _currentStroke;
  bool _isSaving = false;

  // Tool settings
  bool _isEraser = false;
  Color _selectedColor = const Color(0xFF0F172A); // Elegant dark slate/black
  double _penWidth = 4.0;
  double _eraserWidth = 18.0;

  // Available Ink Colors
  static const List<Color> _inkColors = [
    Color(0xFF0F172A), // Black / Slate
    Color(0xFF1E3A8A), // Navy Blue
    Color(0xFF2563EB), // Royal Blue
    Color(0xFFB91C1C), // Deep Red / Stamp
  ];

  // Available Stroke Widths
  static const List<double> _strokeWidths = [2.5, 4.5, 7.0];
  static const List<double> _eraserWidths = [12.0, 22.0, 36.0];

  @override
  void initState() {
    super.initState();
    // Force Landscape mode for maximum signature area
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    // Restore default portrait / multi orientations
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  void _onPanStart(DragDownDetails details, BuildContext canvasContext) {
    final RenderBox renderBox = canvasContext.findRenderObject() as RenderBox;
    final localPosition = renderBox.globalToLocal(details.globalPosition);

    setState(() {
      _currentStroke = DrawStroke(
        points: [localPosition],
        color: _selectedColor,
        strokeWidth: _isEraser ? _eraserWidth : _penWidth,
        isEraser: _isEraser,
      );
      _redoStack.clear();
    });
  }

  void _onPanUpdate(DragUpdateDetails details, BuildContext canvasContext) {
    if (_currentStroke == null) return;
    final RenderBox renderBox = canvasContext.findRenderObject() as RenderBox;
    final localPosition = renderBox.globalToLocal(details.globalPosition);

    // Filter out very tiny movements to keep rendering fast and smooth
    if (_currentStroke!.points.isNotEmpty) {
      final lastPoint = _currentStroke!.points.last;
      if ((lastPoint - localPosition).distanceSquared < 1.0) return;
    }

    setState(() {
      _currentStroke!.points.add(localPosition);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (_currentStroke != null && _currentStroke!.points.isNotEmpty) {
      setState(() {
        _strokes.add(_currentStroke!);
        _currentStroke = null;
      });
    }
  }

  void _undo() {
    if (_strokes.isNotEmpty) {
      setState(() {
        _redoStack.add(_strokes.removeLast());
      });
    }
  }

  void _redo() {
    if (_redoStack.isNotEmpty) {
      setState(() {
        _strokes.add(_redoStack.removeLast());
      });
    }
  }

  Future<void> _clearCanvas() async {
    if (_strokes.isEmpty && _currentStroke == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(getStr('clear_canvas')),
        content: Text(getStr('confirm_clear_canvas')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(getStr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(getStr('clear_canvas')),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      setState(() {
        _redoStack.clear();
        _strokes.clear();
        _currentStroke = null;
      });
    }
  }

  bool _hasValidDrawing() {
    final allStrokes = [..._strokes, if (_currentStroke != null) _currentStroke!];
    return allStrokes.any((s) => !s.isEraser && s.points.isNotEmpty);
  }

  Future<void> _saveAndReturn() async {
    if (_isSaving) return;
    if (!_hasValidDrawing()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('signature_empty_warning')),
          backgroundColor: Colors.redAccent,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    _isSaving = true;
    try {
      // Export cropped signature image
      final Uint8List? pngBytes = await _exportCroppedSignature();
      if (pngBytes != null && mounted) {
        Navigator.pop(context, pngBytes);
        return;
      }
    } finally {
      if (mounted) {
        _isSaving = false;
      }
    }
  }

  Future<Uint8List?> _exportCroppedSignature() async {
    final allStrokes = [..._strokes, if (_currentStroke != null) _currentStroke!];
    if (allStrokes.isEmpty) return null;

    // Calculate exact mathematical path bounds
    final fullPath = Path();
    double maxStrokeWidth = 4.0;
    bool hasVisibleStroke = false;

    for (final stroke in allStrokes) {
      if (stroke.isEraser || stroke.points.isEmpty) continue;
      hasVisibleStroke = true;
      if (stroke.strokeWidth > maxStrokeWidth) {
        maxStrokeWidth = stroke.strokeWidth;
      }
      if (stroke.points.length == 1) {
        final pt = stroke.points.first;
        fullPath.addOval(Rect.fromCircle(center: pt, radius: stroke.strokeWidth / 2));
      } else {
        fullPath.moveTo(stroke.points.first.dx, stroke.points.first.dy);
        for (int i = 1; i < stroke.points.length; i++) {
          final p0 = stroke.points[i - 1];
          final p1 = stroke.points[i];
          final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
          fullPath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
        }
        fullPath.lineTo(stroke.points.last.dx, stroke.points.last.dy);
      }
    }

    if (!hasVisibleStroke) return null;

    // Exact bounding rectangle inflated by stroke thickness and small margin
    final Rect rawBounds = fullPath.getBounds();
    final double padding = (maxStrokeWidth / 2.0) + 6.0;
    final Rect boundingBox = rawBounds.inflate(padding);

    final double cropWidth = boundingBox.width.clamp(30.0, 4000.0);
    final double cropHeight = boundingBox.height.clamp(30.0, 4000.0);
    const double scale = 2.0;

    final int targetWidth = (cropWidth * scale).round();
    final int targetHeight = (cropHeight * scale).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
    );

    // Apply 2x scale so the drawing fills 100% of the target image
    canvas.scale(scale, scale);

    // Save isolated layer for BlendMode.clear eraser support (null bounds covers entire layer safely)
    canvas.saveLayer(null, Paint());

    // Shift coordinates so bounding box starts at (0, 0)
    canvas.translate(-boundingBox.left, -boundingBox.top);

    for (final stroke in allStrokes) {
      _paintStroke(canvas, stroke);
    }

    canvas.restore();

    final picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(targetWidth, targetHeight);
    picture.dispose();

    try {
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  static void _paintStroke(Canvas canvas, DrawStroke stroke) {
    if (stroke.points.isEmpty) return;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke.strokeWidth;

    if (stroke.isEraser) {
      paint.blendMode = BlendMode.clear;
      paint.color = const Color(0x00000000);
    } else {
      paint.blendMode = BlendMode.srcOver;
      paint.color = stroke.color;
    }

    if (stroke.points.length == 1) {
      // Draw a single point / dot
      final pt = stroke.points.first;
      canvas.drawCircle(
        pt,
        stroke.strokeWidth / 2,
        Paint()
          ..style = PaintingStyle.fill
          ..blendMode = stroke.isEraser ? BlendMode.clear : BlendMode.srcOver
          ..color = stroke.isEraser ? const Color(0x00000000) : stroke.color,
      );
      return;
    }

    final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
    for (int i = 1; i < stroke.points.length; i++) {
      final p0 = stroke.points[i - 1];
      final p1 = stroke.points[i];
      // Smooth curve with quadratic bezier midpoint
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.lineTo(stroke.points.last.dx, stroke.points.last.dy);
    canvas.drawPath(path, paint);
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final allStrokes = [..._strokes, if (_currentStroke != null) _currentStroke!];

    final c = AppColors.of(context);

    return PopScope(
      canPop: true,
      child: Directionality(
        textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: c.canvasBg,
          body: SafeArea(
            child: Row(
              children: [
                // Side Toolbar (Tools, Colors, Stroke widths)
                _buildSidebar(context),

                // Main Drawing Area
                Expanded(
                  child: Column(
                    children: [
                      // Top Action Bar (Cancel, Undo, Redo, Clear, Save)
                      _buildTopBar(context),

                      // Signature Canvas
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 16, 12),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(AppRadius.card),
                              border: Border.all(color: c.border, width: 1.2),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: Stack(
                                children: [
                                  // Background watermark / baseline guide
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _CanvasGuidePainter(
                                        hintText: getStr('draw_signature_hint'),
                                      ),
                                    ),
                                  ),

                                  // Active Interactive Drawing Canvas
                                  Positioned.fill(
                                    child: Builder(
                                      builder: (canvasCtx) {
                                        return GestureDetector(
                                          onPanDown: (d) => _onPanStart(d, canvasCtx),
                                          onPanUpdate: (d) => _onPanUpdate(d, canvasCtx),
                                          onPanEnd: _onPanEnd,
                                          child: CustomPaint(
                                            painter: _SignatureCanvasPainter(
                                              strokes: allStrokes,
                                            ),
                                            size: Size.infinite,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final c = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.close_rounded, color: c.textSecondary, size: 26),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: getStr('cancel'),
            onPressed: () => Navigator.pop(context),
          ),
          const SizedBox(width: 8),
          Text(
            getStr('draw_signature'),
            style: TextStyle(color: c.textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          IconButton(
            icon: Icon(
              Icons.undo_rounded,
              color: _strokes.isNotEmpty ? c.textPrimary : c.border,
              size: 24,
            ),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: getStr('undo_last'),
            onPressed: _strokes.isNotEmpty ? _undo : null,
          ),
          IconButton(
            icon: Icon(
              Icons.redo_rounded,
              color: _redoStack.isNotEmpty ? c.textPrimary : c.border,
              size: 24,
            ),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Redo',
            onPressed: _redoStack.isNotEmpty ? _redo : null,
          ),
          IconButton(
            icon: Icon(
              Icons.delete_outline_rounded,
              color: _strokes.isNotEmpty ? c.danger : c.border,
              size: 24,
            ),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: getStr('clear_canvas'),
            onPressed: _strokes.isNotEmpty ? _clearCanvas : null,
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
            onPressed: _saveAndReturn,
            icon: const Icon(Icons.check_rounded, size: 20),
            label: Text(getStr('save')),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(BuildContext context) {
    final c = AppColors.of(context);

    return Container(
      width: 76,
      margin: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: c.border, width: 1),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          // Tool Toggle: Pen vs Eraser
          _buildToolToggle(
            icon: Icons.edit_rounded,
            isSelected: !_isEraser,
            label: getStr('pen'),
            onTap: () => setState(() => _isEraser = false),
          ),
          const SizedBox(height: 8),
          _buildToolToggle(
            icon: Icons.auto_fix_high_rounded,
            isSelected: _isEraser,
            label: getStr('eraser'),
            onTap: () => setState(() => _isEraser = true),
          ),

          Divider(
            color: c.border,
            height: 20,
            indent: 10,
            endIndent: 10,
          ),

          // Color picker if Pen is selected, or Eraser size if Eraser is selected
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  if (!_isEraser) ...[
                    // Colors
                    for (final color in _inkColors)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedColor = color),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _selectedColor == color ? c.brandPrimary : c.border,
                                width: _selectedColor == color ? 2.5 : 1.0,
                              ),
                            ),
                            child: _selectedColor == color
                                ? const Icon(Icons.check, size: 16, color: Colors.white)
                                : null,
                          ),
                        ),
                      ),

                    Divider(
                      color: c.border,
                      height: 16,
                      indent: 10,
                      endIndent: 10,
                    ),

                    // Pen Widths
                    for (int i = 0; i < _strokeWidths.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: GestureDetector(
                          onTap: () => setState(() => _penWidth = _strokeWidths[i]),
                          child: Container(
                            width: 40,
                            height: 32,
                            decoration: BoxDecoration(
                              color: _penWidth == _strokeWidths[i]
                                  ? c.brandPrimarySubtle
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(AppRadius.chip),
                            ),
                            alignment: Alignment.center,
                            child: Container(
                              width: 18,
                              height: _strokeWidths[i] + 1.0,
                              decoration: BoxDecoration(
                                color: c.textPrimary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ] else ...[
                    // Eraser Sizes
                    for (int i = 0; i < _eraserWidths.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: GestureDetector(
                          onTap: () => setState(() => _eraserWidth = _eraserWidths[i]),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: _eraserWidth == _eraserWidths[i]
                                  ? c.brandPrimarySubtle
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Container(
                              width: (i + 1) * 8.0,
                              height: (i + 1) * 8.0,
                              decoration: BoxDecoration(
                                color: c.textSecondary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: c.textPrimary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _buildToolToggle({
    required IconData icon,
    required bool isSelected,
    required String label,
    required VoidCallback onTap,
  }) {
    final c = AppColors.of(context);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 56,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? c.brandPrimary : c.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: isSelected ? c.brandPrimary : c.border,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: isSelected ? c.onBrandPrimary : c.textSecondary,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? c.onBrandPrimary : c.textSecondary,
              ),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom painter for the interactive signature canvas layer
class _SignatureCanvasPainter extends CustomPainter {
  final List<DrawStroke> strokes;

  _SignatureCanvasPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    // Isolate transparent layer for BlendMode.clear eraser
    canvas.saveLayer(Rect.fromLTWH(0, 0, size.width, size.height), Paint());

    for (final stroke in strokes) {
      _SignatureDrawScreenState._paintStroke(canvas, stroke);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SignatureCanvasPainter oldDelegate) => true;
}

/// Custom painter for the subtle baseline guide & signature watermark hint
class _CanvasGuidePainter extends CustomPainter {
  final String hintText;

  _CanvasGuidePainter({required this.hintText});

  @override
  void paint(Canvas canvas, Size size) {
    // Draw subtle dashed baseline at 72% height
    final double baselineY = size.height * 0.72;
    final linePaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.35)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const double dashWidth = 8.0;
    const double dashSpace = 6.0;
    const double startX = 40.0;
    final double endX = size.width - 40.0;
    double currentX = startX;

    while (currentX < endX) {
      canvas.drawLine(
        Offset(currentX, baselineY),
        Offset((currentX + dashWidth).clamp(startX, endX), baselineY),
        linePaint,
      );
      currentX += dashWidth + dashSpace;
    }

    // Draw small '✕' signature point marker on the baseline start
    final textPainter = TextPainter(
      text: TextSpan(
        text: '✕  $hintText',
        style: TextStyle(
          color: Colors.grey.withValues(alpha: 0.4),
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(startX, baselineY + 8),
    );
  }

  @override
  bool shouldRepaint(covariant _CanvasGuidePainter oldDelegate) => false;
}
