import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'translations.dart';
import 'page_editor.dart';
import 'signature_draw_screen.dart';
import 'iap_service.dart';
import 'premium_paywall.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:pdfx/pdfx.dart' as pdfx;
import 'package:flutter/rendering.dart';
import 'pdf_tools_service.dart';
import 'business_stamp_generator.dart';
import 'batch_sign_dialog.dart';
import 'pdf_tools_screens.dart';
import 'office_conversion_service.dart';
import 'deep_link_service.dart';

final ValueNotifier<String> appLanguage = ValueNotifier('he');
final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.light);

String getStr(String key) {
  final lang = appLanguage.value;
  return localizedValues[lang]?[key] ?? localizedValues['en']?[key] ?? key;
}

bool isRtl(String langCode) {
  return const ['he', 'ar', 'fa', 'ur', 'yi'].contains(langCode);
}

class AppSettings {
  static Future<File> get _settingsFile async {
    final docDir = await getApplicationDocumentsDirectory();
    return File('${docDir.path}/app_settings.json');
  }

  static Future<Map<String, dynamic>> readSettings() async {
    try {
      final file = await _settingsFile;
      if (await file.exists()) {
        final content = await file.readAsString();
        return json.decode(content) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('Error reading settings: $e');
    }
    return {};
  }

  static Future<void> writeSetting(String key, dynamic value) async {
    try {
      final file = await _settingsFile;
      final settings = await readSettings();
      settings[key] = value;
      await file.writeAsString(json.encode(settings));
    } catch (e) {
      debugPrint('Error writing setting: $e');
    }
  }

  static Future<String> getLanguage() async {
    final settings = await readSettings();
    return settings['language'] ?? 'he';
  }

  static Future<String> getThemeMode() async {
    final settings = await readSettings();
    return settings['theme_mode'] ?? 'light';
  }

  static Future<void> setThemeMode(String mode) async {
    await writeSetting('theme_mode', mode);
  }

  static Future<String> getPrintedName() async {
    final settings = await readSettings();
    return settings['printed_name'] ?? '';
  }
}


class PdfBakeParams {
  final Uint8List pdfBytes;
  final Uint8List signatureBytes;
  final int signatureWidth;
  final int signatureHeight;
  final int pageNumber;
  final double rx;
  final double ry;
  final double rw;
  final double rotation;

  PdfBakeParams({
    required this.pdfBytes,
    required this.signatureBytes,
    required this.signatureWidth,
    required this.signatureHeight,
    required this.pageNumber,
    required this.rx,
    required this.ry,
    required this.rw,
    required this.rotation,
  });
}

class SignatureOverlay {
  final Uint8List signatureBytes;
  final int signatureWidth;
  final int signatureHeight;
  final int pageNumber;
  final double rx;
  final double ry;
  final double rw;
  final double rotation;
  final ui.Image image;

  SignatureOverlay({
    required this.signatureBytes,
    required this.signatureWidth,
    required this.signatureHeight,
    required this.pageNumber,
    required this.rx,
    required this.ry,
    required this.rw,
    required this.rotation,
    required this.image,
  });
}

Uint8List _bakeSignatureCompute(PdfBakeParams params) {
  final document = sf.PdfDocument(inputBytes: params.pdfBytes);
  final pageNumber = params.pageNumber;

  if (pageNumber > 0 && pageNumber <= document.pages.count) {
    final page = document.pages[pageNumber - 1];

    final double pdfWidth = page.size.width;
    final double pdfHeight = page.size.height;

    // Detect page rotation
    int pageRotationDegrees = 0;
    switch (page.rotation) {
      case sf.PdfPageRotateAngle.rotateAngle0:
        pageRotationDegrees = 0;
        break;
      case sf.PdfPageRotateAngle.rotateAngle90:
        pageRotationDegrees = 90;
        break;
      case sf.PdfPageRotateAngle.rotateAngle180:
        pageRotationDegrees = 180;
        break;
      case sf.PdfPageRotateAngle.rotateAngle270:
        pageRotationDegrees = 270;
        break;
    }

    final bool isRotated90or270 = pageRotationDegrees == 90 || pageRotationDegrees == 270;
    final double visualWidth = isRotated90or270 ? pdfHeight : pdfWidth;
    final double visualHeight = isRotated90or270 ? pdfWidth : pdfHeight;

    final double visualCenterX = params.rx * visualWidth;
    final double visualCenterY = params.ry * visualHeight;

    final double visualSigWidth = params.rw * visualWidth;
    final double visualSigHeight = visualSigWidth * (params.signatureHeight / params.signatureWidth);

    double pdfCenterX = visualCenterX;
    double pdfCenterY = visualCenterY;
    double angleInDegrees = (params.rotation * 180 / pi);

    if (pageRotationDegrees == 90) {
      pdfCenterX = visualCenterY;
      pdfCenterY = pdfHeight - visualCenterX;
      angleInDegrees = angleInDegrees - 90;
    } else if (pageRotationDegrees == 180) {
      pdfCenterX = pdfWidth - visualCenterX;
      pdfCenterY = pdfHeight - visualCenterY;
      angleInDegrees = angleInDegrees - 180;
    } else if (pageRotationDegrees == 270) {
      pdfCenterX = pdfWidth - visualCenterY;
      pdfCenterY = visualCenterX;
      angleInDegrees = angleInDegrees - 270;
    }

    print('ISOLATE BAKE DEBUG: pdfSize=${page.size.width}x${page.size.height}, pageRotationDegrees=$pageRotationDegrees, visualWidth=$visualWidth, visualHeight=$visualHeight, rx=${params.rx}, ry=${params.ry}, visualCenterX=$visualCenterX, visualCenterY=$visualCenterY, pdfCenterX=$pdfCenterX, pdfCenterY=$pdfCenterY, rotation=${params.rotation}, angleInDegrees=$angleInDegrees');

    final sf.PdfBitmap image = sf.PdfBitmap(params.signatureBytes);

    page.graphics.save();
    page.graphics.translateTransform(pdfCenterX, pdfCenterY);
    page.graphics.rotateTransform(angleInDegrees);
    page.graphics.drawImage(
      image,
      Rect.fromLTWH(
        -visualSigWidth / 2,
        -visualSigHeight / 2,
        visualSigWidth,
        visualSigHeight,
      ),
    );
    page.graphics.restore();
  }

  final List<int> savedBytes = document.saveSync();
  document.dispose();
  return Uint8List.fromList(savedBytes);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await IapService.instance.initialize();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final lang = await AppSettings.getLanguage();
    appLanguage.value = lang;
    final theme = await AppSettings.getThemeMode();
    final isPro = IapService.instance.isPro.value;
    if (theme == 'dark' && isPro) {
      appThemeMode.value = ThemeMode.dark;
    } else {
      appThemeMode.value = ThemeMode.light;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([appLanguage, appThemeMode]),
      builder: (context, child) {
        final lang = appLanguage.value;
        final currentThemeMode = appThemeMode.value;

        return MaterialApp(
          title: lang == 'he' ? 'FreeSign PDF - פשוט לחתום' : 'FreeSign PDF',
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: appSupportedLanguages.keys.map((code) => Locale(code)).toList(),
          themeMode: currentThemeMode,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Assistant',
            scaffoldBackgroundColor: const Color(0xFFF4F6FB),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF6366F1),
              primary: const Color(0xFF6366F1),
              secondary: const Color(0xFF10B981),
              surface: Colors.white,
              surfaceContainerLow: const Color(0xFFF8FAFD),
              surfaceContainer: const Color(0xFFFFFFFF),
              surfaceContainerHigh: const Color(0xFFF1F5F9),
              onSurface: const Color(0xFF0F172A),
              brightness: Brightness.light,
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFFF4F6FB),
              foregroundColor: Color(0xFF0F172A),
              elevation: 0,
              centerTitle: true,
              iconTheme: IconThemeData(color: Color(0xFF1E1B4B)),
              titleTextStyle: TextStyle(
                fontFamily: 'Assistant',
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            cardTheme: CardThemeData(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Color(0xFFEEF2F6), width: 1.2),
              ),
            ),
            floatingActionButtonTheme: FloatingActionButtonThemeData(
              backgroundColor: const Color(0xFF6366F1),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 3,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Assistant',
            scaffoldBackgroundColor: const Color(0xFF0F172A),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF6366F1),
              primary: const Color(0xFF818CF8),
              secondary: const Color(0xFF34D399),
              surface: const Color(0xFF1E293B),
              surfaceContainerLow: const Color(0xFF182234),
              surfaceContainer: const Color(0xFF1E293B),
              surfaceContainerHigh: const Color(0xFF27354A),
              onSurface: const Color(0xFFF8FAFC),
              brightness: Brightness.dark,
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF0F172A),
              foregroundColor: Color(0xFFF8FAFC),
              elevation: 0,
              centerTitle: true,
              iconTheme: IconThemeData(color: Color(0xFFF8FAFC)),
              titleTextStyle: TextStyle(
                fontFamily: 'Assistant',
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFFF8FAFC),
              ),
            ),
            cardTheme: CardThemeData(
              color: const Color(0xFF1E293B),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Color(0xFF334155), width: 1.2),
              ),
            ),
            floatingActionButtonTheme: FloatingActionButtonThemeData(
              backgroundColor: const Color(0xFF818CF8),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 3,
            ),
          ),
          home: const DashboardScreen(),
        );
      },
    );
  }
}

// Advanced Image Processing to remove background and crop signatures
Future<Uint8List> processSignatureImage(Uint8List originalBytes) async {
  try {
    final codec = await ui.instantiateImageCodec(originalBytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;

    final int width = image.width;
    final int height = image.height;

    final ByteData? bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return originalBytes;

    final Uint8List pixels = bd.buffer.asUint8List();

    // Find dynamic threshold based on maximum brightness (to handle shadows)
    double maxBrightness = 0;
    for (int i = 0; i < pixels.length; i += 4) {
      final double b = (pixels[i] + pixels[i + 1] + pixels[i + 2]) / 3.0;
      if (b > maxBrightness) maxBrightness = b;
    }

    // White paper is usually close to max brightness. Threshold is 45 levels below max.
    final double threshold = maxBrightness - 45.0;
    final double finalThreshold = threshold.clamp(150.0, 215.0);

    int minX = width;
    int maxX = 0;
    int minY = height;
    int maxY = 0;
    bool hasInk = false;

    // Step 1: Filter pixels (transparency & ink contrast boost)
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final int offset = (y * width + x) * 4;
        final int r = pixels[offset];
        final int g = pixels[offset + 1];
        final int b = pixels[offset + 2];
        final int a = pixels[offset + 3];

        if (a < 10) {
          pixels[offset + 3] = 0; // Keep transparent
          continue;
        }

        final double brightness = (r + g + b) / 3.0;

        if (brightness > finalThreshold) {
          pixels[offset + 3] = 0; // Make paper transparent
        } else {
          hasInk = true;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;

          // Increase contrast (sharpen ink lines)
          // Maintain color tone (e.g. blue or black ink) but make it crisper
          final double factor = (brightness / finalThreshold) * 0.4;
          pixels[offset] = (r * factor).toInt().clamp(0, 255);
          pixels[offset + 1] = (g * factor).toInt().clamp(0, 255);
          pixels[offset + 2] = (b * factor).toInt().clamp(0, 255);
          pixels[offset + 3] = 255; // Keep ink fully opaque
        }
      }
    }

    if (!hasInk) return originalBytes;

    // Add a tiny padding margin around signature
    const int padding = 6;
    minX = max(0, minX - padding);
    maxX = min(width - 1, maxX + padding);
    minY = max(0, minY - padding);
    maxY = min(height - 1, maxY + padding);

    final int croppedWidth = maxX - minX + 1;
    final int croppedHeight = maxY - minY + 1;

    if (croppedWidth <= 0 || croppedHeight <= 0) return originalBytes;

    // Copy cropped image content
    final Uint8List croppedPixels = Uint8List(croppedWidth * croppedHeight * 4);
    for (int y = 0; y < croppedHeight; y++) {
      for (int x = 0; x < croppedWidth; x++) {
        final int srcOffset = ((minY + y) * width + (minX + x)) * 4;
        final int destOffset = (y * croppedWidth + x) * 4;

        croppedPixels[destOffset] = pixels[srcOffset];
        croppedPixels[destOffset + 1] = pixels[srcOffset + 1];
        croppedPixels[destOffset + 2] = pixels[srcOffset + 2];
        croppedPixels[destOffset + 3] = pixels[srcOffset + 3];
      }
    }

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      croppedPixels,
      croppedWidth,
      croppedHeight,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final croppedImage = await completer.future;

    final ByteData? pngData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);
    if (pngData == null) return originalBytes;
    return pngData.buffer.asUint8List();
  } catch (e) {
    debugPrint('Error processing signature: $e');
    return originalBytes;
  }
}

// Simple Storage Helper for Signature Images
class SignatureStorage {
  static Future<Directory> get _signaturesDir async {
    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docDir.path}/signatures');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<List<File>> getSignatures() async {
    try {
      final dir = await _signaturesDir;
      final List<FileSystemEntity> list = dir.listSync();
      final List<File> files = [];
      for (var item in list) {
        if (item is File &&
            (item.path.endsWith('.png') ||
                item.path.endsWith('.jpg') ||
                item.path.endsWith('.jpeg'))) {
          files.add(item);
        }
      }
      files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      return files;
    } catch (e) {
      debugPrint('Error getting signatures: $e');
      return [];
    }
  }

  static Future<File> saveSignature(Uint8List bytes, {String? label, bool process = true}) async {
    final dir = await _signaturesDir;
    // Process image: remove background paper, crop to bounds if requested
    final processedBytes = process ? await processSignatureImage(bytes) : bytes;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final String fileName;
    if (label != null && label.isNotEmpty) {
      final encoded = Uri.encodeComponent(label);
      fileName = 'sig_${timestamp}_$encoded.png';
    } else {
      fileName = 'sig_$timestamp.png';
    }
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(processedBytes);
    return file;
  }

  static Future<void> deleteSignature(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Error deleting signature: $e');
    }
  }
}

String getSignatureLabel(File file, String locale) {
  final name = file.path.split('/').last.split('\\').last;
  final parts = name.split('_');
  if (parts.length >= 3) {
    try {
      final labelPart = parts[2].split('.').first;
      final decoded = Uri.decodeComponent(labelPart);
      if (decoded.isNotEmpty) return decoded;
    } catch (e) {
      // ignore
    }
  }
  return locale == 'he' ? 'חתימה/חותמת' : 'Signature/Stamp';
}

String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

String formatDateTime(DateTime dt) {
  final day = dt.day.toString().padLeft(2, '0');
  final month = dt.month.toString().padLeft(2, '0');
  final year = dt.year;
  final hour = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '$day/$month/$year $hour:$min';
}

String getPdfDisplayName(File file) {
  final name = file.path.split('/').last.split('\\').last;
  final regex = RegExp(r'_signed_\d+\.pdf$');
  if (regex.hasMatch(name)) {
    return name.replaceAll(regex, '.pdf');
  }
  return name;
}

Future<String?> _promptSignatureLabel(BuildContext context, String locale) async {
  final controller = TextEditingController();
  final String title = getStr('stamp_label_prompt_title');
  final String hint = getStr('stamp_label_prompt_hint');
  final String cancel = getStr('cancel');
  final String save = getStr('save');

  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => Directionality(
      textDirection: locale == 'he' ? TextDirection.rtl : TextDirection.ltr,
      child: AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: hint,
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(save),
          ),
        ],
      ),
    ),
  );
}

class PlacedSignature {
  final Uint8List bytes;
  final ui.Image image;
  double rx; // relative center X (0.0 to 1.0)
  double ry; // relative center Y (0.0 to 1.0)
  double rw; // relative width on page (0.0 to 1.0)
  double rotation; // In radians
  int pageNumber;

  PlacedSignature({
    required this.bytes,
    required this.image,
    required this.rx,
    required this.ry,
    required this.rw,
    required this.rotation,
    required this.pageNumber,
  });
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  static const MethodChannel _intentChannel = MethodChannel('com.freesignpdf.app/intent');
  bool _isLoading = false;
  List<File> _recentFiles = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _intentChannel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingIntent' && call.arguments is Map) {
        await _processIntentData(call.arguments as Map);
      }
    });
    _handleIncomingIntent();
    _loadRecentFiles();
  }

  Future<void> _loadRecentFiles() async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      if (await archiveDir.exists()) {
        final list = archiveDir.listSync();
        final List<File> files = [];
        for (var item in list) {
          if (item is File && item.path.endsWith('.pdf')) {
            files.add(item);
          }
        }
        files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
        setState(() {
          _recentFiles = files;
        });
      }
    } catch (e) {
      debugPrint('Error loading recent files: $e');
    }
  }

  @override
  void dispose() {
    _intentChannel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _handleIncomingIntent();
    }
  }

  Future<void> _handleIncomingIntent() async {
    try {
      final Map? intentData = await _intentChannel.invokeMethod('getIncomingIntent');
      if (intentData != null) {
        await _processIntentData(intentData);
      }
    } catch (e) {
      debugPrint('Error intent: $e');
    }
  }

  Future<void> _processIntentData(Map intentData) async {
    try {
      if (intentData['deepLinkUri'] != null) {
        final String rawUri = intentData['deepLinkUri'].toString();
        final uri = Uri.tryParse(rawUri);
        if (uri != null) {
          final request = AssistantSignRequest.fromUri(uri);
          if (request != null && mounted) {
            await _handleAssistantDeepLink(request);
          }
        }
      } else if (intentData['filePath'] != null) {
        final String path = intentData['filePath'];
        final String name = intentData['fileName'] ?? 'document.pdf';
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          await _processAndOpenDocument(bytes, name, filePath: path);
        }
      } else if (intentData['sharedImages'] != null) {
        setState(() => _isLoading = true);
        final List<dynamic> imagePaths = intentData['sharedImages'];
        final List<Uint8List> imageBytesList = [];
        for (final path in imagePaths) {
          final file = File(path);
          if (await file.exists()) {
            imageBytesList.add(await file.readAsBytes());
          }
        }
        if (imageBytesList.isNotEmpty && mounted) {
          final result = await Navigator.push<Uint8List>(
            context,
            MaterialPageRoute(
              builder: (context) => PageEditorScreen(
                pdfBytes: Uint8List(0),
                isPro: IapService.instance.isPro.value,
                initialSharedImages: imageBytesList,
              ),
            ),
          );
          if (result != null) {
            final timestamp = DateTime.now().millisecondsSinceEpoch;
            final String docName = 'scan_$timestamp.pdf';
            _openEditor(result, docName);
          }
        }
      }
    } catch (e) {
      debugPrint('Error processing intent: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleAssistantDeepLink(AssistantSignRequest request) async {
    final bool isHe = appLanguage.value == 'he';
    final bool hasRemoteUrl = request.sourceUrl != null;

    final String pageLabel = request.pageSpec == 'last'
        ? (isHe ? 'עמוד אחרון' : 'Last page')
        : request.pageSpec == 'all'
            ? (isHe ? 'כל העמודים' : 'All pages')
            : (isHe ? 'עמוד ${request.pageSpec}' : 'Page ${request.pageSpec}');

    final bool? proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isHe ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.auto_awesome, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isHe
                      ? 'בקשת חתימה מ-${request.sourceLabel}'
                      : 'Sign Request from ${request.sourceLabel}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isHe
                    ? 'החתימה תתבצע מקומית במכשיר שלך בלבד ותידרש לחיצת אישור שלך לפני הטמעה.'
                    : 'Signing runs 100% locally on your device and requires your final approval.',
                style: TextStyle(fontSize: 13, color: Colors.grey[700]),
              ),
              const SizedBox(height: 12),
              if (hasRemoteUrl) ...[
                Text(
                  isHe ? 'קובץ: ${request.fileName}' : 'File: ${request.fileName}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  isHe ? 'מקור: ${request.sourceHost}' : 'Source: ${request.sourceHost}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                isHe ? 'יעד חתימה: $pageLabel' : 'Target: $pageLabel',
                style: const TextStyle(fontSize: 13),
              ),
              if (request.resolveCaption() != null) ...[
                const SizedBox(height: 4),
                Text(
                  isHe
                      ? 'כיתוב/תאריך: ${request.resolveCaption()}'
                      : 'Caption/Date: ${request.resolveCaption()}',
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isHe ? 'ביטול' : 'Cancel'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: Icon(hasRemoteUrl ? Icons.download_rounded : Icons.folder_open_rounded, size: 18),
              label: Text(
                hasRemoteUrl
                    ? (isHe ? 'הורד והכן לחתימה' : 'Download & Prepare')
                    : (isHe ? 'בחר קובץ מהמכשיר' : 'Pick Local File'),
              ),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );

    if (proceed != true || !mounted) return;

    if (hasRemoteUrl) {
      setState(() => _isLoading = true);
      try {
        final downloaded = await DeepLinkService.downloadDocument(
          request.sourceUrl!,
          fallbackFileName: request.fileName,
        );
        if (mounted) {
          await _processAndOpenDocument(
            downloaded.bytes,
            downloaded.fileName,
            assistantRequest: request,
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isHe ? 'שגיאה בטעינת המסמך: $e' : 'Failed to load document: $e'),
              backgroundColor: Colors.red.shade700,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    } else {
      await _pickPdfFile(assistantRequest: request);
    }
  }

  Future<void> _processAndOpenDocument(
    Uint8List bytes,
    String name, {
    String? filePath,
    AssistantSignRequest? assistantRequest,
  }) async {
    if (OfficeConversionService.isOfficeFile(name)) {
      try {
        final pdfBytes = await OfficeConversionService.convertOfficeToPdf(
          context: context,
          fileBytes: bytes,
          fileName: name,
        );
        if (mounted) {
          final dotIdx = name.lastIndexOf('.');
          final baseName = dotIdx != -1 ? name.substring(0, dotIdx) : name;
          final cleanPdfName = '$baseName.pdf';
          _openEditor(pdfBytes, cleanPdfName, filePath: filePath, assistantRequest: assistantRequest);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$e'),
              backgroundColor: Colors.red.shade700,
              duration: const Duration(seconds: 6),
            ),
          );
        }
      }
      return;
    }

    _openEditor(bytes, name, filePath: filePath, assistantRequest: assistantRequest);
  }

  Future<void> _pickPdfFile({AssistantSignRequest? assistantRequest}) async {
    setState(() => _isLoading = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'pdf',
          'doc',
          'docx',
          'xls',
          'xlsx',
          'ppt',
          'pptx',
          'rtf',
          'odt',
          'ods',
        ],
      );
      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final bytes = await file.readAsBytes();
        await _processAndOpenDocument(
          bytes,
          result.files.single.name,
          filePath: file.path,
          assistantRequest: assistantRequest,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('שגיאה: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<String> _resolvePath(String path) async {
    if (path.startsWith('content://')) {
      try {
        const channel = MethodChannel('com.freesignpdf.app/intent');
        final String? resolvedPath = await channel.invokeMethod('resolveContentUri', {'uri': path});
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

  File _getFileFromPath(String path) {
    if (path.startsWith('file://')) {
      return File.fromUri(Uri.parse(path));
    }
    return File(path);
  }

  Future<void> _scanNewDocument() async {
    final bool isProUnlocked = IapService.instance.isPro.value;
    if (!isProUnlocked) {
      PremiumPaywall.show(context);
      return;
    }

    setState(() => _isLoading = true);
    try {
      final PdfScanResult? result = await FlutterDocScanner().getScannedDocumentAsPdf(
        page: 20,
      );
      if (result == null) {
        setState(() => _isLoading = false);
        return;
      }

      debugPrint('SCANNER PDF URI: ${result.pdfUri}');
      final String resolvedPath = await _resolvePath(result.pdfUri);
      final File pdfFile = _getFileFromPath(resolvedPath);
      if (await pdfFile.exists()) {
        final Uint8List pdfBytes = await pdfFile.readAsBytes();
        debugPrint('Read ${pdfBytes.length} bytes from scanned PDF');

        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final String docName = 'scan_$timestamp.pdf';

        setState(() => _isLoading = false);
        _openEditor(pdfBytes, docName);
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      debugPrint('Error in _scanNewDocument: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('שגיאה בסריקה: $e')),
        );
      }
    }
  }

  /// מיזוג ושיפור קריאות — פועל ב-Isolate כדי לא לחסום את ה-UI
  static Uint8List _mergeAndEnhancePdfsIsolate(List<Uint8List> pdfBytesList) {
    // ייבוא הנדרש: syncfusion_flutter_pdf
    final sf.PdfDocument merged = sf.PdfDocument();
    for (final pdfBytes in pdfBytesList) {
      final sf.PdfDocument src = sf.PdfDocument(inputBytes: pdfBytes);
      for (int i = 0; i < src.pages.count; i++) {
        final sf.PdfPage srcPage = src.pages[i];
        final section = merged.sections!.add();
        section.pageSettings.margins.all = 0;
        final double w = srcPage.size.width;
        final double h = srcPage.size.height;
        final bool isLandscape = w > h;
        section.pageSettings.size = isLandscape ? Size(w, h) : Size(w, h);
        section.pageSettings.orientation = isLandscape
            ? sf.PdfPageOrientation.landscape
            : sf.PdfPageOrientation.portrait;
        final sf.PdfPage destPage = section.pages.add();
        final sf.PdfTemplate template = srcPage.createTemplate();
        destPage.graphics.drawPdfTemplate(template, Offset.zero, srcPage.size);
      }
      src.dispose();
    }
    final List<int> bytes = merged.saveSync();
    merged.dispose();
    return Uint8List.fromList(bytes);
  }

  Widget _buildDashboardPowerTools() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isHe = appLanguage.value == 'he';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_awesome, color: Color(0xFF6366F1), size: 20),
            const SizedBox(width: 8),
            Text(
              getStr('pdf_tools'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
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
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildNeoToolCard(
                icon: Icons.compress_rounded,
                iconColor: const Color(0xFF6366F1),
                title: getStr('pdf_compressor_title'),
                subtitle: isHe ? 'הקטנת נפח ושמירה' : 'Reduce file size',
                onTap: () {
                  final isPro = IapService.instance.isPro.value;
                  if (!isPro) {
                    PremiumPaywall.show(context);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const PdfCompressorScreen()),
                    ).then((result) {
                      if (result is Uint8List) {
                        _openEditor(result, 'compressed.pdf');
                      }
                    });
                  }
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildNeoToolCard(
                icon: Icons.call_merge_rounded,
                iconColor: const Color(0xFF8B5CF6),
                title: getStr('merge_pdfs_title'),
                subtitle: isHe ? 'איחוד קבצים למסמך אחד' : 'Combine multiple PDFs',
                onTap: () {
                  final isPro = IapService.instance.isPro.value;
                  if (!isPro) {
                    PremiumPaywall.show(context);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const PdfMergeScreen()),
                    ).then((result) {
                      if (result is Uint8List) {
                        _openEditor(result, 'merged.pdf');
                      }
                    });
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildNeoToolCard(
                icon: Icons.photo_library_rounded,
                iconColor: const Color(0xFFEC4899),
                title: getStr('images_to_pdf_title'),
                subtitle: isHe ? 'המרה ויישור מגלריה' : 'Convert & deskew images',
                onTap: () {
                  final isPro = IapService.instance.isPro.value;
                  if (!isPro) {
                    PremiumPaywall.show(context);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const ImagesToPdfScreen()),
                    ).then((result) {
                      if (result is Uint8List) {
                        _openEditor(result, 'images.pdf');
                      }
                    });
                  }
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildNeoToolCard(
                icon: Icons.verified_outlined,
                iconColor: const Color(0xFF10B981),
                title: getStr('business_stamp_generator'),
                subtitle: isHe ? 'יצירת חותמת עסקית' : 'Create business stamp',
                onTap: () {
                  final isPro = IapService.instance.isPro.value;
                  if (!isPro) {
                    PremiumPaywall.show(context);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const BusinessStampGeneratorScreen()),
                    );
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildNeoToolCard(
                icon: Icons.description_rounded,
                iconColor: const Color(0xFF0284C7),
                title: getStr('word_excel_to_pdf'),
                subtitle: isHe ? 'המרת וורד ואקסל ל-PDF' : 'Convert Word/Excel to PDF',
                onTap: () {
                  final isPro = IapService.instance.isPro.value;
                  if (!isPro) {
                    PremiumPaywall.show(context);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const OfficeToPdfScreen()),
                    ).then((result) {
                      if (result is Uint8List) {
                        _openEditor(result, 'converted_document.pdf');
                      }
                    });
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNeoToolCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFEEF2F6),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  void _openEditor(
    Uint8List bytes,
    String name, {
    String? filePath,
    AssistantSignRequest? assistantRequest,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => EditorScreen(
          pdfBytes: bytes,
          pdfName: name,
          filePath: filePath,
          assistantRequest: assistantRequest,
        ),
      ),
    ).then((_) => _loadRecentFiles());
  }

  Widget _buildChangelogItem(String version, String changes, {required bool isLatest}) {
    final isHe = appLanguage.value == 'he';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isLatest ? const Color(0xFF4F46E5).withOpacity(0.05) : Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLatest ? const Color(0xFF4F46E5).withOpacity(0.2) : Colors.grey[200]!,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${getStr('version')} $version',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: isLatest ? const Color(0xFF4F46E5) : Colors.black87,
                ),
              ),
              if (isLatest)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isHe ? 'נוכחי' : 'Current',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            changes,
            style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.black87),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => Directionality(
        textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            getStr('about_title'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: const Color(0xFF4F46E5),
                    child: _buildStampIcon(isActive: true, size: 40, color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    getStr('app_title'),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${getStr('version')} 1.8.1',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey[600]),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    getStr('about_desc'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, height: 1.5),
                  ),
                  const Divider(height: 32, thickness: 1),
                  Align(
                    alignment: appLanguage.value == 'he' ? Alignment.centerRight : Alignment.centerLeft,
                    child: Text(
                      getStr('whats_new_title'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.8.0',
                    getStr('version_changelog_1_8_0'),
                    isLatest: true,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.7.2',
                    getStr('version_changelog_1_7_2'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.7.1',
                    getStr('version_changelog_1_7_1'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.7.0',
                    getStr('version_changelog_1_7_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.6.0',
                    getStr('version_changelog_1_6_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.5.0',
                    getStr('version_changelog_1_5_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.4.0',
                    getStr('version_changelog_1_4_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.3.6',
                    getStr('version_changelog_1_3_6'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.3.5',
                    getStr('version_changelog_1_3_5'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.3.0',
                    getStr('version_changelog_1_3_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.2.1',
                    getStr('version_changelog_1_2_1'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.2.0',
                    getStr('version_changelog_1_2_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.1.1',
                    getStr('version_changelog_1_1_0'),
                    isLatest: false,
                  ),
                  const SizedBox(height: 12),
                  _buildChangelogItem(
                    '1.0.0',
                    getStr('version_changelog_1_0_0'),
                    isLatest: false,
                  ),
                ],
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(getStr('close'), style: const TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }

  void _showLanguageSelectionDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        final currentLang = appLanguage.value;
        final isRtlLang = isRtl(currentLang);
        
        // Prepare sorted list of languages: Hebrew and English first, then rest sorted alphabetically
        final topCodes = ['he', 'en'];
        final otherCodes = appSupportedLanguages.keys
            .where((code) => !topCodes.contains(code))
            .toList();
            
        otherCodes.sort((a, b) {
          final nameA = appSupportedLanguages[a] ?? '';
          final nameB = appSupportedLanguages[b] ?? '';
          return nameA.toLowerCase().compareTo(nameB.toLowerCase());
        });
        
        final allCodes = [...topCodes, ...otherCodes];
        
        return Directionality(
          textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
          child: AlertDialog(
            title: Text(getStr('select_language'), textAlign: TextAlign.center),
            content: SizedBox(
              width: double.maxFinite,
              height: MediaQuery.of(context).size.height * 0.5,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: allCodes.length,
                itemBuilder: (context, index) {
                  final code = allCodes[index];
                  final name = appSupportedLanguages[code] ?? code;
                  final isSelected = code == currentLang;
                  
                  return ListTile(
                    title: Text(
                      name,
                      style: TextStyle(
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    trailing: isSelected
                        ? const Icon(Icons.check, color: Color(0xFF4F46E5))
                        : null,
                    onTap: () {
                      AppSettings.writeSetting('language', code);
                      appLanguage.value = code;
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLanguage,
      builder: (context, lang, child) {
        final isRtlLang = isRtl(lang);

        return Directionality(
          textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            drawer: Drawer(
              child: Column(
                children: [
                  UserAccountsDrawerHeader(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    currentAccountPicture: CircleAvatar(
                      backgroundColor: Colors.white,
                      child: _buildStampIcon(isActive: true, size: 40, color: const Color(0xFF6366F1)),
                    ),
                    accountName: Text(
                      lang == 'he' ? 'דביר קפלן' : 'Dvir Kaplan',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    accountEmail: Text(
                      lang == 'he' ? 'שירות לציבור' : 'Public Service',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.picture_as_pdf, color: Color(0xFF6366F1)),
                          title: Text(getStr('pick_pdf')),
                          onTap: () {
                            Navigator.pop(context);
                            _pickPdfFile();
                          },
                        ),
                        ListTile(
                          leading: _buildStampIcon(isActive: true, size: 24, color: const Color(0xFF6366F1)),
                          title: Text(getStr('manage_signatures')),
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const SignatureManagerScreen(),
                              ),
                            ).then((_) => _loadRecentFiles());
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.archive, color: Color(0xFF6366F1)),
                          title: Text(getStr('archive_title')),
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const ArchiveScreen(),
                              ),
                            ).then((_) => _loadRecentFiles());
                          },
                        ),
                        const Divider(),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          child: Row(
                            children: [
                              Text(
                                getStr('pdf_tools'),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF38BDF8)]),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.compress, color: Color(0xFF6366F1)),
                          title: Text(getStr('pdf_compressor_title')),
                          onTap: () {
                            Navigator.pop(context);
                            final isPro = IapService.instance.isPro.value;
                            if (!isPro) {
                              PremiumPaywall.show(context);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (context) => const PdfCompressorScreen()),
                              ).then((result) {
                                if (result is Uint8List) {
                                  _openEditor(result, 'compressed.pdf');
                                }
                              });
                            }
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.call_merge, color: Color(0xFF6366F1)),
                          title: Text(getStr('merge_pdfs_title')),
                          onTap: () {
                            Navigator.pop(context);
                            final isPro = IapService.instance.isPro.value;
                            if (!isPro) {
                              PremiumPaywall.show(context);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (context) => const PdfMergeScreen()),
                              ).then((result) {
                                if (result is Uint8List) {
                                  _openEditor(result, 'merged.pdf');
                                }
                              });
                            }
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.photo_library_outlined, color: Color(0xFF6366F1)),
                          title: Text(getStr('images_to_pdf_title')),
                          onTap: () {
                            Navigator.pop(context);
                            final isPro = IapService.instance.isPro.value;
                            if (!isPro) {
                              PremiumPaywall.show(context);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (context) => const ImagesToPdfScreen()),
                              ).then((result) {
                                if (result is Uint8List) {
                                  _openEditor(result, 'images.pdf');
                                }
                              });
                            }
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.verified_outlined, color: Color(0xFF6366F1)),
                          title: Text(getStr('business_stamp_generator')),
                          onTap: () {
                            Navigator.pop(context);
                            final isPro = IapService.instance.isPro.value;
                            if (!isPro) {
                              PremiumPaywall.show(context);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (context) => const BusinessStampGeneratorScreen()),
                              );
                            }
                          },
                        ),
                        const Divider(),
                        ListTile(
                          leading: const Icon(Icons.language, color: Color(0xFF6366F1)),
                          title: Text(getStr('language')),
                          onTap: () {
                            Navigator.pop(context);
                            _showLanguageSelectionDialog(context);
                          },
                        ),
                        ValueListenableBuilder<ThemeMode>(
                          valueListenable: appThemeMode,
                          builder: (context, currentMode, child) {
                            final isDark = currentMode == ThemeMode.dark;
                            return ListTile(
                              leading: Icon(
                                isDark ? Icons.dark_mode : Icons.light_mode,
                                color: const Color(0xFF6366F1),
                              ),
                              title: Row(
                                children: [
                                  Text(isDark ? getStr('theme_dark') : getStr('theme_light')),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      'PRO',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              trailing: Switch(
                                value: isDark,
                                activeColor: const Color(0xFF818CF8),
                                onChanged: (val) async {
                                  final isPro = IapService.instance.isPro.value;
                                  if (!isPro && val) {
                                    Navigator.pop(context);
                                    PremiumPaywall.show(context);
                                  } else {
                                    final newMode = val ? ThemeMode.dark : ThemeMode.light;
                                    appThemeMode.value = newMode;
                                    await AppSettings.setThemeMode(val ? 'dark' : 'light');
                                  }
                                },
                              ),
                            );
                          },
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: IapService.instance.isPro,
                          builder: (builderContext, isProUnlocked, child) {
                            if (isProUnlocked) {
                              return const SizedBox.shrink();
                            }
                            return ListTile(
                              leading: const Icon(
                                Icons.star,
                                color: Color(0xFF6366F1),
                              ),
                              title: Text(
                                getStr('upgrade_to_pro'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF6366F1),
                                ),
                              ),
                              subtitle: Text(
                                lang == 'he' ? 'עריכת דפים, סריקה ומצב כהה' : 'Page editing, scan & dark mode',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onTap: () {
                                Navigator.pop(builderContext);
                                PremiumPaywall.show(context);
                              },
                            );
                          },
                        ),
                        const Divider(),
                        ListTile(
                          leading: const Icon(Icons.info_outline, color: Color(0xFF6366F1)),
                          title: Text(getStr('about_app')),
                          onTap: () {
                            Navigator.pop(context);
                            _showAboutDialog(context);
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      '${getStr('version')} 1.6.0',
                      style: TextStyle(color: Colors.grey[500], fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            appBar: AppBar(
              title: Text(getStr('dashboard_title')),
              centerTitle: true,
              actions: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: appThemeMode,
                  builder: (context, mode, child) {
                    final isDark = mode == ThemeMode.dark;
                    return IconButton(
                      icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, color: const Color(0xFF6366F1)),
                      tooltip: isDark ? getStr('theme_light') : getStr('theme_dark'),
                      onPressed: () async {
                        final isPro = IapService.instance.isPro.value;
                        if (!isPro && !isDark) {
                          PremiumPaywall.show(context);
                        } else {
                          final newMode = isDark ? ThemeMode.light : ThemeMode.dark;
                          appThemeMode.value = newMode;
                          await AppSettings.setThemeMode(isDark ? 'light' : 'dark');
                        }
                      },
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: IapService.instance.isPro,
                  builder: (context, isProUnlocked, child) {
                    if (isProUnlocked) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8.0),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      );
                    }
                    return IconButton(
                      icon: const Icon(Icons.star_rounded, color: Color(0xFFF59E0B)),
                      tooltip: getStr('upgrade_to_pro'),
                      onPressed: () => PremiumPaywall.show(context),
                    );
                  },
                ),
                IconButton(
                  icon: _buildStampIcon(isActive: true, size: 24, color: Theme.of(context).appBarTheme.foregroundColor ?? Theme.of(context).colorScheme.onSurface),
                  tooltip: getStr('manage_signatures'),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const SignatureManagerScreen(),
                      ),
                    ).then((_) => _loadRecentFiles());
                  },
                ),
              ],
            ),
            body: SafeArea(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(20.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Hero Action Buttons (Primary)
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: _pickPdfFile,
                                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 22),
                                    label: Text(getStr('pick_pdf'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF6366F1),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 18),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                      elevation: 3,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: _scanNewDocument,
                                    icon: const Icon(Icons.camera_enhance_rounded, size: 22),
                                    label: Text(getStr('scan_new_document'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 18),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                      elevation: 3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),

                            // 2. PRO Power Tools Grid
                            _buildDashboardPowerTools(),
                            const SizedBox(height: 24),

                            // 3. Signature Manager & Archive Quick Access
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (context) => const SignatureManagerScreen(),
                                        ),
                                      ).then((_) => _loadRecentFiles());
                                    },
                                    icon: _buildStampIcon(isActive: true, size: 18, color: Theme.of(context).colorScheme.primary),
                                    label: Text(getStr('manage_signatures'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      side: BorderSide(color: Theme.of(context).colorScheme.primary.withOpacity(0.5), width: 1.2),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (context) => const ArchiveScreen(),
                                        ),
                                      ).then((_) => _loadRecentFiles());
                                    },
                                    icon: const Icon(Icons.archive_outlined, size: 18),
                                    label: Text(getStr('archive_title'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      side: BorderSide(color: Theme.of(context).colorScheme.primary.withOpacity(0.5), width: 1.2),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 28),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  getStr('recent_documents'),
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context).colorScheme.onSurface,
                                  ),
                                ),
                                if (_recentFiles.isNotEmpty)
                                  TextButton(
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (context) => const ArchiveScreen(),
                                        ),
                                      ).then((_) => _loadRecentFiles());
                                    },
                                    child: Text(getStr('all')),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _recentFiles.isEmpty
                                ? Card(
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      side: BorderSide(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFEEF2F6)),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(24.0),
                                      child: Column(
                                        children: [
                                          Icon(Icons.archive_outlined, size: 40, color: Theme.of(context).colorScheme.onSurfaceVariant.withOpacity(0.5)),
                                          const SizedBox(height: 12),
                                          Text(
                                            getStr('no_archived_files'),
                                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 14),
                                            textAlign: TextAlign.center,
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : ListView.builder(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    itemCount: _recentFiles.length,
                                    itemBuilder: (context, index) {
                                      final file = _recentFiles[index];
                                      final name = getPdfDisplayName(file);
                                      final dateStr = formatDateTime(file.lastModifiedSync());
                                      final sizeStr = formatFileSize(file.lengthSync());

                                      return Card(
                                        margin: const EdgeInsets.only(bottom: 10),
                                        elevation: 1,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          side: BorderSide(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFEEF2F6)),
                                        ),
                                        child: ListTile(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                          leading: PdfThumbnailWidget(pdfFile: file),
                                          title: Text(
                                            name,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          subtitle: Text(
                                            '$dateStr • $sizeStr',
                                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                                          ),
                                          trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
                                          onTap: () async {
                                            final bytes = await file.readAsBytes();
                                            if (context.mounted) {
                                              _openEditor(bytes, name, filePath: file.path);
                                            }
                                          },
                                          onLongPress: () {
                                            Share.shareXFiles([XFile(file.path)]);
                                          },
                                        ),
                                      );
                                    },
                                  ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}

// Signature Management Screen
class SignatureManagerScreen extends StatefulWidget {
  const SignatureManagerScreen({super.key});

  @override
  State<SignatureManagerScreen> createState() => _SignatureManagerScreenState();
}

class _SignatureManagerScreenState extends State<SignatureManagerScreen> {
  List<File> _signatures = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadSignatures();
  }

  Future<void> _loadSignatures() async {
    setState(() => _isLoading = true);
    final list = await SignatureStorage.getSignatures();
    setState(() {
      _signatures = list;
      _isLoading = false;
    });
  }

  Future<void> _addFromCamera() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 800,
      maxHeight: 800,
    );
    if (image != null) {
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final processed = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (context) => SignatureCropEditorScreen(imageBytes: bytes),
        ),
      );
      if (processed != null) {
        if (!mounted) return;
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
        _loadSignatures();
      }
    }
  }

  Future<void> _addFromGallery() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
    );
    if (image != null) {
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final processed = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (context) => SignatureCropEditorScreen(imageBytes: bytes),
        ),
      );
      if (processed != null) {
        if (!mounted) return;
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
        _loadSignatures();
      }
    }
  }

  Future<void> _deleteSignature(String path) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(getStr('delete_signature')),
          content: Text(getStr('confirm_delete_signature')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(getStr('cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(getStr('delete')),
            ),
          ],
        ),
      ),
    );
    if (confirm == true) {
      await SignatureStorage.deleteSignature(path);
      _loadSignatures();
    }
  }

  Future<void> _addByDrawing() async {
    final processed = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (context) => const SignatureDrawScreen(),
      ),
    );
    if (processed != null) {
      if (!mounted) return;
      final label = await _promptSignatureLabel(context, appLanguage.value);
      await SignatureStorage.saveSignature(processed, label: label, process: false);
      _loadSignatures();
    }
  }

  void _showAddOptions() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Directionality(
        textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.draw_rounded, color: Color(0xFF2563EB)),
                  title: Text(getStr('add_by_drawing')),
                  onTap: () {
                    Navigator.pop(context);
                    _addByDrawing();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.camera_alt),
                  title: Text(getStr('add_from_camera')),
                  onTap: () {
                    Navigator.pop(context);
                    _addFromCamera();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library),
                  title: Text(getStr('add_from_gallery')),
                  onTap: () {
                    Navigator.pop(context);
                    _addFromGallery();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('manage_signatures')),
          centerTitle: true,
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _showAddOptions,
          icon: const Icon(Icons.add),
          label: Text(getStr('add_signature_stamp')),
        ),
        body: SafeArea(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _signatures.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _buildStampIcon(isActive: true, size: 80, color: Colors.grey[400]),
                          const SizedBox(height: 16),
                          Text(
                            getStr('no_saved_signatures'),
                            style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            getStr('click_to_add'),
                            style: TextStyle(fontSize: 14, color: Colors.grey[500]),
                          ),
                        ],
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: GridView.builder(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 16,
                          mainAxisSpacing: 16,
                          childAspectRatio: 1.0,
                        ),
                        itemCount: _signatures.length,
                        itemBuilder: (context, index) {
                          final file = _signatures[index];
                          final label = getSignatureLabel(file, appLanguage.value);
                          return Card(
                            clipBehavior: Clip.antiAlias,
                            color: Colors.white,
                            elevation: 2,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
                            ),
                            child: Stack(
                              children: [
                                Column(
                                  children: [
                                    Expanded(
                                      child: Container(
                                        color: Colors.white,
                                        padding: const EdgeInsets.all(12.0),
                                        child: Center(
                                          child: Image.file(
                                            file,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: double.infinity,
                                      color: const Color(0xFFF8FAFC),
                                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                                      child: Text(
                                        label,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0F172A),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: CircleAvatar(
                                    backgroundColor: Colors.red.withOpacity(0.9),
                                    radius: 16,
                                    child: IconButton(
                                      icon: const Icon(Icons.delete, size: 14, color: Colors.white),
                                      onPressed: () => _deleteSignature(file.path),
                                      padding: EdgeInsets.zero,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ),
    );
  }
}

enum EditTool { signature, text, checkbox, pencil, eraser }

class DrawPoint {
  final Offset offset;
  final bool isNewSegment;
  DrawPoint(this.offset, {this.isNewSegment = false});
}

class EditorScreen extends StatefulWidget {
  final Uint8List pdfBytes;
  final String pdfName;
  final String? filePath;
  final AssistantSignRequest? assistantRequest;

  const EditorScreen({
    super.key,
    required this.pdfBytes,
    required this.pdfName,
    this.filePath,
    this.assistantRequest,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final PdfViewerController _pdfViewerController = PdfViewerController();
  final GlobalKey _pdfViewerKey = GlobalKey();
  final GlobalKey _activeSignatureKey = GlobalKey();

  bool _isProcessing = false;
  bool _hasAppliedAssistantRequest = false;
  bool _showAssistantBanner = false;

  // Viewport tracking state for overlays (prevents lag/drift during scroll/zoom)
  int _currentPage = 1;
  double _zoomLevel = 1.0;
  int _pdfUpdateCounter = 0;
  int? _targetPageToRestore;

  // Real-time PDF bytes and Undo history
  Uint8List? _currentPdfBytes;
  Uint8List get currentPdfBytes => _currentPdfBytes ?? widget.pdfBytes;
  final List<String> _pdfHistoryPaths = [];
  
  // Track the output file path for this session so we reuse/overwrite it
  String? _currentSessionSignedPath;

  // Active Edit Tool
  EditTool _activeTool = EditTool.signature;

  // Pencil Settings
  double _pencilSize = 4.0;
  Color _pencilColor = Colors.black;

  // Eraser Settings
  double _eraserSize = 24.0;
  bool _eraserIsSquare = true;
  Color _eraserColor = Colors.white;

  // Real-time Drawing/Eraser Overlay Coordinates (Rx, Ry relative to page)
  final List<DrawPoint> _drawingPoints = [];
  bool _isDrawing = false;
  bool _isSamplingColor = false;
  final GlobalKey _boundaryKey = GlobalKey();
  final Set<int> _activePointerIds = {};

  // Horizontal Axis Lock variables
  bool _isAxisLocked = false;
  double? _lockedY; // visual Y locked value
  Offset? _touchStartOffset;
  Timer? _longPressTimer;

  // Checkbox Tool Settings (PRO)
  String _activeCheckboxMark = '✓';
  Color _checkboxColor = const Color(0xFF15803D); // Forest green default

  // Magnetic Snapping State
  bool _isSnapped = false;

  double _snapToSignatureLine(double targetRy) {
    const double snapZone = 0.85;
    if ((targetRy - snapZone).abs() < 0.018) {
      if (!_isSnapped) {
        HapticFeedback.selectionClick();
        _isSnapped = true;
      }
      return snapZone;
    }
    _isSnapped = false;
    return targetRy;
  }

  Future<void> _placeCheckboxMarkAt(Offset localPos) async {
    final isProUnlocked = IapService.instance.isPro.value;
    if (!isProUnlocked) {
      PremiumPaywall.show(context);
      return;
    }

    final pageStart = _getPageStart();
    final double W_page_zoomed = _getWPageZoomed();
    final double H_page_zoomed = _getHPageZoomed();

    if (W_page_zoomed <= 0 || H_page_zoomed <= 0) return;

    final double relativeX = (localPos.dx - pageStart.dx) / W_page_zoomed;
    final double relativeY = (localPos.dy - pageStart.dy) / H_page_zoomed;

    if (relativeX < 0 || relativeX > 1 || relativeY < 0 || relativeY > 1) {
      return; // Outside page bounds
    }

    final recorder = ui.PictureRecorder();
    const double canvasSize = 100.0;
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, canvasSize, canvasSize));
    final painter = TextPainter(
      text: TextSpan(
        text: _activeCheckboxMark,
        style: TextStyle(
          color: _checkboxColor,
          fontSize: 64,
          fontWeight: FontWeight.bold,
          fontFamily: 'Assistant',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    painter.layout();
    painter.paint(canvas, Offset((canvasSize - painter.width) / 2, (canvasSize - painter.height) / 2));
    final picture = recorder.endRecording();
    final image = await picture.toImage(canvasSize.toInt(), canvasSize.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final markBytes = byteData!.buffer.asUint8List();

    _loadSignatureFromBytes(
      markBytes,
      initialRx: relativeX.clamp(0.05, 0.95),
      initialRy: relativeY.clamp(0.05, 0.95),
      initialRw: 0.07,
    );
  }

  Future<void> _autosaveDocumentToArchive(Uint8List bytes) async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      if (!await archiveDir.exists()) {
        await archiveDir.create(recursive: true);
      }

      if (_currentSessionSignedPath == null) {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final cleanName = widget.pdfName.replaceAll('.pdf', '');
        final filename = '${cleanName}_signed_$timestamp.pdf';
        _currentSessionSignedPath = '${archiveDir.path}/$filename';
      }

      final file = File(_currentSessionSignedPath!);
      await file.writeAsBytes(bytes);
      debugPrint('Autosaved document to: $_currentSessionSignedPath');
    } catch (e) {
      debugPrint('Error autosaving document to archive: $e');
    }
  }

  Future<void> _pushToHistory(Uint8List bytes) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final historyDir = Directory('${tempDir.path}/pdf_history_cache');
      if (!await historyDir.exists()) {
        await historyDir.create(recursive: true);
      }
      final filePath = '${historyDir.path}/history_${DateTime.now().microsecondsSinceEpoch}.pdf';
      final file = File(filePath);
      await file.writeAsBytes(bytes);
      _pdfHistoryPaths.add(filePath);
      setState(() {});
    } catch (e) {
      debugPrint('Error writing history to disk: $e');
    }
  }

  void _cleanupHistoryCache() {
    for (final path in _pdfHistoryPaths) {
      try {
        final file = File(path);
        file.exists().then((exists) {
          if (exists) {
            file.delete().catchError((e) {
              debugPrint('Error deleting history file on cleanup: $e');
            });
          }
        });
      } catch (e) {
        debugPrint('Error during history file cleanup: $e');
      }
    }
    _pdfHistoryPaths.clear();
  }

  void _onDrawingPanStart(DragStartDetails details) {
    if (!mounted) return;

    final localPos = details.localPosition;
    _touchStartOffset = localPos;
    _isDrawing = true;
    _isAxisLocked = false;
    _lockedY = null;

    _longPressTimer?.cancel();
    _longPressTimer = Timer(const Duration(milliseconds: 500), () {
      if (_isDrawing && mounted) {
        setState(() {
          _isAxisLocked = true;
          _lockedY = _touchStartOffset?.dy;
        });
      }
    });

    _addPoint(localPos, isNewSegment: true);
  }

  void _onDrawingPanUpdate(DragUpdateDetails details) {
    if (!_isDrawing || !mounted) return;

    Offset localPos = details.localPosition;
    if (_isAxisLocked && _lockedY != null) {
      localPos = Offset(localPos.dx, _lockedY!);
    }

    _addPoint(localPos, isNewSegment: false);
  }

  Future<void> _onDrawingPanEnd(DragEndDetails details) async {
    _longPressTimer?.cancel();
    if (!_isDrawing) return;

    setState(() {
      _isDrawing = false;
    });

    if (_drawingPoints.isEmpty) return;

    await _bakeDrawingToPdf();
  }

  void _addPoint(Offset localPos, {required bool isNewSegment}) {
    final pageStart = _getPageStart();
    final double W_page_zoomed = _getWPageZoomed();
    final double H_page_zoomed = _getHPageZoomed();

    final double rx = (localPos.dx - pageStart.dx) / W_page_zoomed;
    final double ry = (localPos.dy - pageStart.dy) / H_page_zoomed;

    final double clampedRx = rx.clamp(0.0, 1.0);
    final double clampedRy = ry.clamp(0.0, 1.0);

    setState(() {
      _drawingPoints.add(DrawPoint(Offset(clampedRx, clampedRy), isNewSegment: isNewSegment));
    });
  }

  Future<void> _bakeDrawingToPdf() async {
    if (_drawingPoints.isEmpty) return;

    setState(() => _isProcessing = true);

    try {
      await _pushToHistory(currentPdfBytes);

      final sf.PdfDocument doc = sf.PdfDocument(inputBytes: currentPdfBytes);
      final int pageIdx = _currentPage - 1;

      if (pageIdx >= 0 && pageIdx < doc.pages.count) {
        final sf.PdfPage page = doc.pages[pageIdx];
        final double pdfWidth = _pdfPageSizes[pageIdx].width;
        final double pdfHeight = _pdfPageSizes[pageIdx].height;
        final int rotation = _pdfPageRotations.length > pageIdx ? _pdfPageRotations[pageIdx] : 0;

        final sf.PdfPath path = sf.PdfPath();
        bool hasLines = false;
        Offset? lastPt;

        for (final pt in _drawingPoints) {
          double rx = pt.offset.dx;
          double ry = pt.offset.dy;

          if (rotation == 90) {
            final double temp = rx;
            rx = ry;
            ry = 1.0 - temp;
          } else if (rotation == 180) {
            rx = 1.0 - rx;
            ry = 1.0 - ry;
          } else if (rotation == 270) {
            final double temp = rx;
            rx = 1.0 - ry;
            ry = temp;
          }

          final double px = rx * pdfWidth;
          final double py = ry * pdfHeight;

          if (pt.isNewSegment || lastPt == null) {
            lastPt = Offset(px, py);
          } else {
            path.addLine(lastPt, Offset(px, py));
            lastPt = Offset(px, py);
            hasLines = true;
          }
        }

        if (hasLines) {
          final double scale = pdfWidth / _getWPageZoomed();
          if (_activeTool == EditTool.eraser) {
            final pen = sf.PdfPen(
              sf.PdfColor(_eraserColor.red, _eraserColor.green, _eraserColor.blue),
              width: _eraserSize * scale,
            );
            if (_eraserIsSquare) {
              pen.lineCap = sf.PdfLineCap.square;
              pen.lineJoin = sf.PdfLineJoin.miter;
            } else {
              pen.lineCap = sf.PdfLineCap.round;
              pen.lineJoin = sf.PdfLineJoin.round;
            }
            page.graphics.drawPath(path, pen: pen);
          } else {
            final pen = sf.PdfPen(
              sf.PdfColor(_pencilColor.red, _pencilColor.green, _pencilColor.blue),
              width: _pencilSize * scale,
            );
            pen.lineCap = sf.PdfLineCap.round;
            pen.lineJoin = sf.PdfLineJoin.round;
            page.graphics.drawPath(path, pen: pen);
          }
        }
      }

      final List<int> saved = doc.saveSync();
      doc.dispose();

      await _autosaveDocumentToArchive(Uint8List.fromList(saved));
      _targetPageToRestore = _currentPage;

      setState(() {
        _currentPdfBytes = Uint8List.fromList(saved);
        _drawingPoints.clear();
        _pdfUpdateCounter++;
      });
    } catch (e) {
      debugPrint('Error baking drawing to PDF: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('שגיאה בשמירת הציור: $e')),
      );
    } finally {
      setState(() {
        _isProcessing = false;
        _isDrawing = false;
        _isAxisLocked = false;
        _lockedY = null;
      });
    }
  }

  Future<void> _sampleColorAt(Offset localPos) async {
    try {
      final RenderRepaintBoundary? boundary = _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      
      final image = await boundary.toImage();
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) return;

      final int x = localPos.dx.toInt().clamp(0, image.width - 1);
      final int y = localPos.dy.toInt().clamp(0, image.height - 1);
      final int index = (y * image.width + x) * 4;

      final int r = byteData.getUint8(index);
      final int g = byteData.getUint8(index + 1);
      final int b = byteData.getUint8(index + 2);

      final Color sampled = Color.fromARGB(255, r, g, b);
      
      setState(() {
        if (_activeTool == EditTool.eraser) {
          _eraserColor = sampled;
        } else {
          _pencilColor = sampled;
        }
        _isSamplingColor = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('sample_color_success')),
          backgroundColor: sampled,
        ),
      );
    } catch (e) {
      debugPrint('Error sampling color: $e');
      setState(() {
        _isSamplingColor = false;
      });
    }
  }

  void _showCustomColorDialog() {
    Color selected = _pencilColor;
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF0F172A),
              title: Text(getStr('color_picker'), style: const TextStyle(color: Colors.white)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: selected,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white54, width: 2),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ColorWheelPicker(
                    initialColor: selected,
                    onColorChanged: (color) {
                      setDialogState(() {
                        selected = color;
                      });
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(getStr('cancel'), style: const TextStyle(color: Colors.white70)),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _pencilColor = selected;
                    });
                    Navigator.pop(context);
                  },
                  child: Text(getStr('save'), style: const TextStyle(color: Color(0xFF6366F1), fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildEraserIcon(bool isActive, bool isProOnly, bool isProUnlocked) {
    final Color baseColor = isActive 
        ? Colors.white 
        : (isProOnly && !isProUnlocked ? const Color(0xFF38BDF8) : Colors.white70);
    
    return SizedBox(
      width: 24,
      height: 24,
      child: Center(
        child: Transform.rotate(
          angle: -0.5,
          child: Container(
            width: 18,
            height: 11,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: baseColor, width: 1.8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    color: baseColor.withOpacity(0.4),
                  ),
                ),
                Expanded(
                  child: Container(
                    color: Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainToolbar() {
    final bool isProUnlocked = IapService.instance.isPro.value;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B).withOpacity(0.95) : Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildToolButton(
            EditTool.signature, 
            Icons.approval, 
            getStr('add_signature_stamp'),
            customIcon: _buildStampIcon(isActive: _activeTool == EditTool.signature, color: _activeTool == EditTool.signature ? Colors.white : (isDark ? Colors.white70 : const Color(0xFF64748B))),
          ),
          _buildToolButton(EditTool.text, Icons.text_fields, getStr('add_text_or_date')),
          _buildToolButton(
            EditTool.checkbox,
            Icons.check_box_outlined,
            getStr('checkbox_tool'),
            isProOnly: true,
            isProUnlocked: isProUnlocked,
          ),
          _buildToolButton(
            EditTool.pencil, 
            Icons.gesture, 
            getStr('pencil'), 
            isProOnly: true, 
            isProUnlocked: isProUnlocked,
          ),
          _buildToolButton(
            EditTool.eraser, 
            Icons.cleaning_services, 
            getStr('eraser'), 
            isProOnly: true, 
            isProUnlocked: isProUnlocked,
            customIcon: _buildEraserIcon(_activeTool == EditTool.eraser, true, isProUnlocked),
          ),
          _buildActionToolButton(
            icon: Icons.auto_awesome,
            tooltip: getStr('pdf_tools'),
            isProOnly: true,
            isProUnlocked: isProUnlocked,
            onTap: () {
              if (isProUnlocked) {
                _showPdfToolsBottomSheet(context);
              } else {
                PremiumPaywall.show(context);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionToolButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool isProOnly = false,
    bool isProUnlocked = true,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                icon,
                size: 22,
                color: const Color(0xFF6366F1),
              ),
              if (isProOnly && !isProUnlocked)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'PRO',
                      style: TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolButton(EditTool tool, IconData icon, String tooltip, {bool isProOnly = false, bool isProUnlocked = true, Widget? customIcon}) {
    final bool isActive = _activeTool == tool;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () {
          if (isProOnly && !isProUnlocked) {
            PremiumPaywall.show(context);
          } else {
            setState(() {
              if (isActive) {
                // If tapping an active tool, toggle back to signature or open options
                if (tool == EditTool.pencil || tool == EditTool.eraser || tool == EditTool.checkbox) {
                  _activeTool = EditTool.signature;
                } else if (tool == EditTool.signature) {
                  _showSignatureSelectionSheet();
                } else if (tool == EditTool.text) {
                  _showTextOverlayDialog();
                }
              } else {
                _activeTool = tool;
                if (tool != EditTool.signature) {
                  _signatureBytes = null;
                  _signatureImage = null;
                }
                if (tool == EditTool.signature) {
                  _showSignatureSelectionSheet();
                } else if (tool == EditTool.text) {
                  _showTextOverlayDialog();
                }
              }
            });
          }
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF6366F1) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              customIcon ??
                  Icon(
                    icon,
                    size: 22,
                    color: isActive 
                        ? Colors.white 
                        : (isProOnly && !isProUnlocked ? const Color(0xFF38BDF8) : (isDark ? Colors.white70 : const Color(0xFF64748B))),
                  ),
              if (isProOnly && !isProUnlocked)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Color(0xFF4F46E5),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.star, size: 8, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolSettingsPanel() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_activeTool == EditTool.checkbox) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B).withOpacity(0.95) : Colors.white.withOpacity(0.95),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: ['✓', '✗', '●'].map((symbol) {
                final isSel = _activeCheckboxMark == symbol;
                return GestureDetector(
                  onTap: () => setState(() => _activeCheckboxMark = symbol),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    margin: const EdgeInsets.only(left: 6),
                    decoration: BoxDecoration(
                      color: isSel ? const Color(0xFF4F46E5) : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      symbol,
                      style: TextStyle(
                        color: isSel ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            Row(
              children: [
                const Color(0xFF15803D), // Green
                const Color(0xFF1E3A8A), // Blue
                const Color(0xFFB91C1C), // Red
                Colors.black,
              ].map((col) {
                final isSel = _checkboxColor == col;
                return GestureDetector(
                  onTap: () => setState(() => _checkboxColor = col),
                  child: Container(
                    width: 26,
                    height: 26,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSel ? Colors.white : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      );
    }

    final bool isPencil = _activeTool == EditTool.pencil;
    
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B).withOpacity(0.95) : Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isPencil ? Icons.line_weight : Icons.crop_square,
                color: isDark ? Colors.white70 : const Color(0xFF64748B),
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                isPencil ? '${getStr('brush_size')}: ${_pencilSize.toInt()}' : '${getStr('eraser_size')}: ${_eraserSize.toInt()}',
                style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0F172A), fontSize: 12, fontWeight: FontWeight.bold),
              ),
              Expanded(
                child: Slider(
                  value: isPencil ? _pencilSize : _eraserSize,
                  min: isPencil ? 1.0 : 5.0,
                  max: isPencil ? 20.0 : 60.0,
                  activeColor: const Color(0xFF6366F1),
                  inactiveColor: isDark ? Colors.white24 : Colors.grey[300],
                  onChanged: (val) {
                    setState(() {
                      if (isPencil) {
                        _pencilSize = val;
                      } else {
                        _eraserSize = val;
                      }
                    });
                  },
                ),
              ),
            ],
          ),
          
          if (isPencil) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                ...[Colors.black, Colors.blue, Colors.red, Colors.yellow].map((color) {
                  final bool isSelected = _pencilColor == color;
                  return GestureDetector(
                    onTap: () => setState(() => _pencilColor = color),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? Colors.white : Colors.transparent,
                          width: 2,
                        ),
                        boxShadow: [
                          if (isSelected)
                            BoxShadow(
                              color: color.withOpacity(0.5),
                              blurRadius: 4,
                              spreadRadius: 1,
                            ),
                        ],
                      ),
                    ),
                  );
                }),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.colorize, color: Colors.white70, size: 20),
                  onPressed: () {
                    setState(() {
                      _isSamplingColor = true;
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(getStr('sample_color_desc')),
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  },
                  tooltip: getStr('sample_color'),
                ),
                IconButton(
                  icon: const Icon(Icons.palette, color: Colors.white70, size: 20),
                  onPressed: _showCustomColorDialog,
                  tooltip: getStr('color_picker'),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '${getStr('eraser_shape')}:',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(getStr('square')),
                  selected: _eraserIsSquare,
                  onSelected: (val) => setState(() => _eraserIsSquare = true),
                  selectedColor: const Color(0xFF6366F1),
                  backgroundColor: Colors.white10,
                  labelStyle: TextStyle(color: _eraserIsSquare ? Colors.white : Colors.white70, fontSize: 11),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(getStr('circle')),
                  selected: !_eraserIsSquare,
                  onSelected: (val) => setState(() => _eraserIsSquare = false),
                  selectedColor: const Color(0xFF6366F1),
                  backgroundColor: Colors.white10,
                  labelStyle: TextStyle(color: !_eraserIsSquare ? Colors.white : Colors.white70, fontSize: 11),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.colorize, color: Colors.white70, size: 20),
                  onPressed: () {
                    setState(() {
                      _isSamplingColor = true;
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(getStr('sample_color_desc')),
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  },
                  tooltip: getStr('sample_color'),
                ),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: _eraserColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white38),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // PDF page sizes loaded on startup
  List<Size> _pdfPageSizes = [];
  List<int> _pdfPageRotations = [];

  // Active Signature Overlay State
  Uint8List? _signatureBytes;
  ui.Image? _signatureImage;
  String? _signatureCaption;


  // Page-relative values for active signature
  double _overlayRx = 0.5; // center X (0.0 to 1.0)
  double _overlayRy = 0.5; // center Y (0.0 to 1.0)
  double _overlayRw = 0.3; // width relative to page width (0.0 to 1.0)
  double _overlayRotation = 0.0; // In radians

  // Gesture Tracker Base values
  double _baseRw = 0.3;
  double _baseRotation = 0.0;
  double _baseRx = 0.5;
  double _baseRy = 0.5;
  Offset _startFocalPoint = Offset.zero;

  @override
  void initState() {
    super.initState();
    _currentPdfBytes = widget.pdfBytes;
    _currentSessionSignedPath = widget.filePath;
    if (widget.pdfName.startsWith('scan_')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _autosaveDocumentToArchive(widget.pdfBytes);
      });
    }
  }

  @override
  void dispose() {
    _pdfViewerController.dispose();
    _cleanupHistoryCache();
    super.dispose();
  }


  Size? _getViewportSize() {
    if (_pdfViewerKey.currentContext == null) return null;
    final renderBox = _pdfViewerKey.currentContext!.findRenderObject() as RenderBox?;
    if (renderBox == null) return null;
    // Exclude the 100px bottom padding used for the floating toolbar space
    return Size(renderBox.size.width, (renderBox.size.height - 100).clamp(1.0, double.infinity));
  }

  double _getWPageZoomed() {
    final viewportSize = _getViewportSize();
    if (viewportSize == null || _pdfPageSizes.isEmpty) return 1.0;

    final pageIndex = _currentPage - 1;
    if (pageIndex < 0 || pageIndex >= _pdfPageSizes.length) return 1.0;
    final pdfSize = _pdfPageSizes[pageIndex];

    final int rotation = _pdfPageRotations.length > pageIndex ? _pdfPageRotations[pageIndex] : 0;
    final bool isRotated90or270 = rotation == 90 || rotation == 270;

    final double W_viewport = viewportSize.width;
    final double W_pdf = isRotated90or270 ? pdfSize.height : pdfSize.width;

    final double fitScale = W_viewport / W_pdf;
    final double W_page_unzoomed = W_pdf * fitScale;

    return W_page_unzoomed * _zoomLevel;
  }

  double _getHPageZoomed() {
    final viewportSize = _getViewportSize();
    if (viewportSize == null || _pdfPageSizes.isEmpty) return 1.0;

    final pageIndex = _currentPage - 1;
    if (pageIndex < 0 || pageIndex >= _pdfPageSizes.length) return 1.0;
    final pdfSize = _pdfPageSizes[pageIndex];

    final int rotation = _pdfPageRotations.length > pageIndex ? _pdfPageRotations[pageIndex] : 0;
    final bool isRotated90or270 = rotation == 90 || rotation == 270;

    final double W_viewport = viewportSize.width;
    final double W_pdf = isRotated90or270 ? pdfSize.height : pdfSize.width;
    final double H_pdf = isRotated90or270 ? pdfSize.width : pdfSize.height;

    final double fitScale = W_viewport / W_pdf;
    final double H_page_unzoomed = H_pdf * fitScale;

    return H_page_unzoomed * _zoomLevel;
  }

  Offset _getPageStart() {
    final viewportSize = _getViewportSize();
    if (viewportSize == null || _pdfPageSizes.isEmpty) return Offset.zero;

    final pageIndex = _currentPage - 1;
    if (pageIndex < 0 || pageIndex >= _pdfPageSizes.length) return Offset.zero;
    final pdfSize = _pdfPageSizes[pageIndex];

    final int rotation = _pdfPageRotations.length > pageIndex ? _pdfPageRotations[pageIndex] : 0;
    final bool isRotated90or270 = rotation == 90 || rotation == 270;

    final double W_viewport = viewportSize.width;
    final double H_viewport = viewportSize.height;
    final double W_pdf = isRotated90or270 ? pdfSize.height : pdfSize.width;
    final double H_pdf = isRotated90or270 ? pdfSize.width : pdfSize.height;

    final double fitScale = W_viewport / W_pdf;
    final double W_page_zoomed = W_pdf * fitScale * _zoomLevel;

    double scrollX = 0.0;
    double scrollY = 0.0;
    try {
      scrollX = _pdfViewerController.scrollOffset.dx;
      scrollY = _pdfViewerController.scrollOffset.dy;
    } catch (_) {}

    // Calculate unzoomed cumulative Y offset of pages before the current page
    double unzoomedCumulativeY = 0.0;
    const double pageSpacing = 12.0;
    for (int i = 0; i < pageIndex; i++) {
      final prevSize = _pdfPageSizes[i];
      final int prevRot = _pdfPageRotations.length > i ? _pdfPageRotations[i] : 0;
      final bool prevRotated = prevRot == 90 || prevRot == 270;
      final double prevW = prevRotated ? prevSize.height : prevSize.width;
      final double prevH = prevRotated ? prevSize.width : prevSize.height;
      final double prevFitScale = W_viewport / prevW;
      unzoomedCumulativeY += prevH * prevFitScale + pageSpacing;
    }

    // Calculate total unzoomed document height to determine if centering is active
    double unzoomedTotalHeight = 0.0;
    for (int i = 0; i < _pdfPageSizes.length; i++) {
      final size = _pdfPageSizes[i];
      final int rot = _pdfPageRotations.length > i ? _pdfPageRotations[i] : 0;
      final bool rotated = rot == 90 || rot == 270;
      final double w = rotated ? size.height : size.width;
      final double h = rotated ? size.width : size.height;
      final double fScale = W_viewport / w;
      unzoomedTotalHeight += h * fScale;
      if (i < _pdfPageSizes.length - 1) {
        unzoomedTotalHeight += pageSpacing;
      }
    }

    final double totalZoomedHeight = unzoomedTotalHeight * _zoomLevel;

    final double x_page_start = W_viewport > W_page_zoomed
        ? (W_viewport - W_page_zoomed) / 2
        : -scrollX * _zoomLevel;

    final double y_page_start = totalZoomedHeight < H_viewport
        ? (H_viewport - totalZoomedHeight) / 2 + unzoomedCumulativeY * _zoomLevel
        : (unzoomedCumulativeY - scrollY) * _zoomLevel;

    debugPrint('POSITION DEBUG: zoom=$_zoomLevel, fitScale=$fitScale, scroll=($scrollX, $scrollY), unzoomedCumulativeY=$unzoomedCumulativeY, totalZoomedHeight=$totalZoomedHeight, viewport=(${W_viewport}x${H_viewport}), pageStart=(${x_page_start}, ${y_page_start})');

    return Offset(x_page_start, y_page_start);
  }

  Future<void> _loadSignatureFromBytes(
    Uint8List bytes, {
    String? defaultLabel,
    double? initialRx,
    double? initialRy,
    double? initialRw,
  }) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();

    final double W_page_zoomed = _getWPageZoomed();
    final double H_page_zoomed = _getHPageZoomed();
    final viewportSize = _getViewportSize();

    double calculatedRx = initialRx ?? 0.5;
    double calculatedRy = initialRy ?? 0.5;
    double calculatedRw = initialRw ?? 0.3;

    if (initialRx == null && viewportSize != null && W_page_zoomed > 0 && H_page_zoomed > 0) {
      final double W_viewport = viewportSize.width;
      final double H_viewport = viewportSize.height;

      final Offset pageStart = _getPageStart();
      final double centerXOnPage = W_viewport / 2 - pageStart.dx;
      final double centerYOnPage = H_viewport / 2 - pageStart.dy;

      // Normalize to page relative coordinate (0.0 to 1.0)
      calculatedRx = (centerXOnPage / W_page_zoomed).clamp(0.0, 1.0);
      calculatedRy = (centerYOnPage / H_page_zoomed).clamp(0.0, 1.0);

      // Sizing: Target a screen-space width of 140 logical pixels, clamped to 40% of viewport width
      double targetVisualWidth = 140.0;
      targetVisualWidth = targetVisualWidth.clamp(40.0, W_viewport * 0.4);
      calculatedRw = (targetVisualWidth / W_page_zoomed).clamp(0.05, 0.9);
    }

    setState(() {
      _signatureBytes = bytes;
      _signatureImage = frame.image;
      _signatureCaption = defaultLabel;
      _overlayRx = calculatedRx;
      _overlayRy = calculatedRy;
      _overlayRw = calculatedRw;
      _overlayRotation = 0.0;
    });
  }

  Future<void> _prepareAssistantQuickSign(AssistantSignRequest request, int totalPages) async {
    final bool isHe = appLanguage.value == 'he';
    final int targetPage = request.resolveTargetPage(totalPages);

    if (targetPage != _currentPage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _pdfViewerController.jumpToPage(targetPage);
          setState(() => _currentPage = targetPage);
        }
      });
    }

    final savedSignatures = await SignatureStorage.getSignatures();
    if (!mounted) return;

    if (savedSignatures.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isHe
                ? 'אין עדיין חתימה שמורה באפליקציה. צור חתימה אחת והיא תוצב אוטומטית בפעמים הבאות.'
                : 'No saved signature found yet. Draw a signature once to enable quick-sign.',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }

    File chosenFile = savedSignatures.first;
    final query = request.signatureQuery?.toLowerCase();
    if (query != null && query.isNotEmpty) {
      for (final file in savedSignatures) {
        final labelHe = getSignatureLabel(file, 'he').toLowerCase();
        final labelEn = getSignatureLabel(file, 'en').toLowerCase();
        if (labelHe.contains(query) || labelEn.contains(query)) {
          chosenFile = file;
          break;
        }
      }
    }

    final bytes = await chosenFile.readAsBytes();
    if (!mounted) return;

    // Wait briefly so jumpToPage & viewport metrics settle before positioning overlay
    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;

    await _loadSignatureFromBytes(
      bytes,
      defaultLabel: request.resolveCaption(),
      initialRx: request.rx,
      initialRy: request.ry,
      initialRw: request.rw,
    );

    if (mounted) {
      setState(() => _showAssistantBanner = true);
    }
  }

  Future<void> _approveAssistantQuickSign() async {
    final request = widget.assistantRequest;
    if (request != null && request.isBatchAllPages && _signatureBytes != null) {
      Uint8List bytesToBake = _signatureBytes!;
      if (_signatureCaption != null && _signatureCaption!.isNotEmpty) {
        bytesToBake = await _combineSignatureAndCaption(_signatureBytes!, _signatureCaption!);
      }

      BatchPlacementCorner corner = BatchPlacementCorner.bottomLeft;
      if (request.ry < 0.5) {
        corner = request.rx >= 0.5 ? BatchPlacementCorner.topRight : BatchPlacementCorner.topLeft;
      } else if ((request.rx - 0.5).abs() < 0.15) {
        corner = BatchPlacementCorner.bottomCenter;
      } else if (request.rx >= 0.5) {
        corner = BatchPlacementCorner.bottomRight;
      }

      final config = BatchSignConfig(
        signatureBytes: bytesToBake,
        corner: corner,
        pageRule: BatchPageRule.allPages,
        totalPages: _pdfPageSizes.isNotEmpty ? _pdfPageSizes.length : 1,
        relativeWidth: _overlayRw.clamp(0.10, 0.40),
      );
      await _applyBatchSigning(config);
      if (mounted) {
        setState(() {
          _signatureBytes = null;
          _signatureImage = null;
          _signatureCaption = null;
          _showAssistantBanner = false;
        });
      }
      return;
    }

    await _confirmActiveSignaturePlacement();
  }

  Future<void> _drawSignature() async {
    final processed = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (context) => const SignatureDrawScreen(),
      ),
    );
    if (processed != null) {
      if (!mounted) return;
      final label = await _promptSignatureLabel(context, appLanguage.value);
      await SignatureStorage.saveSignature(processed, label: label, process: false);
      await _loadSignatureFromBytes(processed, defaultLabel: label);
    }
  }

  Future<void> _scanSignatureFromCamera() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 800,
      maxHeight: 800,
    );
    if (image != null) {
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final processed = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (context) => SignatureCropEditorScreen(imageBytes: bytes),
        ),
      );
      if (processed != null) {
        if (!mounted) return;
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
        await _loadSignatureFromBytes(processed, defaultLabel: label);
      }
    }
  }

  Future<void> _pickSignatureFromGallery() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
    );
    if (image != null) {
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final processed = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (context) => SignatureCropEditorScreen(imageBytes: bytes),
        ),
      );
      if (processed != null) {
        if (!mounted) return;
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
        await _loadSignatureFromBytes(processed, defaultLabel: label);
      }
    }
  }

  Future<void> _undoLastSignature() async {
    if (_pdfHistoryPaths.isEmpty) return;
    final lastPath = _pdfHistoryPaths.removeLast();
    try {
      final file = File(lastPath);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        

        _targetPageToRestore = _currentPage;
        setState(() {
          _currentPdfBytes = bytes;
          _pdfUpdateCounter++;

          // Cancel active signature if editing
          _signatureBytes = null;
          _signatureImage = null;
        });

        // Update the autosaved file in the archive to match the undone state
        await _autosaveDocumentToArchive(bytes);

        await file.delete();
      }
    } catch (e) {
      debugPrint('Error reading/deleting history file: $e');
    }
  }

  Future<void> _openPageEditor(BuildContext context) async {
    // 1. If there's an active signature overlay, warn or bake it first!
    if (_signatureBytes != null && _signatureImage != null) {
      final confirmBake = await showDialog<bool>(
        context: context,
        builder: (context) => Directionality(
          textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
          child: AlertDialog(
            title: Text(getStr('pro_feature_title')),
            content: Text(appLanguage.value == 'he' 
                ? 'יש לשים את החתימה הנוכחית לפני המעבר לעריכת דפים. לשים כעת?'
                : 'You must place the current signature before editing pages. Place now?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(getStr('cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(getStr('save')),
              ),
            ],
          ),
        ),
      );
      
      if (confirmBake == true) {
        await _confirmActiveSignaturePlacement();
      } else {
        return; // cancel opening editor
      }
    }

    // 2. Open PageEditorScreen
    final result = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (context) => PageEditorScreen(
          pdfBytes: currentPdfBytes,
          isPro: IapService.instance.isPro.value,
        ),
      ),
    );

    // 3. If edits are returned, save old state to history and update active PDF
    if (result != null) {
      await _pushToHistory(currentPdfBytes);
      await _autosaveDocumentToArchive(result);
      _targetPageToRestore = _currentPage;
      setState(() {
        _currentPdfBytes = result;
        _pdfUpdateCounter++;
      });
    }
  }

  /// מסובב את העמוד הנוכחי ב-90° בכיוון השעון
  Future<void> _rotateCurrentPage() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      await _pushToHistory(currentPdfBytes);
      final sf.PdfDocument doc = sf.PdfDocument(inputBytes: currentPdfBytes);
      final int pageIdx = _currentPage - 1;
      if (pageIdx >= 0 && pageIdx < doc.pages.count) {
        final sf.PdfPage page = doc.pages[pageIdx];
        final sf.PdfPageRotateAngle current = page.rotation;
        // סיבוב 90° עם השעון
        sf.PdfPageRotateAngle next;
        switch (current) {
          case sf.PdfPageRotateAngle.rotateAngle0:
            next = sf.PdfPageRotateAngle.rotateAngle90;
            break;
          case sf.PdfPageRotateAngle.rotateAngle90:
            next = sf.PdfPageRotateAngle.rotateAngle180;
            break;
          case sf.PdfPageRotateAngle.rotateAngle180:
            next = sf.PdfPageRotateAngle.rotateAngle270;
            break;
          case sf.PdfPageRotateAngle.rotateAngle270:
            next = sf.PdfPageRotateAngle.rotateAngle0;
            break;
        }
        page.rotation = next;
      }
      final List<int> saved = doc.saveSync();
      doc.dispose();
      _targetPageToRestore = _currentPage;
      setState(() {
        _currentPdfBytes = Uint8List.fromList(saved);
        _pdfUpdateCounter++;
      });
    } catch (e) {
      debugPrint('Error rotating page: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('שגיאה בסיבוב עמוד: $e')),
      );
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _confirmActiveSignaturePlacement() async {
    if (_signatureBytes == null || _signatureImage == null) return;

    setState(() => _isProcessing = true);

    try {
      Uint8List bytesToBake = _signatureBytes!;
      ui.Image imageToBake = _signatureImage!;

      if (_signatureCaption != null && _signatureCaption!.isNotEmpty) {
        bytesToBake = await _combineSignatureAndCaption(_signatureBytes!, _signatureCaption!);
        final codec = await ui.instantiateImageCodec(bytesToBake);
        final frame = await codec.getNextFrame();
        imageToBake = frame.image;
      }

      final params = PdfBakeParams(
        pdfBytes: currentPdfBytes,
        signatureBytes: bytesToBake,
        signatureWidth: imageToBake.width,
        signatureHeight: imageToBake.height,
        pageNumber: _currentPage,
        rx: _overlayRx,
        ry: _overlayRy,
        rw: _overlayRw,
        rotation: _overlayRotation,
      );

      final bakedBytes = await compute(_bakeSignatureCompute, params);

      // Save old state to history
      await _pushToHistory(currentPdfBytes);

      // Autosave to internal archive (recent files list)
      await _autosaveDocumentToArchive(bakedBytes);

      _targetPageToRestore = _currentPage;
      setState(() {
        _currentPdfBytes = bakedBytes;
        _pdfUpdateCounter++;

        // Reset active editing signature
        _signatureBytes = null;
        _signatureImage = null;
        _signatureCaption = null;
        _showAssistantBanner = false;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${getStr('error_baking')} $e')),
      );
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _deleteSignatureFromSheet(String path, StateSetter setSheetState, List<File> list) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => Directionality(
        textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(getStr('delete_signature')),
          content: Text(getStr('confirm_delete_signature')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(getStr('cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(getStr('delete')),
            ),
          ],
        ),
      ),
    );
    if (confirm == true) {
      await SignatureStorage.deleteSignature(path);
      final updated = await SignatureStorage.getSignatures();
      setSheetState(() {
        list.clear();
        list.addAll(updated);
      });
    }
  }

  Future<void> _showSignatureSelectionSheet() async {
    final List<File> savedSignatures = await SignatureStorage.getSignatures();

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Directionality(
              textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
              child: SafeArea(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          getStr('select_or_add'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ElevatedButton.icon(
                                onPressed: () async {
                                  Navigator.pop(context);
                                  await _drawSignature();
                                },
                                icon: const Icon(Icons.draw_rounded, color: Color(0xFF2563EB)),
                                label: Text(getStr('add_by_drawing')),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  Navigator.pop(context);
                                  await _scanSignatureFromCamera();
                                },
                                icon: const Icon(Icons.camera_alt),
                                label: Text(getStr('camera')),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  Navigator.pop(context);
                                  await _pickSignatureFromGallery();
                                },
                                icon: const Icon(Icons.photo_library),
                                label: Text(getStr('gallery')),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  final isPro = IapService.instance.isPro.value;
                                  if (!isPro) {
                                    Navigator.pop(context);
                                    PremiumPaywall.show(context);
                                    return;
                                  }
                                  Navigator.pop(context);
                                  final stampBytes = await Navigator.push<Uint8List>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const BusinessStampGeneratorScreen(),
                                    ),
                                  );
                                  if (stampBytes != null) {
                                    _loadSignatureFromBytes(stampBytes);
                                  }
                                },
                                icon: const Icon(Icons.verified_outlined, color: Color(0xFF38BDF8)),
                                label: Row(
                                  children: [
                                    Text(getStr('business_stamp_generator')),
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF38BDF8)]),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1E293B),
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Divider(),
                        const SizedBox(height: 8),
                        Text(
                          getStr('saved_signatures'),
                          style: const TextStyle(fontSize: 14, color: Colors.grey),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 125,
                          child: savedSignatures.isEmpty
                              ? Center(
                                  child: Text(
                                    getStr('no_saved_device'),
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                )
                              : ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: savedSignatures.length,
                                  itemBuilder: (context, index) {
                                    final file = savedSignatures[index];
                                    final label = getSignatureLabel(file, appLanguage.value);
                                    return GestureDetector(
                                      onTap: () async {
                                        Navigator.pop(context);
                                        final bytes = await file.readAsBytes();
                                        _loadSignatureFromBytes(bytes);
                                      },
                                      onLongPress: () => _deleteSignatureFromSheet(file.path, setSheetState, savedSignatures),
                                      child: Card(
                                        clipBehavior: Clip.antiAlias,
                                        color: Colors.white,
                                        elevation: 2,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
                                        ),
                                        child: SizedBox(
                                          width: 125,
                                          child: Stack(
                                            children: [
                                              Column(
                                                children: [
                                                  Expanded(
                                                    child: Container(
                                                      color: Colors.white,
                                                      padding: const EdgeInsets.all(8.0),
                                                      child: Center(
                                                        child: Image.file(
                                                          file,
                                                          fit: BoxFit.contain,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  Container(
                                                    width: double.infinity,
                                                    color: const Color(0xFFF8FAFC),
                                                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                                                    child: Text(
                                                      label,
                                                      textAlign: TextAlign.center,
                                                      style: const TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.bold,
                                                        color: Color(0xFF0F172A),
                                                      ),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              // Delete stamp button (Free feature for all users)
                                              Positioned(
                                                top: 4,
                                                right: 4,
                                                child: InkWell(
                                                  onTap: () => _deleteSignatureFromSheet(file.path, setSheetState, savedSignatures),
                                                  child: Container(
                                                    padding: const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: Colors.red.withOpacity(0.85),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(Icons.close, color: Colors.white, size: 12),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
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
            );
          },
        );
      },
    );
  }

  Future<void> _saveDocument() async {
    setState(() => _isProcessing = true);

    try {
      // If there's an active signature editing, bake it now
      if (_signatureBytes != null && _signatureImage != null) {
        await _confirmActiveSignaturePlacement();
      }

      Uint8List finalBytes = currentPdfBytes;

      // Save to internal archive
      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      if (!await archiveDir.exists()) {
        await archiveDir.create(recursive: true);
      }
      
      final cleanName = widget.pdfName.replaceAll('.pdf', '');
      if (_currentSessionSignedPath == null) {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final filename = '${cleanName}_signed_$timestamp.pdf';
        _currentSessionSignedPath = '${archiveDir.path}/$filename';
      }
      final file = File(_currentSessionSignedPath!);
      await file.writeAsBytes(finalBytes);
      final filename = _currentSessionSignedPath!.split(Platform.isWindows ? '\\' : '/').last;

      // Attempt to save to public Downloads or chosen folder
      String? targetDirPath;
      bool savedSuccessfully = false;

      if (Platform.isAndroid) {
        final defaultDownloadDir = Directory('/storage/emulated/0/Download');
        if (await defaultDownloadDir.exists()) {
          try {
            final targetFile = File('${defaultDownloadDir.path}/$filename');
            await targetFile.writeAsBytes(finalBytes);
            targetDirPath = defaultDownloadDir.path;
            savedSuccessfully = true;
          } catch (e) {
            debugPrint('Writing to /storage/emulated/0/Download failed: $e. Falling back to folder picker.');
          }
        }
      }

      if (!savedSuccessfully) {
        // Fallback to picker
        final selectedDir = await FilePicker.platform.getDirectoryPath();
        if (selectedDir != null) {
          final targetFile = File('$selectedDir/$filename');
          await targetFile.writeAsBytes(finalBytes);
          targetDirPath = selectedDir;
          savedSuccessfully = true;
        } else {
          // User cancelled folder picker
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(getStr('cancel'))),
          );
          setState(() => _isProcessing = false);
          return;
        }
      }

      if (savedSuccessfully) {
        final successMsg = appLanguage.value == 'he'
            ? 'המסמך נשמר בהצלחה ב-$targetDirPath'
            : 'Document saved successfully to $targetDirPath';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMsg),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.of(context).pop(); // Return to dashboard
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('שגיאה: $e')));
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _saveAndShare() async {
    setState(() => _isProcessing = true);

    try {
      // If there's an active signature editing, bake it now
      if (_signatureBytes != null && _signatureImage != null) {
        await _confirmActiveSignaturePlacement();
      }

      Uint8List finalBytes = currentPdfBytes;

      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      if (!await archiveDir.exists()) {
        await archiveDir.create(recursive: true);
      }
      
      final cleanName = widget.pdfName.replaceAll('.pdf', '');
      if (_currentSessionSignedPath == null) {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final filename = '${cleanName}_signed_$timestamp.pdf';
        _currentSessionSignedPath = '${archiveDir.path}/$filename';
      }
      final file = File(_currentSessionSignedPath!);
      await file.writeAsBytes(finalBytes);

      await Share.shareXFiles(
        [XFile(file.path)],
        text: getStr('app_title'),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('שגיאה: $e')));
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  String _formatCurrentDate() {
    final now = DateTime.now();
    final day = now.day.toString().padLeft(2, '0');
    final month = now.month.toString().padLeft(2, '0');
    final year = (now.year % 100).toString().padLeft(2, '0');
    return '$day/$month/$year';
  }

  Future<Uint8List> _combineSignatureAndCaption(Uint8List sigBytes, String caption) async {
    final codec = await ui.instantiateImageCodec(sigBytes);
    final frame = await codec.getNextFrame();
    final sigImage = frame.image;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final double fontSize = sigImage.height * 0.12;
    final textPainter = TextPainter(
      text: TextSpan(
        text: caption,
        style: TextStyle(
          fontSize: fontSize.clamp(12.0, 48.0),
          color: Colors.black,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.rtl,
    );
    textPainter.layout();

    final double padding = sigImage.height * 0.08;
    final double combinedWidth = max(sigImage.width.toDouble(), textPainter.width) + 16.0;
    final double combinedHeight = sigImage.height + padding + textPainter.height + 16.0;

    final double sigLeft = (combinedWidth - sigImage.width) / 2;
    canvas.drawImage(sigImage, Offset(sigLeft, 8.0), Paint());

    final double textLeft = (combinedWidth - textPainter.width) / 2;
    final double textTop = 8.0 + sigImage.height + padding;
    textPainter.paint(canvas, Offset(textLeft, textTop));

    final picture = recorder.endRecording();
    final combinedImage = await picture.toImage(combinedWidth.ceil(), combinedHeight.ceil());
    final byteData = await combinedImage.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return sigBytes;
    return byteData.buffer.asUint8List();
  }

  Future<String?> _promptCaption(BuildContext context, String currentCaption) async {
    final controller = TextEditingController(text: currentCaption);
    final isRtl = appLanguage.value == 'he';
    return showDialog<String>(
      context: context,
      builder: (context) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(getStr('stamp_caption')),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: getStr('stamp_label_prompt_hint'),
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, currentCaption),
              child: Text(getStr('cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: Text(getStr('save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _applyBatchSigning(BatchSignConfig config) async {
    setState(() => _isProcessing = true);
    try {
      final sfDoc = sf.PdfDocument(inputBytes: currentPdfBytes);
      final targetPages = config.getTargetPages();
      final sfBitmap = sf.PdfBitmap(config.signatureBytes);

      for (final p in targetPages) {
        if (p >= 1 && p <= sfDoc.pages.count) {
          final page = sfDoc.pages[p - 1];
          final double pageWidth = page.size.width;
          final double pageHeight = page.size.height;
          
          final double sigWidth = pageWidth * config.relativeWidth;
          final double sigHeight = sigWidth * (sfBitmap.height / sfBitmap.width);
          const double margin = 20.0;

          double x = margin;
          double y = pageHeight - sigHeight - margin;

          switch (config.corner) {
            case BatchPlacementCorner.bottomLeft:
              x = margin;
              y = pageHeight - sigHeight - margin;
              break;
            case BatchPlacementCorner.bottomRight:
              x = pageWidth - sigWidth - margin;
              y = pageHeight - sigHeight - margin;
              break;
            case BatchPlacementCorner.bottomCenter:
              x = (pageWidth - sigWidth) / 2;
              y = pageHeight - sigHeight - margin;
              break;
            case BatchPlacementCorner.topLeft:
              x = margin;
              y = margin;
              break;
            case BatchPlacementCorner.topRight:
              x = pageWidth - sigWidth - margin;
              y = margin;
              break;
          }

          page.graphics.drawImage(sfBitmap, ui.Rect.fromLTWH(x, y, sigWidth, sigHeight));
        }
      }

      final resultBytes = Uint8List.fromList(sfDoc.saveSync());
      sfDoc.dispose();

      // Save to temp history
      final tempDir = await getTemporaryDirectory();
      final historyPath = '${tempDir.path}/history_batch_${DateTime.now().millisecondsSinceEpoch}.pdf';
      await File(historyPath).writeAsBytes(resultBytes);

      setState(() {
        _currentPdfBytes = resultBytes;
        _pdfHistoryPaths.add(historyPath);
        _pdfUpdateCounter++;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('apply_batch_sign')),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      debugPrint('Batch signing error: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${getStr('error')}: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _exportPagesAsJpg() async {
    setState(() => _isProcessing = true);
    try {
      final images = await PdfToolsService.pdfToImages(currentPdfBytes);
      final tempDir = await getTemporaryDirectory();
      final List<XFile> xFiles = [];

      for (int i = 0; i < images.length; i++) {
        final imgFile = File('${tempDir.path}/page_${i + 1}_${DateTime.now().millisecondsSinceEpoch}.jpg');
        await imgFile.writeAsBytes(images[i]);
        xFiles.add(XFile(imgFile.path));
      }

      if (xFiles.isNotEmpty) {
        await Share.shareXFiles(xFiles, text: getStr('export_as_images'));
      }
    } catch (e) {
      debugPrint('Export JPG error: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${getStr('error')}: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  void _showPdfToolsBottomSheet(BuildContext context) {
    final isPro = IapService.instance.isPro.value;
    final isRtl = appLanguage.value == 'he';

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_fix_high, color: Color(0xFF6366F1)),
                      const SizedBox(width: 8),
                      Text(
                        getStr('pdf_tools'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF38BDF8)]),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.auto_awesome, color: Color(0xFF38BDF8)),
                  title: Text(getStr('batch_sign_title')),
                  subtitle: Text(isRtl ? 'חתימה או ראשי תיבות על כל העמודים בלחיצה אחת' : 'Apply signature or initials across pages'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (!isPro) {
                      PremiumPaywall.show(context);
                      return;
                    }
                    final config = await BatchSignDialog.show(context, _pdfViewerController.pageCount, currentPdfBytes);
                    if (config != null) {
                      _applyBatchSigning(config);
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.water_drop_outlined, color: Color(0xFF38BDF8)),
                  title: Text(getStr('add_watermark_title')),
                  subtitle: Text(isRtl ? 'הוספת סימן מים (סודי, טיוטה, נאמן למקור)' : 'Add custom watermark with opacity & angle'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (!isPro) {
                      PremiumPaywall.show(context);
                      return;
                    }
                    final result = await WatermarkEditorDialog.show(context, currentPdfBytes, _pdfViewerController.pageCount);
                    if (result != null) {
                      setState(() {
                        _currentPdfBytes = result;
                        _pdfUpdateCounter++;
                      });
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.compress, color: Color(0xFF38BDF8)),
                  title: Text(getStr('pdf_compressor_title')),
                  subtitle: Text(isRtl ? 'דחיסה והקטנת גודל הקובץ (יעד <2MB)' : 'Reduce file size with target presets'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (!isPro) {
                      PremiumPaywall.show(context);
                      return;
                    }
                    final result = await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PdfCompressorScreen(
                          initialPdfBytes: currentPdfBytes,
                          initialFileName: widget.pdfName,
                        ),
                      ),
                    );
                    if (result is Uint8List) {
                      setState(() {
                        _currentPdfBytes = result;
                        _pdfUpdateCounter++;
                      });
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined, color: Color(0xFF38BDF8)),
                  title: Text(getStr('export_as_images')),
                  subtitle: Text(isRtl ? 'ייצוא עמודי המסמך לתמונות JPG' : 'Export document pages as high-quality JPGs'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    if (!isPro) {
                      PremiumPaywall.show(context);
                      return;
                    }
                    _exportPagesAsJpg();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<Uint8List> textToImage(String text, {required double fontSize, required Color color}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.rtl,
    );
    
    textPainter.layout();
    textPainter.paint(canvas, const Offset(2, 2));
    
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      textPainter.width.ceil() + 6,
      textPainter.height.ceil() + 6,
    );
    
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) throw Exception("Could not generate text image");
    return byteData.buffer.asUint8List();
  }

  Widget _colorOption(Color color, Color selectedColor, Function(Color) onSelect) {
    final isSelected = color == selectedColor;
    return GestureDetector(
      onTap: () => onSelect(color),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? Colors.green : Colors.transparent,
            width: 3,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 4,
              spreadRadius: 1,
            )
          ]
        ),
      ),
    );
  }

  Future<void> _showTextInputDialog({
    required String initialText,
    required String title,
    required bool isPrintedName,
  }) async {
    final controller = TextEditingController(text: initialText);
    Color selectedColor = Colors.black;
    double selectedSize = 24.0;
    
    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Directionality(
              textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
              child: AlertDialog(
                title: Text(title, textAlign: TextAlign.center),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: controller,
                        decoration: InputDecoration(
                          hintText: getStr('enter_text_hint'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _colorOption(Colors.black, selectedColor, (c) => setDialogState(() => selectedColor = c)),
                          _colorOption(const Color(0xFF1E3A8A), selectedColor, (c) => setDialogState(() => selectedColor = c)), // Dark Blue
                          _colorOption(const Color(0xFF4F46E5), selectedColor, (c) => setDialogState(() => selectedColor = c)), // Indigo
                          _colorOption(Colors.red[800]!, selectedColor, (c) => setDialogState(() => selectedColor = c)),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text('${getStr('text_size')} ${selectedSize.round()}'),
                      Slider(
                        value: selectedSize,
                        min: 14.0,
                        max: 48.0,
                        divisions: 17,
                        onChanged: (val) => setDialogState(() => selectedSize = val),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(getStr('cancel')),
                  ),
                  TextButton(
                    onPressed: () async {
                      final text = controller.text.trim();
                      if (text.isNotEmpty) {
                        if (isPrintedName) {
                          await AppSettings.writeSetting('printed_name', text);
                        }
                        Navigator.pop(context);
                        final bytes = await textToImage(text, fontSize: selectedSize, color: selectedColor);
                        _loadSignatureFromBytes(bytes);
                      }
                    },
                    child: Text(getStr('save_confirm')),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showTextOverlayDialog() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Directionality(
          textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.text_format),
                    title: Text(getStr('free_text')),
                    onTap: () {
                      Navigator.pop(context);
                      _showTextInputDialog(
                        initialText: '',
                        title: getStr('free_text'),
                        isPrintedName: false,
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.date_range),
                    title: Text(getStr('current_date')),
                    onTap: () {
                      Navigator.pop(context);
                      _showTextInputDialog(
                        initialText: _formatCurrentDate(),
                        title: getStr('current_date'),
                        isPrintedName: false,
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.badge_outlined),
                    title: Text(getStr('printed_name')),
                    onTap: () async {
                      Navigator.pop(context);
                      final savedName = await AppSettings.getPrintedName();
                      _showTextInputDialog(
                        initialText: savedName,
                        title: getStr('printed_name_saved'),
                        isPrintedName: true,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final double W_page_zoomed = _getWPageZoomed();
    final double H_page_zoomed = _getHPageZoomed();
    final Offset pageStart = _getPageStart();

    // Active signature calculations if present
    double activeSigLeft = 0;
    double activeSigTop = 0;
    double activeSigWidth = 0;
    double activeSigHeight = 0;
    double toolbarLeft = 0;
    double toolbarTop = 0;

    if (_signatureBytes != null && _signatureImage != null) {
      activeSigWidth = _overlayRw * W_page_zoomed;
      activeSigHeight = activeSigWidth * (_signatureImage!.height / _signatureImage!.width);
      final double activeSigCenterX = pageStart.dx + _overlayRx * W_page_zoomed;
      final double activeSigCenterY = pageStart.dy + _overlayRy * H_page_zoomed;
      activeSigLeft = activeSigCenterX - activeSigWidth / 2;
      activeSigTop = activeSigCenterY - activeSigHeight / 2;

      // Toolbar positioning (centered horizontally above or below the signature)
      toolbarTop = activeSigTop - 54;
      if (toolbarTop < 10) {
        toolbarTop = activeSigTop + activeSigHeight + 14;
      }
      final double screenWidth = MediaQuery.of(context).size.width;
      toolbarLeft = (activeSigCenterX - 80).clamp(10.0, screenWidth - 170.0);
    }

    final isRtl = appLanguage.value == 'he';
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Sign'),
          actions: [
            if (_pdfHistoryPaths.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.undo),
                onPressed: _undoLastSignature,
                tooltip: getStr('undo_last'),
              ),
            IconButton(
              icon: const Icon(Icons.rotate_right),
              onPressed: _rotateCurrentPage,
              tooltip: getStr('rotate_page'),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: IapService.instance.isPro,
              builder: (builderContext, isProUnlocked, child) {
                return IconButton(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        Icons.auto_stories,
                        color: isProUnlocked ? null : const Color(0xFF38BDF8),
                      ),
                      if (!isProUnlocked)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                              color: Color(0xFF4F46E5),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.star, size: 8, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                  onPressed: () {
                    if (isProUnlocked) {
                      _openPageEditor(context);
                    } else {
                      PremiumPaywall.show(context);
                    }
                  },
                  tooltip: getStr('page_editor_title'),
                );
              },
            ),
            ValueListenableBuilder<bool>(
              valueListenable: IapService.instance.isPro,
              builder: (builderContext, isProUnlocked, child) {
                return IconButton(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        Icons.auto_fix_high,
                        color: isProUnlocked ? null : const Color(0xFF38BDF8),
                      ),
                      if (!isProUnlocked)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                              color: Color(0xFF4F46E5),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.star, size: 8, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                  onPressed: () {
                    if (isProUnlocked) {
                      _showPdfToolsBottomSheet(context);
                    } else {
                      PremiumPaywall.show(context);
                    }
                  },
                  tooltip: getStr('pdf_tools'),
                );
              },
            ),
            if (_pdfHistoryPaths.isNotEmpty || _signatureBytes != null) ...[
              IconButton(
                icon: const Icon(Icons.share),
                onPressed: _isProcessing ? null : _saveAndShare,
                tooltip: getStr('share_document'),
              ),
              IconButton(
                icon: const Icon(Icons.save),
                onPressed: _isProcessing ? null : _saveDocument,
                tooltip: getStr('save_document'),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (ScrollNotification notification) {
                  if (_signatureBytes != null) {
                    setState(() {});
                  }
                  return false;
                },
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return RepaintBoundary(
                      key: _boundaryKey,
                      child: Container(
                        key: _pdfViewerKey,
                        // Bottom padding ensures the floating toolbar doesn't
                        // cover the last page content when scrolled to the end
                        padding: const EdgeInsets.only(bottom: 100),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: SfPdfViewer.memory(
                            currentPdfBytes,
                            key: ValueKey('pdf_viewer_$_pdfUpdateCounter'),
                            controller: _pdfViewerController,
                            canShowScrollHead: false,
                            pageLayoutMode: PdfPageLayoutMode.continuous,
                            pageSpacing: 12,
                            scrollDirection: PdfScrollDirection.vertical,
                            enableTextSelection: false,
                            enableDocumentLinkAnnotation: false,
                            onTap: (PdfGestureDetails details) {
                              if (details.pageNumber == _currentPage) {
                                final pageIndex = _currentPage - 1;
                                if (pageIndex >= 0 && pageIndex < _pdfPageSizes.length) {
                                  final double pdfWidth = _pdfPageSizes[pageIndex].width;
                                  final double pdfHeight = _pdfPageSizes[pageIndex].height;
                                  final int rotation = _pdfPageRotations.length > pageIndex ? _pdfPageRotations[pageIndex] : 0;
                                  final bool isRotated = rotation == 90 || rotation == 270;
                                  final double visualWidth = isRotated ? pdfHeight : pdfWidth;
                                  final double visualHeight = isRotated ? pdfWidth : pdfHeight;

                                  if (_signatureBytes != null) {
                                    setState(() {
                                      // details.pagePosition is in visual page space
                                      final double rx = (details.pagePosition.dx / visualWidth).clamp(0.0, 1.0);
                                      final double ry = (details.pagePosition.dy / visualHeight).clamp(0.0, 1.0);
                                      _overlayRx = rx;
                                      _overlayRy = ry;
                                    });
                                  }
                                }
                              }
                            },
                            onDocumentLoaded: (PdfDocumentLoadedDetails details) {
                              try {
                                final formFields = _pdfViewerController.getFormFields();
                                for (final field in formFields) {
                                  field.readOnly = true;
                                }
                              } catch (e) {
                                debugPrint('Error locking form fields: $e');
                              }

                              if (_targetPageToRestore != null) {
                                final int targetPage = _targetPageToRestore!;
                                _targetPageToRestore = null;
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  _pdfViewerController.jumpToPage(targetPage);
                                });
                              }

                              final List<Size> sizes = [];
                              final List<int> rotations = [];
                              for (int i = 0; i < details.document.pages.count; i++) {
                                final page = details.document.pages[i];
                                sizes.add(Size(page.size.width, page.size.height));
                                int rotationAngle = 0;
                                switch (page.rotation) {
                                  case sf.PdfPageRotateAngle.rotateAngle90:
                                    rotationAngle = 90;
                                    break;
                                  case sf.PdfPageRotateAngle.rotateAngle180:
                                    rotationAngle = 180;
                                    break;
                                  case sf.PdfPageRotateAngle.rotateAngle270:
                                    rotationAngle = 270;
                                    break;
                                  default:
                                    rotationAngle = 0;
                                }
                                rotations.add(rotationAngle);
                              }
                              setState(() {
                                _pdfPageSizes = sizes;
                                _pdfPageRotations = rotations;
                                _zoomLevel = 1.0;
                              });

                              if (widget.assistantRequest != null && !_hasAppliedAssistantRequest) {
                                _hasAppliedAssistantRequest = true;
                                _prepareAssistantQuickSign(
                                  widget.assistantRequest!,
                                  details.document.pages.count,
                                );
                              }
                            },
                            onZoomLevelChanged: (PdfZoomDetails details) {
                              _zoomLevel = details.newZoomLevel;
                              if (_signatureBytes != null) {
                                setState(() {});
                              }
                            },
                            onPageChanged: (PdfPageChangedDetails details) {
                              if (_currentPage != details.newPageNumber) {
                                setState(() {
                                  _currentPage = details.newPageNumber;
                                  _zoomLevel = 1.0;
                                });
                              }
                            },
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Active Drawing Layer (Pencil / Eraser)
              if (_activeTool == EditTool.pencil || _activeTool == EditTool.eraser)
                Positioned.fill(
                  child: Listener(
                    onPointerDown: (PointerDownEvent event) {
                      _activePointerIds.add(event.pointer);
                      if (_activePointerIds.length == 1) {
                        _onDrawingPanStart(DragStartDetails(
                          localPosition: event.localPosition,
                          globalPosition: event.position,
                        ));
                      } else {
                        if (_isDrawing) {
                          _longPressTimer?.cancel();
                          setState(() {
                            _isDrawing = false;
                            _isAxisLocked = false;
                            _lockedY = null;
                            _drawingPoints.clear();
                          });
                        }
                      }
                    },
                    onPointerMove: (PointerMoveEvent event) {
                      if (_activePointerIds.length == 1 && _isDrawing) {
                        _onDrawingPanUpdate(DragUpdateDetails(
                          localPosition: event.localPosition,
                          globalPosition: event.position,
                          delta: event.delta,
                        ));
                      } else {
                        if (_isDrawing) {
                          _longPressTimer?.cancel();
                          setState(() {
                            _isDrawing = false;
                            _isAxisLocked = false;
                            _lockedY = null;
                            _drawingPoints.clear();
                          });
                        }
                      }
                    },
                    onPointerUp: (PointerUpEvent event) {
                      _activePointerIds.remove(event.pointer);
                      if (_isDrawing && _activePointerIds.isEmpty) {
                        _onDrawingPanEnd(DragEndDetails());
                      }
                    },
                    onPointerCancel: (PointerCancelEvent event) {
                      _activePointerIds.clear();
                      if (_isDrawing) {
                        _longPressTimer?.cancel();
                        setState(() {
                          _isDrawing = false;
                          _isAxisLocked = false;
                          _lockedY = null;
                          _drawingPoints.clear();
                        });
                      }
                    },
                    child: CustomPaint(
                      painter: DrawingPainter(
                        points: _drawingPoints,
                        pageStart: _getPageStart(),
                        pageWidth: _getWPageZoomed(),
                        pageHeight: _getHPageZoomed(),
                        color: _pencilColor,
                        strokeWidth: _activeTool == EditTool.pencil ? _pencilSize : _eraserSize,
                        isEraser: _activeTool == EditTool.eraser,
                        eraserIsSquare: _eraserIsSquare,
                        isAxisLocked: _isAxisLocked,
                        lockedY: _lockedY,
                      ),
                    ),
                  ),
                ),

              // Color Sampling Overlay
              if (_isSamplingColor)
                Positioned.fill(
                  child: GestureDetector(
                    onTapDown: (details) {
                      _sampleColorAt(details.localPosition);
                    },
                    child: Container(
                      color: Colors.black26,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.colorize, color: Colors.white, size: 18),
                              const SizedBox(width: 8),
                              Text(
                                getStr('sample_color_desc'),
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Horizontal Axis Lock Indicator
              if (_isAxisLocked && _drawingPoints.isNotEmpty)
                Positioned(
                  left: () {
                    final pageStart = _getPageStart();
                    final double fx = pageStart.dx + _drawingPoints.last.offset.dx * W_page_zoomed;
                    return (fx - 30).clamp(10.0, MediaQuery.of(context).size.width - 70.0);
                  }(),
                  top: () {
                    final pageStart = _getPageStart();
                    final double fy = pageStart.dy + _drawingPoints.last.offset.dy * H_page_zoomed;
                    return (fy - 60).clamp(10.0, MediaQuery.of(context).size.height - 100.0);
                  }(),
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1), // Indigo
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock, color: Colors.white, size: 14),
                          SizedBox(width: 4),
                          Icon(Icons.swap_horiz, color: Colors.white, size: 14),
                        ],
                      ),
                    ),
                  ),
                ),

              // Checkbox Placement Tap Overlay
              if (_activeTool == EditTool.checkbox)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapDown: (details) {
                      _placeCheckboxMarkAt(details.localPosition);
                    },
                  ),
                ),

              // Active Signature Overlay (Editable)
              if (_signatureBytes != null && _signatureImage != null)
                Positioned(
                  left: activeSigLeft - 10,
                  top: activeSigTop - 10,
                  child: GestureDetector(
                    onScaleStart: (details) {
                      _baseRw = _overlayRw;
                      _baseRotation = _overlayRotation;
                      _baseRx = _overlayRx;
                      _baseRy = _overlayRy;
                      _startFocalPoint = details.focalPoint;
                    },
                    onScaleUpdate: (details) {
                      setState(() {
                        _overlayRw = (_baseRw * details.scale).clamp(0.05, 0.9);
                        _overlayRotation = _baseRotation + details.rotation;

                        final Offset delta = details.focalPoint - _startFocalPoint;
                        final double deltaRx = delta.dx / W_page_zoomed;
                        final double deltaRy = delta.dy / H_page_zoomed;

                        final double rawRy = (_baseRy + deltaRy).clamp(0.0, 1.0);
                        _overlayRx = (_baseRx + deltaRx).clamp(0.0, 1.0);
                        _overlayRy = _snapToSignatureLine(rawRy);
                      });
                    },
                    child: Transform.rotate(
                      angle: _overlayRotation,
                      child: Stack(
                        children: [
                          Container(
                            width: activeSigWidth + 20,
                            height: activeSigHeight + 50,
                            color: Colors.transparent,
                          ),
                          Positioned(
                            left: 10,
                            top: 10,
                            child: Container(
                              key: _activeSignatureKey,
                              decoration: BoxDecoration(
                                border: Border.all(color: const Color(0xFF4F46E5), width: 1.5, style: BorderStyle.solid),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Image.memory(
                                    _signatureBytes!,
                                    width: activeSigWidth,
                                    height: activeSigHeight,
                                    fit: BoxFit.contain,
                                  ),
                                  if (_signatureCaption != null && _signatureCaption!.isNotEmpty)
                                    Container(
                                      color: Colors.white.withOpacity(0.8),
                                      width: activeSigWidth,
                                      padding: const EdgeInsets.symmetric(vertical: 2),
                                      child: Text(
                                        _signatureCaption!,
                                        style: TextStyle(
                                          color: Colors.black,
                                          fontSize: (activeSigWidth * 0.1).clamp(8.0, 20.0),
                                          fontWeight: FontWeight.bold,
                                        ),
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: activeSigWidth,
                            top: activeSigHeight,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (details) {
                                final RenderBox? renderBox = _activeSignatureKey.currentContext?.findRenderObject() as RenderBox?;
                                if (renderBox != null) {
                                  final Offset localCenter = Offset(renderBox.size.width / 2, renderBox.size.height / 2);
                                  final Offset globalCenter = renderBox.localToGlobal(localCenter);
                                  final double currentDistance = (details.globalPosition - globalCenter).distance;

                                  final double aspect = _signatureImage!.height / _signatureImage!.width;
                                  final double w = 2 * currentDistance / sqrt(1 + aspect * aspect);

                                  setState(() {
                                    _overlayRw = (w / W_page_zoomed).clamp(0.05, 0.9);
                                  });
                                }
                              },
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4F46E5),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.2),
                                      blurRadius: 4,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Floating Contextual Toolbar
              if (_signatureBytes != null && _signatureImage != null)
                Positioned(
                  left: toolbarLeft,
                  top: toolbarTop,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.2),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ],
                      border: Border.all(color: Colors.grey[200]!, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                          tooltip: getStr('delete_signature'),
                          onPressed: () {
                            setState(() {
                              _signatureBytes = null;
                              _signatureImage = null;
                              _signatureCaption = null;
                            });
                          },
                        ),
                        Container(height: 16, width: 1, color: Colors.grey[300]),
                        IconButton(
                          icon: const Icon(Icons.closed_caption_outlined, color: Color(0xFF4F46E5), size: 20),
                          tooltip: getStr('edit_caption'),
                          onPressed: () async {
                            final newCaption = await _promptCaption(context, _signatureCaption ?? '');
                            if (newCaption != null) {
                              setState(() {
                                _signatureCaption = newCaption;
                              });
                            }
                          },
                        ),
                        Container(height: 16, width: 1, color: Colors.grey[300]),
                        IconButton(
                          icon: const Icon(Icons.rotate_right, color: Color(0xFF4F46E5), size: 20),
                          tooltip: 'סובב 90°',
                          onPressed: () {
                            setState(() {
                              _overlayRotation = (_overlayRotation + pi / 2) % (2 * pi);
                            });
                          },
                        ),
                        Container(height: 16, width: 1, color: Colors.grey[300]),
                        IconButton(
                          icon: const Icon(Icons.check, color: Colors.green, size: 20),
                          tooltip: getStr('save'),
                          onPressed: _confirmActiveSignaturePlacement,
                        ),
                      ],
                    ),
                  ),
                ),

              // Floating Page Number Indicator
              if (_pdfPageSizes.isNotEmpty)
                Positioned(
                  bottom: 20 + (_activeTool == EditTool.pencil || _activeTool == EditTool.eraser ? 150 : 70),
                  left: 24,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.15),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Text(
                      getStr('page_indicator')
                          .replaceAll('{current}', '$_currentPage')
                          .replaceAll('{total}', '${_pdfPageSizes.length}'),
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),

              // Assistant Quick-Sign Approval Banner (Deep Link from Muse / External)
              if (_showAssistantBanner && widget.assistantRequest != null && _signatureBytes != null)
                Positioned(
                  top: 12,
                  left: 14,
                  right: 14,
                  child: Directionality(
                    textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
                    child: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(16),
                      color: const Color(0xFF1E1B4B),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.auto_awesome, color: Color(0xFFA5B4FC), size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    appLanguage.value == 'he'
                                        ? 'מוכן לחתימה (${widget.assistantRequest!.sourceLabel}) • ניתן להזיז ולשנות גודל'
                                        : 'Ready to sign (${widget.assistantRequest!.sourceLabel}) • Drag to adjust',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => setState(() => _showAssistantBanner = false),
                                  child: const Icon(Icons.close, color: Colors.white70, size: 18),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    icon: const Icon(Icons.check_circle_outline, size: 18),
                                    label: Text(
                                      widget.assistantRequest!.isBatchAllPages
                                          ? (appLanguage.value == 'he' ? 'אשר וחתום בכל העמודים' : 'Sign All Pages')
                                          : (appLanguage.value == 'he' ? 'אשר וחתום' : 'Approve & Sign'),
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                    ),
                                    onPressed: _approveAssistantQuickSign,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF6366F1),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.share_rounded, size: 16),
                                  label: Text(
                                    appLanguage.value == 'he' ? 'חתום ושתף' : 'Sign & Share',
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: () async {
                                    if (widget.assistantRequest!.isBatchAllPages) {
                                      await _approveAssistantQuickSign();
                                    }
                                    await _saveAndShare();
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Floating Main Editor Toolbar
              Positioned(
                bottom: 20,
                left: 20,
                right: 20,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_activeTool == EditTool.pencil || _activeTool == EditTool.eraser || _activeTool == EditTool.checkbox) ...[
                      _buildToolSettingsPanel(),
                      const SizedBox(height: 10),
                    ],
                    _buildMainToolbar(),
                  ],
                ),
              ),

              if (_isProcessing)
                Container(
                  color: Colors.black54,
                  child: const Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ColorWheelPicker extends StatefulWidget {
  final Color initialColor;
  final ValueChanged<Color> onColorChanged;

  const ColorWheelPicker({super.key, required this.initialColor, required this.onColorChanged});

  @override
  State<ColorWheelPicker> createState() => _ColorWheelPickerState();
}

class _ColorWheelPickerState extends State<ColorWheelPicker> {
  late double _hue;
  late double _saturation;
  late double _value;

  @override
  void initState() {
    super.initState();
    final hsv = HSVColor.fromColor(widget.initialColor);
    _hue = hsv.hue;
    _saturation = hsv.saturation;
    _value = hsv.value;
  }

  void _updateColorFromOffset(Offset localOffset, Size size) {
    final double centerX = size.width / 2;
    final double centerY = size.height / 2;
    final double dx = localOffset.dx - centerX;
    final double dy = localOffset.dy - centerY;
    
    final double radius = min(centerX, centerY);
    final double r = sqrt(dx * dx + dy * dy);

    if (r > 0) {
      final double theta = atan2(dy, dx);
      double hue = theta * 180 / pi;
      if (hue < 0) hue += 360;

      setState(() {
        _hue = hue;
        _saturation = (r / radius).clamp(0.0, 1.0);
      });
      _notifyColorChange();
    }
  }

  void _notifyColorChange() {
    widget.onColorChanged(HSVColor.fromAHSV(1.0, _hue, _saturation, _value).toColor());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onPanUpdate: (details) => _updateColorFromOffset(details.localPosition, const Size(200, 200)),
          onPanStart: (details) => _updateColorFromOffset(details.localPosition, const Size(200, 200)),
          onTapDown: (details) => _updateColorFromOffset(details.localPosition, const Size(200, 200)),
          child: SizedBox(
            width: 200,
            height: 200,
            child: CustomPaint(
              painter: ColorWheelPainter(hue: _hue, saturation: _saturation),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Icon(Icons.brightness_low, color: Colors.white70, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Slider(
                value: _value,
                min: 0.0,
                max: 1.0,
                activeColor: Colors.white,
                inactiveColor: Colors.white24,
                onChanged: (val) {
                  setState(() {
                    _value = val;
                  });
                  _notifyColorChange();
                },
              ),
            ),
            const Icon(Icons.brightness_high, color: Colors.white, size: 16),
          ],
        ),
      ],
    );
  }
}

class ColorWheelPainter extends CustomPainter {
  final double hue;
  final double saturation;

  ColorWheelPainter({required this.hue, required this.saturation});

  @override
  void paint(Canvas canvas, Size size) {
    final double centerX = size.width / 2;
    final double centerY = size.height / 2;
    final double radius = min(centerX, centerY);
    final Offset center = Offset(centerX, centerY);

    final List<Color> colors = [
      const Color(0xFFFF0000),
      const Color(0xFFFFFF00),
      const Color(0xFF00FF00),
      const Color(0xFF00FFFF),
      const Color(0xFF0000FF),
      const Color(0xFFFF00FF),
      const Color(0xFFFF0000),
    ];

    final Paint wheelPaint = Paint()
      ..shader = SweepGradient(colors: colors).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, wheelPaint);

    final Paint saturationPaint = Paint()
      ..shader = RadialGradient(
        colors: [Colors.white, Colors.white.withOpacity(0.0)],
        stops: const [0.0, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, saturationPaint);

    final double angle = hue * pi / 180;
    final double dist = saturation * radius;
    final Offset selectorOffset = Offset(
      centerX + dist * cos(angle),
      centerY + dist * sin(angle),
    );

    final Paint selectorPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    canvas.drawCircle(selectorOffset, 8, selectorPaint);

    final Paint selectorShadow = Paint()
      ..color = Colors.black45
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(selectorOffset, 9, selectorShadow);
  }

  @override
  bool shouldRepaint(covariant ColorWheelPainter oldDelegate) {
    return oldDelegate.hue != hue || oldDelegate.saturation != saturation;
  }
}

class SignatureCropEditorScreen extends StatefulWidget {
  final Uint8List imageBytes;

  const SignatureCropEditorScreen({super.key, required this.imageBytes});

  @override
  State<SignatureCropEditorScreen> createState() => _SignatureCropEditorScreenState();
}

class _SignatureCropEditorScreenState extends State<SignatureCropEditorScreen> {
  ui.Image? _previewImage;
  Uint8List? _previewRawPixels;
  ui.Image? _processedPreviewImage;

  bool _isLoading = true;
  bool _isSaving = false;

  // Normalized Crop Bounding Box coordinates
  double cropLeft = 0.1;
  double cropTop = 0.1;
  double cropRight = 0.9;
  double cropBottom = 0.9;

  // Cleaning Settings
  double _thresholdValue = 180.0;
  String _inkColor = 'original'; // 'original', 'black', 'blue'

  int _activeCorner = -1; // 0: TL, 1: TR, 2: BL, 3: BR
  bool _isPanningBox = false;
  Offset _panStartNormalizedOffset = Offset.zero;

  bool _isProcessingPreview = false;
  bool _needsProcessAgain = false;

  @override
  void initState() {
    super.initState();
    _initImage();
  }

  Future<void> _initImage() async {
    try {
      // Decode original to find original dimensions
      final codecOriginal = await ui.instantiateImageCodec(widget.imageBytes);
      final frameOriginal = await codecOriginal.getNextFrame();
      final imageOriginal = frameOriginal.image;

      final int origW = imageOriginal.width;
      final int origH = imageOriginal.height;

      // Downsample to max dimension 600 for fast real-time preview processing
      int targetW = origW;
      int targetH = origH;
      if (origW > 600 || origH > 600) {
        if (origW > origH) {
          targetW = 600;
          targetH = (origH * (600 / origW)).round();
        } else {
          targetH = 600;
          targetW = (origW * (600 / origH)).round();
        }
      }

      final previewCodec = await ui.instantiateImageCodec(
        widget.imageBytes,
        targetWidth: targetW,
        targetHeight: targetH,
      );
      final previewFrame = await previewCodec.getNextFrame();
      final previewImage = previewFrame.image;

      final ByteData? bd = await previewImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) throw Exception("Could not read image byte data");

      _previewImage = previewImage;
      _previewRawPixels = bd.buffer.asUint8List();

      // Dynamic default threshold calculation
      double maxBrightness = 0;
      for (int i = 0; i < _previewRawPixels!.length; i += 4) {
        final double b = (_previewRawPixels![i] + _previewRawPixels![i + 1] + _previewRawPixels![i + 2]) / 3.0;
        if (b > maxBrightness) maxBrightness = b;
      }
      _thresholdValue = (maxBrightness - 45.0).clamp(100.0, 245.0);

      setState(() {
        _isLoading = false;
      });

      _triggerPreviewUpdate();
    } catch (e) {
      debugPrint('Error loading image in editor: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('שגיאה בטעינת תמונה: $e')),
        );
        Navigator.pop(context);
      }
    }
  }

  void _triggerPreviewUpdate() {
    if (_isProcessingPreview) {
      _needsProcessAgain = true;
      return;
    }
    _isProcessingPreview = true;
    _updatePreview().then((_) {
      _isProcessingPreview = false;
      if (_needsProcessAgain) {
        _needsProcessAgain = false;
        _triggerPreviewUpdate();
      }
    });
  }

  Future<void> _updatePreview() async {
    if (_previewRawPixels == null || _previewImage == null) return;

    final int width = _previewImage!.width;
    final int height = _previewImage!.height;

    final int left = (cropLeft * width).round().clamp(0, width - 1);
    final int top = (cropTop * height).round().clamp(0, height - 1);
    final int right = (cropRight * width).round().clamp(0, width - 1);
    final int bottom = (cropBottom * height).round().clamp(0, height - 1);

    final int croppedWidth = right - left + 1;
    final int croppedHeight = bottom - top + 1;

    if (croppedWidth <= 0 || croppedHeight <= 0) return;

    final Uint8List destPixels = Uint8List(croppedWidth * croppedHeight * 4);

    for (int y = 0; y < croppedHeight; y++) {
      for (int x = 0; x < croppedWidth; x++) {
        final int srcOffset = ((y + top) * width + (x + left)) * 4;
        final int destOffset = (y * croppedWidth + x) * 4;

        final int r = _previewRawPixels![srcOffset];
        final int g = _previewRawPixels![srcOffset + 1];
        final int b = _previewRawPixels![srcOffset + 2];
        final int a = _previewRawPixels![srcOffset + 3];

        if (a < 10) {
          destPixels[destOffset] = 0;
          destPixels[destOffset + 1] = 0;
          destPixels[destOffset + 2] = 0;
          destPixels[destOffset + 3] = 0;
          continue;
        }

        final double brightness = (r + g + b) / 3.0;

        if (brightness > _thresholdValue) {
          destPixels[destOffset] = 0;
          destPixels[destOffset + 1] = 0;
          destPixels[destOffset + 2] = 0;
          destPixels[destOffset + 3] = 0;
        } else {
          final double fadeRange = 20.0;
          double alphaPercent = 1.0;
          if (_thresholdValue - brightness < fadeRange) {
            alphaPercent = (_thresholdValue - brightness) / fadeRange;
          }
          final int alpha = (alphaPercent * 255).round().clamp(0, 255);

          if (_inkColor == 'black') {
            destPixels[destOffset] = 0;
            destPixels[destOffset + 1] = 0;
            destPixels[destOffset + 2] = 0;
            destPixels[destOffset + 3] = alpha;
          } else if (_inkColor == 'blue') {
            destPixels[destOffset] = 16;
            destPixels[destOffset + 1] = 37;
            destPixels[destOffset + 2] = 122;
            destPixels[destOffset + 3] = alpha;
          } else {
            destPixels[destOffset] = r;
            destPixels[destOffset + 1] = g;
            destPixels[destOffset + 2] = b;
            destPixels[destOffset + 3] = alpha;
          }
        }
      }
    }

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      destPixels,
      croppedWidth,
      croppedHeight,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final processedImg = await completer.future;

    if (mounted) {
      setState(() {
        _processedPreviewImage = processedImg;
      });
    }
  }

  Future<Uint8List> _processFullImage() async {
    final codec = await ui.instantiateImageCodec(widget.imageBytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;

    final int width = image.width;
    final int height = image.height;

    final ByteData? bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return widget.imageBytes;

    final Uint8List pixels = bd.buffer.asUint8List();

    int left = (cropLeft * width).round().clamp(0, width - 1);
    int top = (cropTop * height).round().clamp(0, height - 1);
    int right = (cropRight * width).round().clamp(0, width - 1);
    int bottom = (cropBottom * height).round().clamp(0, height - 1);

    int croppedWidth = right - left + 1;
    int croppedHeight = bottom - top + 1;

    if (croppedWidth <= 0 || croppedHeight <= 0) return widget.imageBytes;

    final Uint8List destPixels = Uint8List(croppedWidth * croppedHeight * 4);

    for (int y = 0; y < croppedHeight; y++) {
      for (int x = 0; x < croppedWidth; x++) {
        final int srcOffset = ((y + top) * width + (x + left)) * 4;
        final int destOffset = (y * croppedWidth + x) * 4;

        final int r = pixels[srcOffset];
        final int g = pixels[srcOffset + 1];
        final int b = pixels[srcOffset + 2];
        final int a = pixels[srcOffset + 3];

        if (a < 10) {
          destPixels[destOffset] = 0;
          destPixels[destOffset + 1] = 0;
          destPixels[destOffset + 2] = 0;
          destPixels[destOffset + 3] = 0;
          continue;
        }

        final double brightness = (r + g + b) / 3.0;

        if (brightness > _thresholdValue) {
          destPixels[destOffset] = 0;
          destPixels[destOffset + 1] = 0;
          destPixels[destOffset + 2] = 0;
          destPixels[destOffset + 3] = 0;
        } else {
          final double fadeRange = 20.0;
          double alphaPercent = 1.0;
          if (_thresholdValue - brightness < fadeRange) {
            alphaPercent = (_thresholdValue - brightness) / fadeRange;
          }
          final int alpha = (alphaPercent * 255).round().clamp(0, 255);

          if (_inkColor == 'black') {
            destPixels[destOffset] = 0;
            destPixels[destOffset + 1] = 0;
            destPixels[destOffset + 2] = 0;
            destPixels[destOffset + 3] = alpha;
          } else if (_inkColor == 'blue') {
            destPixels[destOffset] = 16;
            destPixels[destOffset + 1] = 37;
            destPixels[destOffset + 2] = 122;
            destPixels[destOffset + 3] = alpha;
          } else {
            destPixels[destOffset] = r;
            destPixels[destOffset + 1] = g;
            destPixels[destOffset + 2] = b;
            destPixels[destOffset + 3] = alpha;
          }
        }
      }
    }

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      destPixels,
      croppedWidth,
      croppedHeight,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final croppedImage = await completer.future;

    final ByteData? pngData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);
    if (pngData == null) return widget.imageBytes;
    return pngData.buffer.asUint8List();
  }

  void _onSave() async {
    setState(() {
      _isSaving = true;
    });
    try {
      final processedBytes = await _processFullImage();
      if (mounted) {
        Navigator.pop(context, processedBytes);
      }
    } catch (e) {
      debugPrint('Error saving processed image: $e');
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('שגיאה בשמירת תמונה: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('עריכה וניקוי רקע חתימה'),
        centerTitle: true,
        actions: [
          if (!_isLoading && !_isSaving)
            IconButton(
              icon: const Icon(Icons.check, color: Colors.green, size: 28),
              onPressed: _onSave,
              tooltip: 'אשר ושמור',
            ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                children: [
                  Column(
                    children: [
                      // Top: Image Crop Editor
                      Expanded(
                        flex: 4,
                        child: Container(
                          color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                          width: double.infinity,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final double viewW = constraints.maxWidth;
                              final double viewH = constraints.maxHeight;
                              final double imgW = _previewImage!.width.toDouble();
                              final double imgH = _previewImage!.height.toDouble();

                              final double scale = min(viewW / imgW, viewH / imgH);
                              final double renderedW = imgW * scale;
                              final double renderedH = imgH * scale;

                              final double leftMargin = (viewW - renderedW) / 2;
                              final double topMargin = (viewH - renderedH) / 2;

                              final double screenLeft = leftMargin + cropLeft * renderedW;
                              final double screenTop = topMargin + cropTop * renderedH;
                              final double screenRight = leftMargin + cropRight * renderedW;
                              final double screenBottom = topMargin + cropBottom * renderedH;

                              return GestureDetector(
                                onPanStart: (details) {
                                  final localPos = details.localPosition;
                                  final d0 = (localPos - Offset(screenLeft, screenTop)).distance;
                                  final d1 = (localPos - Offset(screenRight, screenTop)).distance;
                                  final d2 = (localPos - Offset(screenLeft, screenBottom)).distance;
                                  final d3 = (localPos - Offset(screenRight, screenBottom)).distance;

                                  double minDist = 30.0;
                                  int selected = -1;
                                  if (d0 < minDist) { minDist = d0; selected = 0; }
                                  if (d1 < minDist) { minDist = d1; selected = 1; }
                                  if (d2 < minDist) { minDist = d2; selected = 2; }
                                  if (d3 < minDist) { minDist = d3; selected = 3; }

                                  _activeCorner = selected;
                                  _isPanningBox = false;

                                  if (_activeCorner == -1) {
                                    // Check if the touch is inside the crop rect
                                    double normX = (localPos.dx - leftMargin) / renderedW;
                                    double normY = (localPos.dy - topMargin) / renderedH;
                                    if (normX > cropLeft && normX < cropRight && normY > cropTop && normY < cropBottom) {
                                      _isPanningBox = true;
                                      _panStartNormalizedOffset = Offset(normX - cropLeft, normY - cropTop);
                                    }
                                  }
                                },
                                onPanUpdate: (details) {
                                  final localPos = details.localPosition;
                                  if (_activeCorner != -1) {
                                    double normX = (localPos.dx - leftMargin) / renderedW;
                                    double normY = (localPos.dy - topMargin) / renderedH;
                                    normX = normX.clamp(0.0, 1.0);
                                    normY = normY.clamp(0.0, 1.0);

                                    setState(() {
                                      if (_activeCorner == 0) {
                                        cropLeft = min(normX, cropRight - 0.1);
                                        cropTop = min(normY, cropBottom - 0.1);
                                      } else if (_activeCorner == 1) {
                                        cropRight = max(normX, cropLeft + 0.1);
                                        cropTop = min(normY, cropBottom - 0.1);
                                      } else if (_activeCorner == 2) {
                                        cropLeft = min(normX, cropRight - 0.1);
                                        cropBottom = max(normY, cropTop + 0.1);
                                      } else if (_activeCorner == 3) {
                                        cropRight = max(normX, cropLeft + 0.1);
                                        cropBottom = max(normY, cropTop + 0.1);
                                      }
                                    });
                                    _triggerPreviewUpdate();
                                  } else if (_isPanningBox) {
                                    double normX = (localPos.dx - leftMargin) / renderedW;
                                    double normY = (localPos.dy - topMargin) / renderedH;

                                    double width = cropRight - cropLeft;
                                    double height = cropBottom - cropTop;

                                    double newLeft = (normX - _panStartNormalizedOffset.dx).clamp(0.0, 1.0 - width);
                                    double newTop = (normY - _panStartNormalizedOffset.dy).clamp(0.0, 1.0 - height);

                                    setState(() {
                                      cropLeft = newLeft;
                                      cropTop = newTop;
                                      cropRight = newLeft + width;
                                      cropBottom = newTop + height;
                                    });
                                    _triggerPreviewUpdate();
                                  }
                                },
                                child: Stack(
                                  children: [
                                    Center(
                                      child: RawImage(
                                        image: _previewImage,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: CustomPaint(
                                        painter: CropOverlayPainter(
                                          cropLeft: cropLeft,
                                          cropTop: cropTop,
                                          cropRight: cropRight,
                                          cropBottom: cropBottom,
                                          leftMargin: leftMargin,
                                          topMargin: topMargin,
                                          renderedW: renderedW,
                                          renderedH: renderedH,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      // Bottom: Controls & Preview
                      Expanded(
                        flex: 3,
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          color: Theme.of(context).colorScheme.surface,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. Ink color picker
                              const Text(
                                'בחר צבע דיו:',
                                style: TextStyle(fontWeight: FontWeight.bold),
                                textDirection: TextDirection.rtl,
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  _inkColorButton('מקורי', 'original'),
                                  const SizedBox(width: 8),
                                  _inkColorButton('שחור', 'black'),
                                  const SizedBox(width: 8),
                                  _inkColorButton('כחול', 'blue'),
                                ],
                              ),
                              const SizedBox(height: 12),
                              // 2. Sensitivity Slider
                              const Text(
                                'רגישות ניקוי רקע:',
                                style: TextStyle(fontWeight: FontWeight.bold),
                                textDirection: TextDirection.rtl,
                              ),
                              Slider(
                                value: _thresholdValue,
                                min: 50.0,
                                max: 250.0,
                                onChanged: (val) {
                                  setState(() {
                                    _thresholdValue = val;
                                  });
                                  _triggerPreviewUpdate();
                                },
                              ),
                              const SizedBox(height: 8),
                              // 3. Live Preview
                              const Text(
                                'תצוגה מקדימה (שקוף):',
                                style: TextStyle(fontWeight: FontWeight.bold),
                                textDirection: TextDirection.rtl,
                              ),
                              const SizedBox(height: 6),
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CustomPaint(
                                    painter: CheckerboardPainter(),
                                    child: Container(
                                      width: double.infinity,
                                      alignment: Alignment.center,
                                      child: _processedPreviewImage != null
                                          ? RawImage(
                                              image: _processedPreviewImage,
                                              fit: BoxFit.contain,
                                            )
                                          : const CircularProgressIndicator(),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isSaving)
                    Container(
                      color: Colors.black54,
                      child: const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text(
                              'שומר ומנקה חתימה...',
                              style: TextStyle(color: Colors.white, fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _inkColorButton(String text, String value) {
    final isSelected = _inkColor == value;
    return Expanded(
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: isSelected ? Theme.of(context).primaryColor : Colors.grey[200],
          foregroundColor: isSelected ? Colors.white : Colors.black87,
          elevation: isSelected ? 3 : 0,
        ),
        onPressed: () {
          setState(() {
            _inkColor = value;
          });
          _triggerPreviewUpdate();
        },
        child: Text(text),
      ),
    );
  }
}

class CropOverlayPainter extends CustomPainter {
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final double leftMargin;
  final double topMargin;
  final double renderedW;
  final double renderedH;

  CropOverlayPainter({
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
    required this.leftMargin,
    required this.topMargin,
    required this.renderedW,
    required this.renderedH,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double screenLeft = leftMargin + cropLeft * renderedW;
    final double screenTop = topMargin + cropTop * renderedH;
    final double screenRight = leftMargin + cropRight * renderedW;
    final double screenBottom = topMargin + cropBottom * renderedH;

    final Paint dimPaint = Paint()..color = Colors.black54;

    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, screenTop), dimPaint);
    canvas.drawRect(Rect.fromLTRB(0, screenBottom, size.width, size.height), dimPaint);
    canvas.drawRect(Rect.fromLTRB(0, screenTop, screenLeft, screenBottom), dimPaint);
    canvas.drawRect(Rect.fromLTRB(screenRight, screenTop, size.width, screenBottom), dimPaint);

    final Paint borderPaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(Rect.fromLTRB(screenLeft, screenTop, screenRight, screenBottom), borderPaint);

    final Paint cornerPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final Paint cornerOutlinePaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final double radius = 8.0;
    final List<Offset> corners = [
      Offset(screenLeft, screenTop),
      Offset(screenRight, screenTop),
      Offset(screenLeft, screenBottom),
      Offset(screenRight, screenBottom),
    ];

    for (var corner in corners) {
      canvas.drawCircle(corner, radius, cornerPaint);
      canvas.drawCircle(corner, radius, cornerOutlinePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CropOverlayPainter oldDelegate) {
    return oldDelegate.cropLeft != cropLeft ||
        oldDelegate.cropTop != cropTop ||
        oldDelegate.cropRight != cropRight ||
        oldDelegate.cropBottom != cropBottom ||
        oldDelegate.leftMargin != leftMargin ||
        oldDelegate.topMargin != topMargin ||
        oldDelegate.renderedW != renderedW ||
        oldDelegate.renderedH != renderedH;
  }
}

class CheckerboardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint1 = Paint()..color = const Color(0xFFE0E0E0);
    final paint2 = Paint()..color = const Color(0xFFF5F5F5);
    const double squareSize = 10.0;

    for (double y = 0; y < size.height; y += squareSize) {
      for (double x = 0; x < size.width; x += squareSize) {
        final paint = ((x / squareSize).floor() + (y / squareSize).floor()) % 2 == 0 ? paint1 : paint2;
        canvas.drawRect(Rect.fromLTWH(x, y, squareSize, squareSize), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key});

  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  List<File> _archivedFiles = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadArchiveFiles();
  }

  Future<void> _loadArchiveFiles() async {
    setState(() => _isLoading = true);
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      if (await archiveDir.exists()) {
        final list = archiveDir.listSync();
        final List<File> files = [];
        for (var item in list) {
          if (item is File && item.path.endsWith('.pdf')) {
            files.add(item);
          }
        }
        files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
        setState(() {
          _archivedFiles = files;
        });
      }
    } catch (e) {
      debugPrint('Error loading archive: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _deleteFile(File file) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: appLanguage.value == 'he' ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(getStr('delete_confirm_title')),
          content: Text(getStr('delete_confirm_desc')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(getStr('cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(getStr('delete')),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      try {
        if (await file.exists()) {
          await file.delete();
        }
        _loadArchiveFiles();
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('שגיאה במחיקה: $e')),
        );
      }
    }
  }

  // Extracted formatSize, formatDateTime and getDisplayName to global functions

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('archive_title')),
          centerTitle: true,
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _archivedFiles.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.archive_outlined, size: 80, color: Colors.grey[400]),
                        const SizedBox(height: 16),
                        Text(
                          getStr('no_archived_files'),
                          style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _archivedFiles.length,
                    itemBuilder: (context, index) {
                      final file = _archivedFiles[index];
                      final name = getPdfDisplayName(file);
                      final sizeStr = formatFileSize(file.lengthSync());
                      final dateStr = formatDateTime(file.lastModifiedSync());

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFEEF2F6)),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          leading: PdfThumbnailWidget(pdfFile: file),
                          title: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              children: [
                                Text('${getStr('file_size')} $sizeStr'),
                                const SizedBox(width: 16),
                                Text('${getStr('file_date')} $dateStr'),
                              ],
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(Icons.share, color: Theme.of(context).colorScheme.primary),
                                onPressed: () {
                                  Share.shareXFiles([XFile(file.path)]);
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete, color: Colors.red),
                                onPressed: () => _deleteFile(file),
                              ),
                            ],
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => PdfReaderScreen(file: file, displayName: name),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

class PdfReaderScreen extends StatelessWidget {
  final File file;
  final String displayName;

  const PdfReaderScreen({super.key, required this.file, required this.displayName});

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(displayName),
          actions: [
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () {
                Share.shareXFiles([XFile(file.path)]);
              },
            ),
          ],
        ),
        body: Directionality(
          textDirection: TextDirection.ltr,
          child: SfPdfViewer.file(
            file,
            canShowScrollHead: false,
            scrollDirection: PdfScrollDirection.vertical,
            enableTextSelection: false,
            enableDocumentLinkAnnotation: false,
          ),
        ),
      ),
    );
  }
}

class PdfThumbnailWidget extends StatefulWidget {
  final File pdfFile;
  final double width;
  final double height;

  const PdfThumbnailWidget({
    super.key,
    required this.pdfFile,
    this.width = 45,
    this.height = 60,
  });

  @override
  State<PdfThumbnailWidget> createState() => _PdfThumbnailWidgetState();
}

class _PdfThumbnailWidgetState extends State<PdfThumbnailWidget> {
  String? _thumbnailPath;
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _generateThumbnail();
  }

  @override
  void didUpdateWidget(covariant PdfThumbnailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pdfFile.path != widget.pdfFile.path) {
      _generateThumbnail();
    }
  }

  Future<void> _generateThumbnail() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final cacheDir = await getTemporaryDirectory();
      final String fileName = widget.pdfFile.path.split('/').last.split('\\').last;
      
      // Checking modification time if file exists to prevent caching stale thumbnails
      int mtime = 0;
      if (await widget.pdfFile.exists()) {
        mtime = widget.pdfFile.lastModifiedSync().millisecondsSinceEpoch;
      }
      
      final String thumbPath = '${cacheDir.path}/thumb_${fileName}_$mtime.png';
      final thumbFile = File(thumbPath);

      if (await thumbFile.exists()) {
        if (mounted) {
          setState(() {
            _thumbnailPath = thumbPath;
            _isLoading = false;
          });
        }
        return;
      }

      // Clean old thumbnails of same file
      try {
        final list = cacheDir.listSync();
        for (var item in list) {
          if (item is File && item.path.contains('thumb_$fileName')) {
            await item.delete();
          }
        }
      } catch (e) {
        debugPrint('Error cleaning old thumbnails: $e');
      }

      if (await widget.pdfFile.exists()) {
        final pdfxDoc = await pdfx.PdfDocument.openFile(widget.pdfFile.path);
        if (pdfxDoc.pagesCount > 0) {
          final page = await pdfxDoc.getPage(1);
          final pageImage = await page.render(
            width: page.width * 1.5,
            height: page.height * 1.5,
            format: pdfx.PdfPageImageFormat.png,
          );
          if (pageImage != null && pageImage.bytes != null) {
            await thumbFile.writeAsBytes(pageImage.bytes);
            if (mounted) {
              setState(() {
                _thumbnailPath = thumbPath;
                _isLoading = false;
              });
            }
          } else {
            _hasError = true;
          }
          await page.close();
        } else {
          _hasError = true;
        }
        await pdfxDoc.close();
      } else {
        _hasError = true;
      }
    } catch (e) {
      debugPrint('Error generating thumbnail: $e');
      if (mounted) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: Colors.grey[200],
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Center(
          child: SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
        ),
      );
    }

    if (_hasError || _thumbnailPath == null) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFE2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.grey[300]!),
        ),
        child: const Icon(Icons.picture_as_pdf, color: Colors.red, size: 20),
      );
    }

    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 3,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(
          File(_thumbnailPath!),
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}

class DrawingPainter extends CustomPainter {
  final List<DrawPoint> points;
  final Offset pageStart;
  final double pageWidth;
  final double pageHeight;
  final Color color;
  final double strokeWidth;
  final bool isEraser;
  final bool eraserIsSquare;
  final bool isAxisLocked;
  final double? lockedY;

  DrawingPainter({
    required this.points,
    required this.pageStart,
    required this.pageWidth,
    required this.pageHeight,
    required this.color,
    required this.strokeWidth,
    required this.isEraser,
    required this.eraserIsSquare,
    required this.isAxisLocked,
    this.lockedY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty && (!isAxisLocked || lockedY == null)) return;

    final paint = Paint()
      ..color = isEraser ? Colors.white : color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    if (isEraser && eraserIsSquare) {
      paint.strokeCap = StrokeCap.square;
      paint.strokeJoin = StrokeJoin.miter;
    } else {
      paint.strokeCap = StrokeCap.round;
      paint.strokeJoin = StrokeJoin.round;
    }

    // 1. Draw points
    Path? path;
    for (int i = 0; i < points.length; i++) {
      final pt = points[i];
      final double px = pageStart.dx + pt.offset.dx * pageWidth;
      final double py = pageStart.dy + pt.offset.dy * pageHeight;

      if (pt.isNewSegment || path == null) {
        if (path != null) {
          canvas.drawPath(path, paint);
        }
        path = Path()..moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    if (path != null) {
      canvas.drawPath(path, paint);
    }

    // 2. Draw horizontal lock line (dashed) if active
    if (isAxisLocked && lockedY != null) {
      final dashedPaint = Paint()
        ..color = const Color(0xFF6366F1) // Indigo accent
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      final double startX = pageStart.dx.clamp(0.0, size.width);
      final double endX = (pageStart.dx + pageWidth).clamp(0.0, size.width);
      final double y = lockedY!;

      const double dashWidth = 5.0;
      const double dashSpace = 5.0;
      double currentX = startX;

      while (currentX < endX) {
        canvas.drawLine(
          Offset(currentX, y),
          Offset((currentX + dashWidth).clamp(startX, endX), y),
          dashedPaint,
        );
        currentX += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant DrawingPainter oldDelegate) {
    return true;
  }
}

Widget _buildStampIcon({bool isActive = true, double size = 24, Color? color}) {
  return SizedBox(
    width: size,
    height: size,
    child: CustomPaint(
      painter: StampPainter(
        color: color ?? (isActive ? Colors.white : Colors.white70),
      ),
    ),
  );
}

class StampPainter extends CustomPainter {
  final Color color;

  StampPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final double w = size.width;
    final double h = size.height;

    // 1. Draw the top circular handle
    final double handleRadius = w * 0.16;
    canvas.drawCircle(Offset(w / 2, h * 0.22), handleRadius, paint);

    // 2. Draw the stem/neck and base plate
    final path = Path()
      ..moveTo(w * 0.44, h * 0.38)
      ..lineTo(w * 0.44, h * 0.58)
      ..lineTo(w * 0.18, h * 0.58)
      ..lineTo(w * 0.18, h * 0.72)
      ..lineTo(w * 0.82, h * 0.72)
      ..lineTo(w * 0.82, h * 0.58)
      ..lineTo(w * 0.56, h * 0.58)
      ..lineTo(w * 0.56, h * 0.38);
    canvas.drawPath(path, paint);

    // 3. Draw the stamped dotted box at the bottom
    final printPaint = Paint()
      ..color = color.withOpacity(0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final double rectLeft = w * 0.24;
    final double rectRight = w * 0.76;
    final double rectTop = h * 0.82;
    final double rectBottom = h * 0.96;

    _drawDashedLine(canvas, Offset(rectLeft, rectTop), Offset(rectRight, rectTop), printPaint);
    _drawDashedLine(canvas, Offset(rectRight, rectTop), Offset(rectRight, rectBottom), printPaint);
    _drawDashedLine(canvas, Offset(rectRight, rectBottom), Offset(rectLeft, rectBottom), printPaint);
    _drawDashedLine(canvas, Offset(rectLeft, rectBottom), Offset(rectLeft, rectTop), printPaint);

    // Draw a tiny checkmark inside the stamp print
    final checkPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    
    final checkPath = Path()
      ..moveTo(w * 0.42, h * 0.88)
      ..lineTo(w * 0.48, h * 0.93)
      ..lineTo(w * 0.58, h * 0.85);
    canvas.drawPath(checkPath, checkPaint);
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const double dashWidth = 2.0;
    const double dashSpace = 2.0;
    final double distance = (p2 - p1).distance;
    final Offset direction = (p2 - p1) / distance;
    double currentDistance = 0.0;
    while (currentDistance < distance) {
      canvas.drawLine(
        p1 + direction * currentDistance,
        p1 + direction * min(currentDistance + dashWidth, distance),
        paint,
      );
      currentDistance += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
