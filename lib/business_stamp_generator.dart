import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'main.dart'; // For getStr, appLanguage, SignatureStorage

enum StampShape {
  doubleCircle,
  oval,
  roundedRectangle,
}

class BusinessStampGeneratorScreen extends StatefulWidget {
  const BusinessStampGeneratorScreen({super.key});

  @override
  State<BusinessStampGeneratorScreen> createState() => _BusinessStampGeneratorScreenState();
}

class _BusinessStampGeneratorScreenState extends State<BusinessStampGeneratorScreen> {
  final TextEditingController _businessNameController = TextEditingController(text: 'שם העסק בע"מ');
  final TextEditingController _idNumberController = TextEditingController(text: 'ח.פ / ע.מ 512345678');
  final TextEditingController _centerTextController = TextEditingController(text: 'התקבל');

  StampShape _shape = StampShape.doubleCircle;
  Color _inkColor = const Color(0xFF1E3A8A); // Classic Stamp Navy
  bool _includeDate = true;
  bool _isSaving = false;

  final List<Color> _availableColors = [
    const Color(0xFF1E3A8A), // Navy Blue
    const Color(0xFFB91C1C), // Crimson Red
    const Color(0xFF15803D), // Forest Green
    const Color(0xFF0F172A), // Slate Black
    const Color(0xFF6D28D9), // Royal Purple
  ];

  final List<String> _quickCenterTextsHe = [
    'התקבל',
    'אושר לתשלום',
    'נחתם',
    'נבדק',
    'טיוטה',
    'העתק נאמן למקור',
  ];

  final List<String> _quickCenterTextsEn = [
    'RECEIVED',
    'APPROVED',
    'SIGNED',
    'VERIFIED',
    'DRAFT',
    'ORIGINAL',
  ];

  @override
  void initState() {
    super.initState();
    final isHe = appLanguage.value == 'he';
    if (!isHe) {
      _businessNameController.text = 'COMPANY NAME LTD';
      _idNumberController.text = 'TAX ID: 123456789';
      _centerTextController.text = 'RECEIVED';
    }
  }

  @override
  void dispose() {
    _businessNameController.dispose();
    _idNumberController.dispose();
    _centerTextController.dispose();
    super.dispose();
  }

  String _getFormattedDate() {
    final now = DateTime.now();
    final d = now.day.toString().padLeft(2, '0');
    final m = now.month.toString().padLeft(2, '0');
    final y = now.year;
    return '$d/$m/$y';
  }

  Future<Uint8List> _generateStampImage() async {
    final recorder = ui.PictureRecorder();
    const double size = 600.0;
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

    final painter = StampPainter(
      businessName: _businessNameController.text.trim(),
      idNumber: _idNumberController.text.trim(),
      centerText: _centerTextController.text.trim(),
      dateText: _includeDate ? _getFormattedDate() : null,
      shape: _shape,
      color: _inkColor,
    );

    painter.paint(canvas, const Size(size, size));
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  Future<void> _saveStamp() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final bytes = await _generateStampImage();
      final label = _businessNameController.text.trim().isNotEmpty
          ? _businessNameController.text.trim()
          : getStr('business_stamp');

      await SignatureStorage.saveSignature(bytes, label: label, process: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(getStr('stamp_saved_success')),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context, bytes);
      }
    } catch (e) {
      debugPrint('Error saving stamp: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${getStr('error')}: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    final quickTexts = isRtl ? _quickCenterTextsHe : _quickCenterTextsEn;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                getStr('business_stamp_generator'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'PRO',
                  style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: _isSaving ? null : _saveStamp,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(color: Color(0xFF6366F1), strokeWidth: 2),
                    )
                  : const Icon(Icons.check, color: Color(0xFF6366F1)),
              label: Text(
                getStr('save_stamp'),
                style: const TextStyle(color: Color(0xFF6366F1), fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Stamp Live Preview Card (Always pure white background so ink is 100% visible)
              Container(
                height: 250,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.3 : 0.06),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: CustomPaint(
                      size: const Size(220, 220),
                      painter: StampPainter(
                        businessName: _businessNameController.text.trim(),
                        idNumber: _idNumberController.text.trim(),
                        centerText: _centerTextController.text.trim(),
                        dateText: _includeDate ? _getFormattedDate() : null,
                        shape: _shape,
                        color: _inkColor,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Shape Selector
              _buildSectionTitle(getStr('stamp_shape')),
              const SizedBox(height: 10),
              Row(
                children: [
                  _buildShapeOption(StampShape.doubleCircle, getStr('shape_circle'), Icons.radio_button_checked),
                  const SizedBox(width: 10),
                  _buildShapeOption(StampShape.oval, getStr('shape_oval'), Icons.circle_outlined),
                  const SizedBox(width: 10),
                  _buildShapeOption(StampShape.roundedRectangle, getStr('shape_rectangle'), Icons.crop_portrait_rounded),
                ],
              ),
              const SizedBox(height: 20),

              // Ink Color Selector
              _buildSectionTitle(getStr('ink_color')),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: _availableColors.map((color) {
                  final isSelected = _inkColor.value == color.value;
                  return GestureDetector(
                    onTap: () => setState(() => _inkColor = color),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? const Color(0xFF6366F1) : Colors.transparent,
                          width: 3,
                        ),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: color.withOpacity(0.5),
                                  blurRadius: 8,
                                  spreadRadius: 2,
                                ),
                              ]
                            : [],
                      ),
                      child: isSelected ? const Icon(Icons.check, color: Colors.white, size: 20) : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),

              // Text Inputs
              _buildSectionTitle(getStr('stamp_details')),
              const SizedBox(height: 10),
              _buildTextField(
                controller: _businessNameController,
                label: getStr('business_name_label'),
                icon: Icons.business,
              ),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _idNumberController,
                label: getStr('business_id_label'),
                icon: Icons.badge,
              ),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _centerTextController,
                label: getStr('center_status_label'),
                icon: Icons.edit_note,
              ),
              const SizedBox(height: 12),

              // Quick Status Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: quickTexts.map((text) {
                    return Padding(
                      padding: const EdgeInsets.only(left: 8.0),
                      child: ActionChip(
                        label: Text(
                          text,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white : const Color(0xFF334155),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        onPressed: () {
                          setState(() {
                            _centerTextController.text = text;
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),

              // Date toggle
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  getStr('include_current_date'),
                  style: TextStyle(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                value: _includeDate,
                activeColor: const Color(0xFF6366F1),
                onChanged: (val) => setState(() => _includeDate = val),
              ),
              const SizedBox(height: 24),

              // Big Save Button
              ElevatedButton.icon(
                onPressed: _isSaving ? null : _saveStamp,
                icon: const Icon(Icons.save_alt),
                label: Text(
                  getStr('save_to_stamp_bank'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 3,
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      title,
      style: TextStyle(
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
    );
  }

  Widget _buildShapeOption(StampShape shape, String label, IconData icon) {
    final isSelected = _shape == shape;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _shape = shape),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF6366F1)
                : (isDark ? const Color(0xFF1E293B) : Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF6366F1)
                  : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              width: 1.2,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF6366F1).withOpacity(0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : [],
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: isSelected
                    ? Colors.white
                    : (isDark ? Colors.white70 : const Color(0xFF64748B)),
                size: 24,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected
                      ? Colors.white
                      : (isDark ? Colors.grey[300] : const Color(0xFF334155)),
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return TextField(
      controller: controller,
      style: TextStyle(
        color: isDark ? Colors.white : const Color(0xFF0F172A),
        fontSize: 14,
      ),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          fontSize: 13,
        ),
        prefixIcon: Icon(icon, color: const Color(0xFF6366F1), size: 20),
        filled: true,
        fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: Color(0xFF6366F1),
            width: 1.5,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }
}

class StampPainter extends CustomPainter {
  final String businessName;
  final String idNumber;
  final String centerText;
  final String? dateText;
  final StampShape shape;
  final Color color;

  StampPainter({
    required this.businessName,
    required this.idNumber,
    required this.centerText,
    this.dateText,
    required this.shape,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double center = size.width / 2;
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    final thinStrokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    switch (shape) {
      case StampShape.doubleCircle:
        _paintDoubleCircle(canvas, size, center, strokePaint, thinStrokePaint);
        break;
      case StampShape.oval:
        _paintOval(canvas, size, center, strokePaint, thinStrokePaint);
        break;
      case StampShape.roundedRectangle:
        _paintRoundedRect(canvas, size, strokePaint, thinStrokePaint);
        break;
    }
  }

  void _paintDoubleCircle(
    Canvas canvas,
    Size size,
    double center,
    Paint strokePaint,
    Paint thinStrokePaint,
  ) {
    final double outerRadius = size.width * 0.44;
    final double innerRadius = size.width * 0.35;

    // Draw outer thick & inner thin circles
    canvas.drawCircle(Offset(center, center), outerRadius, strokePaint);
    canvas.drawCircle(Offset(center, center), innerRadius, thinStrokePaint);

    // Draw decorative stars at left and right
    _drawStar(canvas, Offset(center - (outerRadius + innerRadius) / 2, center), 6, color);
    _drawStar(canvas, Offset(center + (outerRadius + innerRadius) / 2, center), 6, color);

    // Draw curved top text (Business Name)
    _drawCurvedText(
      canvas,
      businessName,
      Offset(center, center),
      (outerRadius + innerRadius) / 2,
      isTop: true,
      color: color,
    );

    // Draw curved bottom text (ID Number)
    _drawCurvedText(
      canvas,
      idNumber,
      Offset(center, center),
      (outerRadius + innerRadius) / 2,
      isTop: false,
      color: color,
    );

    // Draw Center Status Box / Text
    _drawCenterContent(canvas, Offset(center, center), innerRadius * 1.5, innerRadius * 0.8);
  }

  void _paintOval(
    Canvas canvas,
    Size size,
    double center,
    Paint strokePaint,
    Paint thinStrokePaint,
  ) {
    final outerRect = Rect.fromCenter(
      center: Offset(center, center),
      width: size.width * 0.9,
      height: size.height * 0.7,
    );
    final innerRect = Rect.fromCenter(
      center: Offset(center, center),
      width: size.width * 0.76,
      height: size.height * 0.56,
    );

    canvas.drawOval(outerRect, strokePaint);
    canvas.drawOval(innerRect, thinStrokePaint);

    // Top business text
    _drawStraightText(
      canvas,
      businessName,
      Offset(center, center - size.height * 0.23),
      fontSize: size.width * 0.055,
      isBold: true,
    );

    // Bottom ID text
    _drawStraightText(
      canvas,
      idNumber,
      Offset(center, center + size.height * 0.23),
      fontSize: size.width * 0.045,
      isBold: false,
    );

    // Center content
    _drawCenterContent(canvas, Offset(center, center), size.width * 0.6, size.height * 0.35);
  }

  void _paintRoundedRect(
    Canvas canvas,
    Size size,
    Paint strokePaint,
    Paint thinStrokePaint,
  ) {
    final double center = size.width / 2;
    final outerRect = Rect.fromCenter(
      center: Offset(center, center),
      width: size.width * 0.9,
      height: size.height * 0.65,
    );
    final innerRect = Rect.fromCenter(
      center: Offset(center, center),
      width: size.width * 0.82,
      height: size.height * 0.57,
    );

    canvas.drawRRect(RRect.fromRectAndRadius(outerRect, const Radius.circular(16)), strokePaint);
    canvas.drawRRect(RRect.fromRectAndRadius(innerRect, const Radius.circular(12)), thinStrokePaint);

    _drawStraightText(
      canvas,
      businessName,
      Offset(center, center - size.height * 0.19),
      fontSize: size.width * 0.055,
      isBold: true,
    );

    _drawStraightText(
      canvas,
      idNumber,
      Offset(center, center + size.height * 0.19),
      fontSize: size.width * 0.045,
      isBold: false,
    );

    _drawCenterContent(canvas, Offset(center, center), size.width * 0.65, size.height * 0.32);
  }

  void _drawCenterContent(Canvas canvas, Offset center, double width, double height) {
    final dividerPaint = Paint()
      ..color = color
      ..strokeWidth = 1.5;

    // Horizontal top and bottom divider lines
    canvas.drawLine(
      Offset(center.dx - width / 2, center.dy - height * 0.45),
      Offset(center.dx + width / 2, center.dy - height * 0.45),
      dividerPaint,
    );
    canvas.drawLine(
      Offset(center.dx - width / 2, center.dy + height * 0.45),
      Offset(center.dx + width / 2, center.dy + height * 0.45),
      dividerPaint,
    );

    // Main status text
    _drawStraightText(
      canvas,
      centerText,
      dateText != null ? Offset(center.dx, center.dy - 10) : center,
      fontSize: 22,
      isBold: true,
    );

    // Optional Date
    if (dateText != null) {
      _drawStraightText(
        canvas,
        dateText!,
        Offset(center.dx, center.dy + 14),
        fontSize: 13,
        isBold: false,
      );
    }
  }

  void _drawStraightText(
    Canvas canvas,
    String text,
    Offset position, {
    required double fontSize,
    required bool isBold,
  }) {
    if (text.isEmpty) return;
    final textSpan = TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: isBold ? FontWeight.w900 : FontWeight.w600,
        fontFamily: 'Assistant',
      ),
    );
    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    );
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(position.dx - textPainter.width / 2, position.dy - textPainter.height / 2),
    );
  }

  bool _containsRtl(String s) {
    return s.codeUnits.any((code) => (code >= 0x0590 && code <= 0x05FF) || (code >= 0x0600 && code <= 0x06FF));
  }

  void _drawCurvedText(
    Canvas canvas,
    String text,
    Offset center,
    double radius, {
    required bool isTop,
    required Color color,
  }) {
    if (text.trim().isEmpty) return;

    final bool isRtl = _containsRtl(text);
    final chars = text.split('');
    final int count = chars.length;

    // Dynamic total sweep angle based on length and radius
    final double maxSweep = math.pi * 0.75;
    final double charSweep = (14.0 / radius).clamp(0.06, 0.18);
    final double totalSweep = math.min(maxSweep, math.max(0.2, count * charSweep));
    final double step = count > 1 ? (totalSweep / (count - 1)) : 0;

    if (isTop) {
      // Top Arc:
      // Center of top arc is -pi/2 (-90 deg, 12 o'clock).
      // Left side is (-pi/2 - totalSweep/2) (around 10 o'clock).
      // Right side is (-pi/2 + totalSweep/2) (around 2 o'clock).
      // For RTL (Hebrew): Character 0 starts at Right (2 o'clock) and advances counter-clockwise (-) to Left.
      // For LTR (English): Character 0 starts at Left (10 o'clock) and advances clockwise (+) to Right.
      final double startAngle = isRtl ? (-math.pi / 2 + totalSweep / 2) : (-math.pi / 2 - totalSweep / 2);
      final double angleDir = isRtl ? -1.0 : 1.0;

      for (int i = 0; i < count; i++) {
        final char = chars[i];
        final double charAngle = count == 1 ? -math.pi / 2 : (startAngle + i * step * angleDir);

        final double x = center.dx + radius * math.cos(charAngle);
        final double y = center.dy + radius * math.sin(charAngle);

        canvas.save();
        canvas.translate(x, y);
        // Letter upright rotation tangent to top of circle
        canvas.rotate(charAngle + math.pi / 2);

        final span = TextSpan(
          text: char,
          style: TextStyle(
            color: color,
            fontSize: (radius * 0.16).clamp(11.0, 16.0),
            fontWeight: FontWeight.bold,
            fontFamily: 'Assistant',
          ),
        );
        final painter = TextPainter(
          text: span,
          textDirection: TextDirection.ltr,
        );
        painter.layout();
        painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
        canvas.restore();
      }
    } else {
      // Bottom Arc:
      // Center of bottom arc is +pi/2 (+90 deg, 6 o'clock).
      // Right side is (+pi/2 - totalSweep/2) (around 4 o'clock).
      // Left side is (+pi/2 + totalSweep/2) (around 8 o'clock).
      // To read upright along bottom:
      // For RTL (Hebrew): Character 0 starts at Right (4 o'clock) and advances clockwise (+) to Left (8 o'clock).
      // For LTR (English): Character 0 starts at Left (8 o'clock) and advances counter-clockwise (-) to Right (4 o'clock).
      final double startAngle = isRtl ? (math.pi / 2 - totalSweep / 2) : (math.pi / 2 + totalSweep / 2);
      final double angleDir = isRtl ? 1.0 : -1.0;

      for (int i = 0; i < count; i++) {
        final char = chars[i];
        final double charAngle = count == 1 ? math.pi / 2 : (startAngle + i * step * angleDir);

        final double x = center.dx + radius * math.cos(charAngle);
        final double y = center.dy + radius * math.sin(charAngle);

        canvas.save();
        canvas.translate(x, y);
        // Letter upright rotation tangent to bottom of circle
        canvas.rotate(charAngle - math.pi / 2);

        final span = TextSpan(
          text: char,
          style: TextStyle(
            color: color,
            fontSize: (radius * 0.15).clamp(10.0, 15.0),
            fontWeight: FontWeight.bold,
            fontFamily: 'Assistant',
          ),
        );
        final painter = TextPainter(
          text: span,
          textDirection: TextDirection.ltr,
        );
        painter.layout();
        painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
        canvas.restore();
      }
    }
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path();
    for (int i = 0; i < 5; i++) {
      final double angle = -math.pi / 2 + (i * 4 * math.pi / 5);
      final double x = center.dx + radius * math.cos(angle);
      final double y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant StampPainter oldDelegate) {
    return oldDelegate.businessName != businessName ||
        oldDelegate.idNumber != idNumber ||
        oldDelegate.centerText != centerText ||
        oldDelegate.dateText != dateText ||
        oldDelegate.shape != shape ||
        oldDelegate.color != color;
  }
}
