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
import 'signature_cleaner.dart';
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
import 'default_signature_helper.dart';
import 'incoming_document_context.dart';
import 'pdf_editor_helpers.dart';
import 'app_theme.dart';
import 'ui_components.dart';

const String kAppVersion = '1.9.3';

final ValueNotifier<String> appLanguage = ValueNotifier('he');
final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.light);
final ValueNotifier<int> signaturesRevision = ValueNotifier<int>(0);
final ValueNotifier<String?> defaultSignatureName = ValueNotifier<String?>(null);
final ValueNotifier<int> archiveRevision = ValueNotifier<int>(0);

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

  static Future<String?> getDefaultSignatureName() async {
    final settings = await readSettings();
    final raw = settings['default_signature_filename'];
    if (raw is String && raw.isNotEmpty) return raw;
    return null;
  }

  static Future<void> setDefaultSignatureName(String? fileName) async {
    final normalized = (fileName == null || fileName.isEmpty) ? null : fileName;
    defaultSignatureName.value = normalized;
    try {
      final file = await _settingsFile;
      final settings = await readSettings();
      if (normalized == null) {
        settings.remove('default_signature_filename');
      } else {
        settings['default_signature_filename'] = normalized;
      }
      await file.writeAsString(json.encode(settings));
    } catch (e) {
      debugPrint('Error writing default signature setting: $e');
    }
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
    // Decision 7A: Dark mode is free for all users.
    appThemeMode.value = theme == 'dark' ? ThemeMode.dark : ThemeMode.light;
    defaultSignatureName.value = await AppSettings.getDefaultSignatureName();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([appLanguage, appThemeMode]),
      builder: (context, child) {
        final lang = appLanguage.value;
        final currentThemeMode = appThemeMode.value;

        return MaterialApp(
          title: lang == 'he' ? 'פשוט לחתום' : 'FreeSign PDF',
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: appSupportedLanguages.keys.map((code) => Locale(code)).toList(),
          themeMode: currentThemeMode,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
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
    image.dispose();
    if (bd == null) return originalBytes;

    final Uint8List pixels = bd.buffer.asUint8List();

    final CleanedRgbaResult result = await compute(cleanSignatureRgbaIsolate, {
      'fullRgba': pixels,
      'fullWidth': width,
      'fullHeight': height,
      'cropLeft': 0,
      'cropTop': 0,
      'cropRight': width - 1,
      'cropBottom': height - 1,
      'fineTune': 0.0,
      'inkColorIndex': SignatureInkColor.original.index,
      'autoTrim': true,
      'bgGridMaxDim': 200,
    });

    if (result.width <= 0 || result.height <= 0) return originalBytes;

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      result.pixels,
      result.width,
      result.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final croppedImage = await completer.future;

    try {
      final ByteData? pngData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);
      if (pngData == null) return originalBytes;
      return pngData.buffer.asUint8List();
    } finally {
      croppedImage.dispose();
    }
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
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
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
    signaturesRevision.value++;
    return file;
  }

  static Future<void> deleteSignature(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        if (defaultSignatureName.value == signatureBasename(path)) {
          await AppSettings.setDefaultSignatureName(null);
        }
        signaturesRevision.value++;
      }
    } catch (e) {
      debugPrint('Error deleting signature: $e');
    }
  }
}

String getSignatureLabel(File file, String locale) {
  final name = file.path.split('/').last.split('\\').last;
  final withoutExt = name.replaceFirst(RegExp(r'\.(png|jpe?g)$', caseSensitive: false), '');
  final parts = withoutExt.split('_');
  if (parts.length >= 3) {
    try {
      final labelPart = parts.sublist(2).join('_');
      final decoded = Uri.decodeComponent(labelPart);
      if (decoded.isNotEmpty) return decoded;
    } catch (_) {
      // ignore
    }
  }
  return locale == 'he' ? 'חתימה/חותמת' : 'Signature/Stamp';
}

const double kAxisLockMoveCancelThreshold = 12.0;

bool shouldCancelAxisLockTimer(Offset start, Offset current) {
  return (current - start).distance > kAxisLockMoveCancelThreshold;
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

@visibleForTesting
class DocumentRenameDialog extends StatefulWidget {
  final String locale;
  final String initialName;
  final String title;
  final String hint;
  final String emptyError;
  final String cancelLabel;
  final String saveLabel;

  const DocumentRenameDialog({
    super.key,
    required this.locale,
    required this.initialName,
    required this.title,
    required this.hint,
    required this.emptyError,
    required this.cancelLabel,
    required this.saveLabel,
  });

  @override
  State<DocumentRenameDialog> createState() => _DocumentRenameDialogState();
}

class _DocumentRenameDialogState extends State<DocumentRenameDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final initialBase = sanitizeDocumentBaseName(widget.initialName);
    _controller = TextEditingController(text: initialBase);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: initialBase.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final cleaned = sanitizeDocumentBaseName(_controller.text);
    if (cleaned.isEmpty) {
      setState(() => _errorText = widget.emptyError);
      return;
    }
    Navigator.pop(context, cleaned);
  }

  @override
  Widget build(BuildContext context) {
    final bool isCompactHeight = MediaQuery.of(context).size.height < 480;
    return Directionality(
      textDirection: isRtl(widget.locale) ? TextDirection.rtl : TextDirection.ltr,
      child: AlertDialog(
        scrollable: true,
        insetPadding: isCompactHeight
            ? const EdgeInsets.symmetric(horizontal: 24, vertical: 12)
            : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        titlePadding: isCompactHeight
            ? const EdgeInsets.fromLTRB(20, 16, 20, 8)
            : null,
        contentPadding: isCompactHeight
            ? const EdgeInsets.fromLTRB(20, 8, 20, 12)
            : null,
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_errorText != null) setState(() => _errorText = null);
          },
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: widget.hint,
            suffixText: '.pdf',
            errorText: _errorText,
            border: const OutlineInputBorder(),
            isDense: isCompactHeight,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(widget.cancelLabel),
          ),
          FilledButton(
            onPressed: _submit,
            child: Text(widget.saveLabel),
          ),
        ],
      ),
    );
  }
}

Future<String?> showRenameDocumentDialog(
  BuildContext context, {
  required String currentName,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => DocumentRenameDialog(
      locale: appLanguage.value,
      initialName: currentName,
      title: getStr('rename_document_title'),
      hint: getStr('rename_document_hint'),
      emptyError: getStr('rename_document_empty_error'),
      cancelLabel: getStr('cancel'),
      saveLabel: getStr('save'),
    ),
  );
}

@visibleForTesting
class SignatureLabelDialog extends StatefulWidget {
  final String locale;
  final String title;
  final String hint;
  final String cancelLabel;
  final String saveLabel;

  const SignatureLabelDialog({
    super.key,
    required this.locale,
    required this.title,
    required this.hint,
    required this.cancelLabel,
    required this.saveLabel,
  });

  @override
  State<SignatureLabelDialog> createState() => _SignatureLabelDialogState();
}

class _SignatureLabelDialogState extends State<SignatureLabelDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final bool isCompactHeight = MediaQuery.of(context).size.height < 480;
    return Directionality(
      textDirection: isRtl(widget.locale) ? TextDirection.rtl : TextDirection.ltr,
      child: AlertDialog(
        scrollable: true,
        insetPadding: isCompactHeight
            ? const EdgeInsets.symmetric(horizontal: 24, vertical: 12)
            : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        titlePadding: isCompactHeight
            ? const EdgeInsets.fromLTRB(20, 16, 20, 8)
            : null,
        contentPadding: isCompactHeight
            ? const EdgeInsets.fromLTRB(20, 8, 20, 12)
            : null,
        actionsPadding: isCompactHeight
            ? const EdgeInsets.fromLTRB(16, 0, 16, 10)
            : null,
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLines: 1,
          maxLength: 40,
          textAlignVertical: TextAlignVertical.center,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: widget.hint,
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(widget.cancelLabel),
          ),
          TextButton(
            onPressed: _submit,
            child: Text(widget.saveLabel),
          ),
        ],
      ),
    );
  }
}

Future<String?> _promptSignatureLabel(BuildContext context, String locale) async {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => SignatureLabelDialog(
      locale: locale,
      title: getStr('stamp_label_prompt_title'),
      hint: getStr('stamp_label_prompt_hint'),
      cancelLabel: getStr('cancel'),
      saveLabel: getStr('save'),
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

class _ArchiveEntry {
  final File file;
  final String displayName;
  final String dateStr;
  final String sizeStr;
  final DateTime lastModified;

  const _ArchiveEntry({
    required this.file,
    required this.displayName,
    required this.dateStr,
    required this.sizeStr,
    required this.lastModified,
  });
}

Future<List<_ArchiveEntry>> _loadArchiveEntries() async {
  try {
    final docDir = await getApplicationDocumentsDirectory();
    final archiveDir = Directory('${docDir.path}/archive');
    if (!await archiveDir.exists()) return [];
    final list = archiveDir.listSync();
    final List<_ArchiveEntry> entries = [];
    for (final item in list) {
      if (item is File && item.path.endsWith('.pdf')) {
        try {
          final stat = item.statSync();
          if (stat.type != FileSystemEntityType.file) continue;
          entries.add(
            _ArchiveEntry(
              file: item,
              displayName: getPdfDisplayName(item),
              dateStr: formatDateTime(stat.modified),
              sizeStr: formatFileSize(stat.size),
              lastModified: stat.modified,
            ),
          );
        } catch (e) {
          debugPrint('Skipping inaccessible archive file ${item.path}: $e');
        }
      }
    }
    entries.sort((a, b) => b.lastModified.compareTo(a.lastModified));
    return entries;
  } catch (e) {
    debugPrint('Error loading archive entries: $e');
    return [];
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  static const MethodChannel _intentChannel = MethodChannel('com.freesignpdf.app/intent');
  final GlobalKey _tabsContentKey = GlobalKey();
  bool _isLoading = false;
  bool _isLoadingRecent = true;
  int _currentTab = 0;
  List<_ArchiveEntry> _recentFiles = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    archiveRevision.addListener(_onArchiveChanged);
    _intentChannel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingIntent' && call.arguments is Map) {
        await _processIntentData(call.arguments as Map);
      }
    });
    _handleIncomingIntent();
    _loadRecentFiles();
  }

  void _onArchiveChanged() {
    if (mounted) _loadRecentFiles();
  }

  Future<void> _loadRecentFiles() async {
    final entries = await _loadArchiveEntries();
    if (!mounted) return;
    setState(() {
      _recentFiles = entries;
      _isLoadingRecent = false;
    });
  }

  @override
  void dispose() {
    archiveRevision.removeListener(_onArchiveChanged);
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
          if (uri.scheme.toLowerCase() == 'freesign' && uri.host.toLowerCase() == 'action') {
            final target = (uri.queryParameters['target'] ?? '').trim().toLowerCase();
            if (mounted) {
              if (target == 'pick') {
                await _pickPdfFile();
              } else if (target == 'scan') {
                await _scanNewDocument();
              } else if (target == 'signatures') {
                setState(() => _currentTab = 2);
              }
            }
            return;
          }
          final request = AssistantSignRequest.fromUri(uri);
          if (request != null && mounted) {
            await _handleAssistantDeepLink(request);
          }
        }
      } else if (intentData['sharedPdfPaths'] != null) {
        setState(() => _isLoading = true);
        final List<dynamic> pdfPaths = intentData['sharedPdfPaths'];
        final List<Uint8List> pdfBytesList = [];
        for (final path in pdfPaths) {
          final file = File(path.toString());
          if (await file.exists()) {
            pdfBytesList.add(await file.readAsBytes());
          }
        }
        if (pdfBytesList.isNotEmpty && mounted) {
          final mergedBytes = pdfBytesList.length == 1
              ? pdfBytesList.first
              : await PdfToolsService.mergePdfs(pdfBytesList);
          final firstRawName = (intentData['sharedPdfNames'] is List && (intentData['sharedPdfNames'] as List).isNotEmpty)
              ? (intentData['sharedPdfNames'] as List).first.toString()
              : 'merged_${DateTime.now().millisecondsSinceEpoch}.pdf';
          final docName = pdfBytesList.length == 1
              ? firstRawName
              : 'merged_${DateTime.now().millisecondsSinceEpoch}.pdf';
          final incomingCtx = IncomingDocumentContext.fromIntentMap(
            intentData,
            isOriginalPdf: pdfBytesList.length == 1,
          );
          if (pdfBytesList.length > 1 && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  getStr('merged_shared_pdfs').replaceAll('{count}', '${pdfBytesList.length}'),
                ),
              ),
            );
          }
          _openEditor(mergedBytes, docName, incomingContext: incomingCtx);
        }
      } else if (intentData['filePath'] != null) {
        final String path = intentData['filePath'];
        final String name = intentData['fileName'] ?? 'document.pdf';
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          final isPdf = name.toLowerCase().endsWith('.pdf');
          final incomingCtx = IncomingDocumentContext.fromIntentMap(
            intentData,
            isOriginalPdf: isPdf,
          );
          await _processAndOpenDocument(
            bytes,
            name,
            filePath: path,
            incomingContext: incomingCtx,
          );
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
          final incomingCtx = IncomingDocumentContext.fromIntentMap(
            intentData,
            isOriginalPdf: false,
          );
          final result = await Navigator.push<PageEditorResult>(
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
            _openEditor(
              result.pdfBytes,
              docName,
              incomingContext: incomingCtx,
              initialPageScanMetadata: result.pageScanMetadata,
              openedFromScanOrImage: true,
            );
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
    IncomingDocumentContext? incomingContext,
  }) async {
    final lowerName = name.toLowerCase();
    final isImage = lowerName.endsWith('.jpg') ||
        lowerName.endsWith('.jpeg') ||
        lowerName.endsWith('.png') ||
        lowerName.endsWith('.webp');
    if (isImage) {
      if (!mounted) return;
      final result = await Navigator.push<PageEditorResult>(
        context,
        MaterialPageRoute(
          builder: (context) => PageEditorScreen(
            pdfBytes: Uint8List(0),
            isPro: IapService.instance.isPro.value,
            initialSharedImages: [bytes],
          ),
        ),
      );
      if (result != null && mounted) {
        final dotIdx = name.lastIndexOf('.');
        final baseName = dotIdx != -1 ? name.substring(0, dotIdx) : name;
        _openEditor(
          result.pdfBytes,
          '$baseName.pdf',
          assistantRequest: assistantRequest,
          incomingContext: incomingContext,
          initialPageScanMetadata: result.pageScanMetadata,
          openedFromScanOrImage: true,
        );
      }
      return;
    }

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
          _openEditor(
            pdfBytes,
            cleanPdfName,
            filePath: filePath,
            assistantRequest: assistantRequest,
            incomingContext: incomingContext,
          );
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

    _openEditor(
      bytes,
      name,
      filePath: filePath,
      assistantRequest: assistantRequest,
      incomingContext: incomingContext,
    );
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
          'jpg',
          'jpeg',
          'png',
          'webp',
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
        _openEditor(pdfBytes, docName, openedFromScanOrImage: true);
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

  Widget _buildHomeTab(BuildContext context) {
    final c = AppColors.of(context);
    final recentSlice = _recentFiles.take(5).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.xxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Primary Hero CTA Card (Single clear focal point)
              Semantics(
                identifier: 'pick_document_cta',
                button: true,
                child: Material(
                  color: c.brandPrimary,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  child: InkWell(
                    onTap: _pickPdfFile,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: c.onBrandPrimary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(AppRadius.control),
                            ),
                            child: Icon(Icons.picture_as_pdf_rounded, color: c.onBrandPrimary, size: 26),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  getStr('pick_pdf'),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: c.onBrandPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  getStr('pick_doc_subtitle'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.onBrandPrimary.withValues(alpha: 0.8),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.arrow_forward_rounded, color: c.onBrandPrimary, size: 22),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              // Secondary Action: Camera Scan
              Semantics(
                identifier: 'scan_document_cta',
                button: true,
                child: OutlinedButton.icon(
                  onPressed: _scanNewDocument,
                  icon: const Icon(Icons.document_scanner_outlined, size: 20),
                  label: Text(getStr('scan_new_document')),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: c.surface,
                    foregroundColor: c.textPrimary,
                    side: BorderSide(color: c.border, width: 1),
                    minimumSize: const Size(double.infinity, 50),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              // Subtle local-privacy trust line
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 13, color: c.textSecondary),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      getStr('privacy_local_note'),
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxl),
              // Recent documents (above the fold, capped at 5)
              AppSectionHeader(
                title: getStr('recent_documents'),
                trailing: _recentFiles.isNotEmpty
                    ? TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (context) => const ArchiveScreen()),
                          ).then((_) => _loadRecentFiles());
                        },
                        child: Text('${getStr('all')} (${_recentFiles.length})'),
                      )
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (_isLoadingRecent) ...[
                const AppSkeletonCard(),
                const SizedBox(height: 10),
                const AppSkeletonCard(),
                const SizedBox(height: 10),
                const AppSkeletonCard(),
              ] else if (recentSlice.isEmpty)
                AppEmptyState(
                  icon: Icons.description_outlined,
                  title: getStr('no_archived_files'),
                  subtitle: getStr('recent_empty_subtitle'),
                  primaryActionLabel: getStr('pick_first_doc'),
                  primaryActionIcon: Icons.upload_file_rounded,
                  onPrimaryAction: _pickPdfFile,
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: recentSlice.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final entry = recentSlice[index];
                    return AppDocumentCard(
                      leading: PdfThumbnailWidget(pdfFile: entry.file),
                      title: entry.displayName,
                      subtitle: '\u200E${entry.dateStr}\u200E • \u200E${entry.sizeStr}\u200E',
                      trailing: Icon(Icons.chevron_right_rounded, size: 20, color: c.textSecondary),
                      onTap: () async {
                        try {
                          final bytes = await entry.file.readAsBytes();
                          if (context.mounted) {
                            _openEditor(bytes, entry.displayName, filePath: entry.file.path);
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')))),
                            );
                          }
                        }
                      },
                      onLongPress: () => Share.shareXFiles([
                        XFile(
                          entry.file.path,
                          mimeType: 'application/pdf',
                          name: entry.displayName,
                        ),
                      ], subject: entry.displayName),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPdfToolsTab(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final isHe = appLanguage.value == 'he';

    return ValueListenableBuilder<bool>(
      valueListenable: IapService.instance.isPro,
      builder: (context, isProUnlocked, _) {
        final tools = [
          AppToolTile(
            icon: Icons.compress_rounded,
            title: getStr('pdf_compressor_title'),
            subtitle: isHe ? 'הקטנת נפח ושמירה' : 'Reduce file size',
            showProBadge: !isProUnlocked,
            onTap: () {
              if (!isProUnlocked) {
                PremiumPaywall.show(context);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const PdfCompressorScreen()),
                ).then((result) {
                  if (result is Uint8List) _openEditor(result, 'compressed.pdf');
                });
              }
            },
          ),
          AppToolTile(
            icon: Icons.call_merge_rounded,
            title: getStr('merge_pdfs_title'),
            subtitle: isHe ? 'איחוד קבצים למסמך אחד' : 'Combine multiple PDFs',
            showProBadge: !isProUnlocked,
            onTap: () {
              if (!isProUnlocked) {
                PremiumPaywall.show(context);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const PdfMergeScreen()),
                ).then((result) {
                  if (result is Uint8List) _openEditor(result, 'merged.pdf');
                });
              }
            },
          ),
          AppToolTile(
            icon: Icons.photo_library_outlined,
            title: getStr('images_to_pdf_title'),
            subtitle: isHe ? 'המרה ויישור מגלריה' : 'Convert & deskew images',
            showProBadge: !isProUnlocked,
            onTap: () {
              if (!isProUnlocked) {
                PremiumPaywall.show(context);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const ImagesToPdfScreen()),
                ).then((result) {
                  if (result is PageEditorResult) {
                    _openEditor(
                      result.pdfBytes,
                      'images.pdf',
                      initialPageScanMetadata: result.pageScanMetadata,
                      openedFromScanOrImage: true,
                    );
                  } else if (result is Uint8List) {
                    _openEditor(result, 'images.pdf', openedFromScanOrImage: true);
                  }
                });
              }
            },
          ),
          AppToolTile(
            icon: Icons.verified_outlined,
            title: getStr('business_stamp_generator'),
            subtitle: isHe ? 'יצירת חותמת עסקית' : 'Create business stamp',
            showProBadge: !isProUnlocked,
            onTap: () {
              if (!isProUnlocked) {
                PremiumPaywall.show(context);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const BusinessStampGeneratorScreen()),
                );
              }
            },
          ),
          AppToolTile(
            icon: Icons.description_outlined,
            title: getStr('word_excel_to_pdf'),
            subtitle: isHe ? 'המרת וורד ואקסל ל-PDF' : 'Convert Word/Excel to PDF',
            showProBadge: !isProUnlocked,
            onTap: () {
              if (!isProUnlocked) {
                PremiumPaywall.show(context);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const OfficeToPdfScreen()),
                ).then((result) {
                  if (result is Uint8List) _openEditor(result, 'converted_document.pdf');
                });
              }
            },
          ),
        ];

        return Directionality(
          textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isTablet = constraints.maxWidth >= 600;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.xxl),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppSectionHeader(
                          title: isHe ? 'כלים מתקדמים' : 'Advanced Tools',
                          trailing: ProBadge(isPro: isProUnlocked),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (isTablet)
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: tools
                                .map((t) => SizedBox(
                                      width: (constraints.maxWidth.clamp(0, 680) - AppSpacing.xl * 2 - 12) / 2,
                                      child: t,
                                    ))
                                .toList(),
                          )
                        else
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: tools.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, i) => tools[i],
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _openEditor(
    Uint8List bytes,
    String name, {
    String? filePath,
    AssistantSignRequest? assistantRequest,
    IncomingDocumentContext? incomingContext,
    List<PageScanMetadata?>? initialPageScanMetadata,
    bool openedFromScanOrImage = false,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => EditorScreen(
          pdfBytes: bytes,
          pdfName: name,
          filePath: filePath,
          assistantRequest: assistantRequest,
          incomingContext: incomingContext,
          initialPageScanMetadata: initialPageScanMetadata,
          openedFromScanOrImage: openedFromScanOrImage,
        ),
      ),
    ).then((_) => _loadRecentFiles());
  }

  Widget _buildChangelogItem(String version, String changes, {required bool isLatest}) {
    final c = AppColors.of(context);
    final isHe = appLanguage.value == 'he';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isLatest ? c.brandPrimarySubtle : c.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(
          color: isLatest ? c.brandPrimary.withValues(alpha: 0.3) : c.border,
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
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: isLatest ? c.brandPrimary : c.textPrimary,
                ),
              ),
              if (isLatest)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.success,
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                  ),
                  child: Text(
                    isHe ? 'נוכחי' : 'Current',
                    style: TextStyle(
                      color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0B1120) : Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            changes,
            style: TextStyle(fontSize: 13, height: 1.4, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => Directionality(
        textDirection: isRtl(appLanguage.value) ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(
            getStr('about_title'),
            textAlign: TextAlign.center,
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: AppColors.of(context).brandPrimary,
                    child: _buildStampIcon(isActive: true, size: 40, color: AppColors.of(context).onBrandPrimary),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    getStr('app_title'),
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.of(context).textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${getStr('version')} $kAppVersion',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.of(context).textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    getStr('about_desc'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14.5, height: 1.5, color: AppColors.of(context).textPrimary),
                  ),
                  const Divider(height: 32, thickness: 1),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      getStr('whats_new_title'),
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.of(context).brandPrimary),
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
        final c = AppColors.of(context);
        final screenWidth = MediaQuery.of(context).size.width;
        final isTablet = screenWidth >= 600;
        final isWide = screenWidth >= 900;

        final appBarTitle = switch (_currentTab) {
          1 => getStr('pdf_tools'),
          2 => getStr('manage_signatures'),
          _ => getStr('dashboard_short_title'),
        };

        final tabsContent = IndexedStack(
          key: _tabsContentKey,
          index: _currentTab,
          children: [
            _buildHomeTab(context),
            _buildPdfToolsTab(context),
            const _SignatureManagerBody(embedded: true),
          ],
        );

        return Directionality(
          textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            drawer: Drawer(
              backgroundColor: c.surface,
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: c.brandPrimarySubtle,
                              borderRadius: BorderRadius.circular(AppRadius.control),
                              border: Border.all(color: c.border, width: 1),
                            ),
                            child: Center(
                              child: _buildStampIcon(isActive: true, size: 28, color: c.brandPrimary),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  getStr('dashboard_short_title'),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                ValueListenableBuilder<bool>(
                                  valueListenable: IapService.instance.isPro,
                                  builder: (_, isProUnlocked, _) {
                                    return Text(
                                      isProUnlocked
                                          ? 'PRO • ${getStr('version')} $kAppVersion'
                                          : '${getStr('version')} $kAppVersion',
                                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: [
                          ListTile(
                            leading: Icon(Icons.archive_outlined, color: c.brandPrimary),
                            title: Text(getStr('archive_title')),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.of(context).push(
                                MaterialPageRoute(builder: (context) => const ArchiveScreen()),
                              ).then((_) => _loadRecentFiles());
                            },
                          ),
                          ListTile(
                            leading: Icon(Icons.language_rounded, color: c.brandPrimary),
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
                                  isDark ? Icons.dark_mode_rounded : Icons.dark_mode_outlined,
                                  color: c.brandPrimary,
                                ),
                                title: Text(getStr('theme_dark')),
                                trailing: Switch(
                                  value: isDark,
                                  onChanged: (val) async {
                                    final newMode = val ? ThemeMode.dark : ThemeMode.light;
                                    appThemeMode.value = newMode;
                                    await AppSettings.setThemeMode(val ? 'dark' : 'light');
                                  },
                                ),
                              );
                            },
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: IapService.instance.isPro,
                            builder: (builderContext, isProUnlocked, child) {
                              if (isProUnlocked) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Material(
                                  color: c.proBg,
                                  borderRadius: BorderRadius.circular(AppRadius.control),
                                  child: ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(AppRadius.control),
                                      side: BorderSide(color: c.proText.withValues(alpha: 0.25)),
                                    ),
                                    leading: Icon(Icons.workspace_premium_outlined, color: c.proText),
                                    title: Text(
                                      getStr('upgrade_to_pro'),
                                      style: TextStyle(fontWeight: FontWeight.w700, color: c.proText),
                                    ),
                                    subtitle: Text(
                                      getStr('trust_one_time_privacy'),
                                      style: TextStyle(fontSize: 11, color: c.proText.withValues(alpha: 0.85)),
                                    ),
                                    onTap: () {
                                      Navigator.pop(builderContext);
                                      PremiumPaywall.show(context);
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
                          const Divider(),
                          ListTile(
                            leading: Icon(Icons.info_outline_rounded, color: c.textSecondary),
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
                      child: Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 13, color: c.textSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              getStr('privacy_local_note'),
                              style: TextStyle(color: c.textSecondary, fontSize: 11),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            appBar: AppBar(
              title: Text(
                appBarTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              centerTitle: true,
              actions: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: appThemeMode,
                  builder: (context, mode, child) {
                    final isDark = mode == ThemeMode.dark;
                    return IconButton(
                      icon: Icon(
                        isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                        color: c.textPrimary,
                      ),
                      tooltip: isDark ? getStr('theme_light') : getStr('theme_dark'),
                      onPressed: () async {
                        final newMode = isDark ? ThemeMode.light : ThemeMode.dark;
                        appThemeMode.value = newMode;
                        await AppSettings.setThemeMode(isDark ? 'light' : 'dark');
                      },
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: IapService.instance.isPro,
                  builder: (context, isProUnlocked, child) {
                    if (isProUnlocked) {
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(end: 12),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: c.brandPrimarySubtle,
                              borderRadius: BorderRadius.circular(AppRadius.chip),
                              border: Border.all(color: c.brandPrimary.withValues(alpha: 0.25)),
                            ),
                            child: Text(
                              'PRO',
                              style: TextStyle(
                                color: c.brandPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return IconButton(
                      icon: Icon(Icons.workspace_premium_outlined, color: c.proText),
                      tooltip: getStr('upgrade_to_pro'),
                      onPressed: () => PremiumPaywall.show(context),
                    );
                  },
                ),
              ],
            ),
            body: SafeArea(
              child: Stack(
                children: [
                  if (isTablet)
                    Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _currentTab,
                          extended: isWide,
                          labelType: isWide ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                          onDestinationSelected: (idx) => setState(() => _currentTab = idx),
                          destinations: [
                            NavigationRailDestination(
                              icon: const Icon(Icons.home_outlined),
                              selectedIcon: const Icon(Icons.home_rounded),
                              label: Text(getStr('nav_home')),
                            ),
                            NavigationRailDestination(
                              icon: const Icon(Icons.tune_outlined),
                              selectedIcon: const Icon(Icons.tune_rounded),
                              label: Text(getStr('nav_tools')),
                            ),
                            NavigationRailDestination(
                              icon: const Icon(Icons.draw_outlined),
                              selectedIcon: const Icon(Icons.draw_rounded),
                              label: Text(getStr('nav_signatures')),
                            ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: tabsContent),
                      ],
                    )
                  else
                    tabsContent,
                  if (_isLoading) AppLoadingOverlay(message: getStr('processing')),
                ],
              ),
            ),
            bottomNavigationBar: isTablet
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.border, width: 1)),
                    ),
                    child: NavigationBar(
                      selectedIndex: _currentTab,
                      onDestinationSelected: (idx) => setState(() => _currentTab = idx),
                      destinations: [
                        NavigationDestination(
                          icon: const Icon(Icons.home_outlined),
                          selectedIcon: const Icon(Icons.home_rounded),
                          label: getStr('nav_home'),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.tune_outlined),
                          selectedIcon: const Icon(Icons.tune_rounded),
                          label: getStr('nav_tools'),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.draw_outlined),
                          selectedIcon: const Icon(Icons.draw_rounded),
                          label: getStr('nav_signatures'),
                        ),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}

// Signature Management Screen (standalone route)
class SignatureManagerScreen extends StatelessWidget {
  const SignatureManagerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('manage_signatures')),
          centerTitle: true,
        ),
        body: const SafeArea(child: _SignatureManagerBody(embedded: false)),
      ),
    );
  }
}

/// Shared Signature Manager body embedded directly in Tab 2 and standalone route.
class _SignatureManagerBody extends StatefulWidget {
  final bool embedded;

  const _SignatureManagerBody({required this.embedded});

  @override
  State<_SignatureManagerBody> createState() => _SignatureManagerBodyState();
}

class _SignatureManagerBodyState extends State<_SignatureManagerBody> {
  List<File> _signatures = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    signaturesRevision.addListener(_onSignaturesChanged);
    defaultSignatureName.addListener(_onDefaultSignatureChanged);
    _loadSignatures();
  }

  @override
  void dispose() {
    signaturesRevision.removeListener(_onSignaturesChanged);
    defaultSignatureName.removeListener(_onDefaultSignatureChanged);
    super.dispose();
  }

  void _onDefaultSignatureChanged() {
    if (mounted) setState(() {});
  }

  void _onSignaturesChanged() {
    if (mounted) _loadSignatures();
  }

  Future<void> _loadSignatures() async {
    setState(() => _isLoading = true);
    final list = await SignatureStorage.getSignatures();
    if (!mounted) return;
    setState(() {
      _signatures = list;
      _isLoading = false;
    });
  }

  Future<void> _addFromCamera() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 2048,
      maxHeight: 2048,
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
      if (processed != null && mounted) {
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
      }
    }
  }

  Future<void> _addFromGallery() async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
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
      if (processed != null && mounted) {
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
      }
    }
  }

  Future<void> _deleteSignature(String path) async {
    final c = AppColors.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: isRtl(appLanguage.value) ? TextDirection.rtl : TextDirection.ltr,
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
              style: TextButton.styleFrom(foregroundColor: c.danger),
              child: Text(getStr('delete')),
            ),
          ],
        ),
      ),
    );
    if (confirm == true) {
      await SignatureStorage.deleteSignature(path);
    }
  }

  Future<void> _addByDrawing() async {
    final processed = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (context) => const SignatureDrawScreen()),
    );
    if (processed != null) {
      if (mounted) {
        final label = await _promptSignatureLabel(context, appLanguage.value);
        await SignatureStorage.saveSignature(processed, label: label, process: false);
      } else {
        await SignatureStorage.saveSignature(processed, process: false);
      }
    }
  }

  void _showAddOptions() {
    final c = AppColors.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => AppBottomSheetShell(
        textDirection: isRtl(appLanguage.value) ? TextDirection.rtl : TextDirection.ltr,
        title: getStr('add_signature_stamp'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.draw_rounded, color: c.brandPrimary),
              title: Text(getStr('add_by_drawing')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _addByDrawing();
              },
            ),
            ListTile(
              leading: Icon(Icons.camera_alt_outlined, color: c.brandPrimary),
              title: Text(getStr('add_from_camera')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _addFromCamera();
              },
            ),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: c.brandPrimary),
              title: Text(getStr('add_from_gallery')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _addFromGallery();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isRtlLang = isRtl(appLanguage.value);

    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Stack(
        children: [
          if (_isLoading)
            const Center(child: CircularProgressIndicator())
          else if (_signatures.isEmpty)
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AppEmptyState(
                    icon: Icons.draw_outlined,
                    title: getStr('no_saved_signatures'),
                    subtitle: getStr('signatures_empty_subtitle'),
                    primaryActionLabel: getStr('draw_signature_cta'),
                    primaryActionIcon: Icons.draw_rounded,
                    onPrimaryAction: _addByDrawing,
                    secondaryActionLabel: getStr('camera'),
                    secondaryActionIcon: Icons.camera_alt_outlined,
                    onSecondaryAction: _addFromCamera,
                    tertiaryActionLabel: getStr('gallery'),
                    tertiaryActionIcon: Icons.photo_library_outlined,
                    onTertiaryAction: _addFromGallery,
                  ),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount = constraints.maxWidth >= 900
                    ? 4
                    : (constraints.maxWidth >= 600 ? 3 : 2);
                final orderedSignatures = sortSignaturesWithDefaultFirst(
                  _signatures,
                  defaultSignatureName.value,
                );
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.0,
                  ),
                  itemCount: orderedSignatures.length,
                  itemBuilder: (context, index) {
                    final file = orderedSignatures[index];
                    final label = getSignatureLabel(file, appLanguage.value);
                    final baseName = signatureBasename(file.path);
                    final isDefault = defaultSignatureName.value == baseName;
                    return Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(
                          color: isDefault ? c.proText.withValues(alpha: 0.65) : c.border,
                          width: isDefault ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Container(
                                    // Always white ink canvas so dark signatures stay 100% legible.
                                    color: Colors.white,
                                    padding: const EdgeInsets.fromLTRB(12, 34, 12, 12),
                                    child: Center(
                                      child: Image.file(file, fit: BoxFit.contain),
                                    ),
                                  ),
                                ),
                                PositionedDirectional(
                                  top: 0,
                                  start: 0,
                                  child: _buildDefaultStarToggle(
                                    context: context,
                                    fileName: baseName,
                                    isDefault: isDefault,
                                    showLabelWhenDefault: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: c.border),
                          Container(
                            width: double.infinity,
                            color: c.surfaceSubtle,
                            padding: const EdgeInsetsDirectional.only(start: 10, end: 2),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: c.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Semantics(
                                  label: getStr('delete_signature'),
                                  button: true,
                                  child: IconButton(
                                    icon: Icon(Icons.delete_outline, size: 18, color: c.textSecondary),
                                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                                    padding: EdgeInsets.zero,
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _deleteSignature(file.path),
                                    tooltip: getStr('delete_signature'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          if (_signatures.isNotEmpty)
            PositionedDirectional(
              bottom: 16,
              end: 16,
              child: FloatingActionButton.extended(
                heroTag: widget.embedded ? 'fab_sig_tab' : 'fab_sig_route',
                onPressed: _showAddOptions,
                icon: const Icon(Icons.add_rounded),
                label: Text(getStr('add_signature_stamp')),
              ),
            ),
        ],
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
  final IncomingDocumentContext? incomingContext;
  final List<PageScanMetadata?>? initialPageScanMetadata;
  final bool openedFromScanOrImage;
  final ValueChanged<({String filePath, String displayName})>? onDocumentRenamed;

  const EditorScreen({
    super.key,
    required this.pdfBytes,
    required this.pdfName,
    this.filePath,
    this.assistantRequest,
    this.incomingContext,
    this.initialPageScanMetadata,
    this.openedFromScanOrImage = false,
    this.onDocumentRenamed,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final PdfViewerController _pdfViewerController = PdfViewerController();
  final GlobalKey _pdfViewerKey = GlobalKey();
  final GlobalKey _activeSignatureKey = GlobalKey();

  bool _isProcessing = false;
  String _processingMessage = '';
  bool _hasUnsavedChanges = false;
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
  final List<List<PageScanMetadata?>> _metadataHistory = [];

  // Retroactive per-page scan editing metadata (preserved across PageEditor round-trips)
  List<PageScanMetadata?> _pageScanMetadata = [];

  // Editable document filename
  late String _documentName;
  bool _wasExplicitlyRenamed = false;

  // Long-press signature placement state (non-competing Listener on SfPdfViewer)
  final Set<int> _pdfViewerPointerIds = {};
  Offset? _sigLongPressStartPos;
  Timer? _sigLongPressTimer;
  Offset? _longPressRipplePos;
  Timer? _longPressRippleTimer;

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
  bool _straightLineMode = false;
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

  Future<String> _resolveArchiveTargetPath(Directory archiveDir) async {
    if (_currentSessionSignedPath != null) {
      return _currentSessionSignedPath!;
    }
    if (_wasExplicitlyRenamed) {
      final path = await resolveUniqueArchiveFilePath(archiveDir, _documentName);
      _currentSessionSignedPath = path;
      return path;
    }
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final cleanName = sanitizeDocumentBaseName(_documentName);
    final effectiveBase = cleanName.isEmpty ? 'document' : cleanName;
    final filename = '${effectiveBase}_signed_$timestamp.pdf';
    _currentSessionSignedPath = '${archiveDir.path}/$filename';
    return _currentSessionSignedPath!;
  }

  Future<void> _promptAndRenameDocument() async {
    if (_isProcessing) return;
    final newBaseName = await showRenameDocumentDialog(
      context,
      currentName: _documentName,
    );
    if (newBaseName == null || !mounted) return;
    await _renameDocument(newBaseName);
  }

  Future<void> _renameDocument(String newBaseName) async {
    final cleanedBase = sanitizeDocumentBaseName(newBaseName);
    if (cleanedBase.isEmpty) return;

    String finalDisplayName = ensurePdfExtension(cleanedBase);
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      final archivePrefix = archiveDir.path;

      if (_currentSessionSignedPath != null) {
        final existingFile = File(_currentSessionSignedPath!);
        final bool isInsideArchive =
            existingFile.path.startsWith(archivePrefix);
        if (isInsideArchive && await existingFile.exists()) {
          if (!await archiveDir.exists()) {
            await archiveDir.create(recursive: true);
          }
          final targetPath = await resolveUniqueArchiveFilePath(
            archiveDir,
            cleanedBase,
            currentPath: existingFile.path,
          );
          if (targetPath != existingFile.path) {
            final renamedFile = await existingFile.rename(targetPath);
            _currentSessionSignedPath = renamedFile.path;
            finalDisplayName = getPdfDisplayName(renamedFile);
            archiveRevision.value++;
            widget.onDocumentRenamed?.call((
              filePath: renamedFile.path,
              displayName: finalDisplayName,
            ));
          }
        } else {
          // External file (e.g. Downloads): do not rename user's source file;
          // detach session path so next save/export uses the new document name.
          _currentSessionSignedPath = null;
        }
      }

      if (!mounted) return;
      setState(() {
        _documentName = finalDisplayName;
        _wasExplicitlyRenamed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            getStr('rename_document_success')
                .replaceAll('{name}', finalDisplayName),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      debugPrint('Error renaming document: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')),
            ),
          ),
        );
      }
    }
  }

  void _invalidatePageScanMetadata(int pageIndex) {
    if (pageIndex >= 0 && pageIndex < _pageScanMetadata.length) {
      _pageScanMetadata[pageIndex] = null;
    }
  }

  void _invalidateAllScanMetadata() {
    for (int i = 0; i < _pageScanMetadata.length; i++) {
      _pageScanMetadata[i] = null;
    }
  }

  Future<void> _autosaveDocumentToArchive(Uint8List bytes) async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final archiveDir = Directory('${docDir.path}/archive');
      if (!await archiveDir.exists()) {
        await archiveDir.create(recursive: true);
      }

      final targetPath = await _resolveArchiveTargetPath(archiveDir);
      final file = File(targetPath);
      await file.writeAsBytes(bytes);
      archiveRevision.value++;
      debugPrint('Autosaved document to: $targetPath');
    } catch (e) {
      debugPrint('Error autosaving document to archive: $e');
    }
  }

  Future<File> _saveToInternalArchive() async {
    final docDir = await getApplicationDocumentsDirectory();
    final archiveDir = Directory('${docDir.path}/archive');
    if (!await archiveDir.exists()) {
      await archiveDir.create(recursive: true);
    }

    final targetPath = await _resolveArchiveTargetPath(archiveDir);
    final file = File(targetPath);
    await file.writeAsBytes(currentPdfBytes);
    _hasUnsavedChanges = false;
    archiveRevision.value++;
    return file;
  }

  Future<void> _switchTool(EditTool tool, {bool isProOnly = false, bool isProUnlocked = true}) async {
    if (_isProcessing) return;
    if (isProOnly && !isProUnlocked) {
      PremiumPaywall.show(context);
      return;
    }

    // Decision 2A: auto-bake a floating signature once on tool switch (1 single undo step).
    // Dragging/scaling/rotating while floating never adds undo steps.
    if (_signatureBytes != null && _signatureImage != null && tool != EditTool.signature) {
      await _confirmActiveSignaturePlacement();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('auto_baked_signature')),
          action: SnackBarAction(
            label: getStr('undo'),
            onPressed: _undoLastSignature,
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }

    final isActive = _activeTool == tool;
    setState(() {
      if (isActive && (tool == EditTool.pencil || tool == EditTool.eraser || tool == EditTool.checkbox)) {
        _activeTool = EditTool.signature;
      } else {
        _activeTool = tool;
      }
    });

    if (tool == EditTool.signature) {
      _showSignatureSelectionSheet();
    } else if (tool == EditTool.text) {
      _showTextOverlayDialog();
    }
  }

  Future<void> _openFinishExportSheet() async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _processingMessage = getStr('saving_document');
    });

    File savedFile;
    try {
      if (_signatureBytes != null && _signatureImage != null) {
        setState(() => _processingMessage = getStr('baking_signature'));
        await _confirmActiveSignaturePlacement();
      }
      if (!mounted) return;
      setState(() => _processingMessage = getStr('saving_document'));
      savedFile = await _saveToInternalArchive();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')))),
        );
      }
      return;
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _processingMessage = '';
        });
      }
    }

    if (!mounted) return;
    final c = AppColors.of(context);
    final isRtlLang = isRtl(appLanguage.value);
    final filename = _wasExplicitlyRenamed
        ? ensurePdfExtension(_documentName)
        : savedFile.path.split(Platform.isWindows ? '\\' : '/').last;
    final incoming = widget.incomingContext;
    final hasRoundTrip = Platform.isAndroid && (incoming?.hasRoundTripOption == true);
    const intentChannel = MethodChannel('com.freesignpdf.app/intent');

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => AppBottomSheetShell(
        textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.successSubtle,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: c.success.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: c.success, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          getStr('saved_to_archive_title'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _documentName,
                          style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (Platform.isAndroid && incoming?.canWriteBack == true) ...[
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  await _writeBackToSource(intentChannel, incoming!, savedFile, filename);
                },
                icon: const Icon(Icons.save_rounded, size: 20),
                label: Text(
                  incoming!.sourceAppLabel != null
                      ? getStr('save_back_to_app').replaceAll('{app}', incoming.sourceAppLabel!)
                      : getStr('save_back_to_source'),
                ),
              ),
              const SizedBox(height: 10),
            ] else if (Platform.isAndroid && incoming?.canShareBackToSource == true && incoming?.sourcePackage != null) ...[
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  await _shareBackToSourceApp(intentChannel, incoming!, savedFile, filename);
                },
                icon: const Icon(Icons.reply_rounded, size: 20),
                label: Text(
                  incoming!.sourceAppLabel != null
                      ? getStr('share_back_to_app').replaceAll('{app}', incoming.sourceAppLabel!)
                      : getStr('share_now'),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (hasRoundTrip)
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  await Share.shareXFiles([
                    XFile(savedFile.path, mimeType: 'application/pdf', name: filename),
                  ], subject: filename, text: filename);
                },
                icon: const Icon(Icons.share_rounded, size: 20),
                label: Text(getStr('share_to_other_app')),
              )
            else
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  await Share.shareXFiles([
                    XFile(savedFile.path, mimeType: 'application/pdf', name: filename),
                  ], subject: filename, text: filename);
                },
                icon: const Icon(Icons.share_rounded, size: 20),
                label: Text(getStr('share_now')),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(sheetCtx);
                await _exportFileToDownloads(savedFile, filename);
              },
              icon: const Icon(Icons.download_rounded, size: 20),
              label: Text(getStr('save_to_downloads')),
            ),
            if (Platform.isAndroid) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  await _saveDocumentAs(intentChannel, savedFile, filename);
                },
                icon: const Icon(Icons.drive_file_move_outlined, size: 20),
                label: Text(getStr('save_as_cloud_folder')),
              ),
            ],
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(sheetCtx),
              child: Text(getStr('continue_editing')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _writeBackToSource(
    MethodChannel channel,
    IncomingDocumentContext incoming,
    File savedFile,
    String filename,
  ) async {
    try {
      await channel.invokeMethod('writeBackToSourceUri', {
        'sourceUri': incoming.sourceUri,
        'filePath': savedFile.path,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(getStr('saved_back_success')),
            backgroundColor: AppColors.of(context).success,
          ),
        );
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(getStr('save_back_failed_fallback')),
            action: SnackBarAction(
              label: getStr('save_as_cloud_folder'),
              onPressed: () => _saveDocumentAs(channel, savedFile, filename),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')))),
        );
      }
    }
  }

  Future<void> _shareBackToSourceApp(
    MethodChannel channel,
    IncomingDocumentContext incoming,
    File savedFile,
    String filename,
  ) async {
    try {
      await channel.invokeMethod('shareBackToSourceApp', {
        'filePath': savedFile.path,
        'targetPackage': incoming.sourcePackage,
        'fileName': filename,
      });
    } catch (_) {
      await Share.shareXFiles([
        XFile(savedFile.path, mimeType: 'application/pdf', name: filename),
      ], subject: filename, text: filename);
    }
  }

  Future<void> _saveDocumentAs(
    MethodChannel channel,
    File savedFile,
    String filename,
  ) async {
    try {
      final savedName = await channel.invokeMethod<String>('saveDocumentAs', {
        'filePath': savedFile.path,
        'suggestedFileName': filename,
      });
      if (savedName != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(getStr('saved_to_location').replaceAll('{location}', savedName)),
            backgroundColor: AppColors.of(context).success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')))),
        );
      }
    }
  }

  Future<void> _exportFileToDownloads(File savedFile, String filename) async {
    try {
      if (Platform.isAndroid) {
        const intentChannel = MethodChannel('com.freesignpdf.app/intent');
        final savedLocation = await intentChannel.invokeMethod<String>('saveToDownloadsMediaStore', {
          'filePath': savedFile.path,
          'fileName': filename,
        });
        if (savedLocation != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(getStr('saved_to_location').replaceAll('{location}', savedLocation)),
              backgroundColor: AppColors.of(context).success,
            ),
          );
        }
        return;
      }

      final bytes = await savedFile.readAsBytes();
      final selectedDir = await FilePicker.platform.getDirectoryPath();
      if (selectedDir == null) return;
      final targetFile = File('$selectedDir/$filename');
      await targetFile.writeAsBytes(bytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(getStr('saved_to_location').replaceAll('{location}', selectedDir)),
            backgroundColor: AppColors.of(context).success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')))),
        );
      }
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
      _metadataHistory.add(List<PageScanMetadata?>.from(_pageScanMetadata));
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
    _metadataHistory.clear();
  }

  void _onDrawingPanStart(DragStartDetails details) {
    if (!mounted) return;

    final localPos = details.localPosition;
    _touchStartOffset = localPos;
    _isDrawing = true;
    _longPressTimer?.cancel();
    _longPressTimer = null;

    if (_straightLineMode) {
      _isAxisLocked = true;
      _lockedY = localPos.dy;
    } else {
      _isAxisLocked = false;
      _lockedY = null;
      _longPressTimer = Timer(const Duration(milliseconds: 650), () {
        _longPressTimer = null;
        if (_isDrawing && mounted) {
          HapticFeedback.selectionClick();
          setState(() {
            _isAxisLocked = true;
            _lockedY = _touchStartOffset?.dy;
          });
        }
      });
    }

    _addPoint(localPos, isNewSegment: true);
  }

  void _onDrawingPanUpdate(DragUpdateDetails details) {
    if (!_isDrawing || !mounted) return;

    Offset localPos = details.localPosition;
    if (!_isAxisLocked &&
        _longPressTimer != null &&
        _touchStartOffset != null &&
        shouldCancelAxisLockTimer(_touchStartOffset!, localPos)) {
      _longPressTimer?.cancel();
      _longPressTimer = null;
    }

    if (_isAxisLocked && _lockedY != null) {
      localPos = Offset(localPos.dx, _lockedY!);
    }

    _addPoint(localPos, isNewSegment: false);
  }

  Future<void> _onDrawingPanEnd(DragEndDetails details) async {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    if (!_isDrawing) return;

    setState(() {
      _isDrawing = false;
      _isAxisLocked = false;
      _lockedY = null;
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
      _invalidatePageScanMetadata(_currentPage - 1);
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

  Widget _buildEraserIcon(BuildContext context, bool isActive, bool isProOnly, bool isProUnlocked) {
    final c = AppColors.of(context);
    final Color baseColor = isActive ? c.onBrandPrimary : c.textSecondary;

    return SizedBox(
      width: 22,
      height: 22,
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
                    color: baseColor.withValues(alpha: 0.4),
                  ),
                ),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainToolbar() {
    final bool isProUnlocked = IapService.instance.isPro.value;
    final c = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.border, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.1),
            blurRadius: 14,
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
            customIcon: _buildStampIcon(
              isActive: _activeTool == EditTool.signature,
              color: _activeTool == EditTool.signature ? c.onBrandPrimary : c.textSecondary,
            ),
          ),
          _buildToolButton(EditTool.text, Icons.text_fields_rounded, getStr('add_text_or_date')),
          _buildToolButton(
            EditTool.checkbox,
            Icons.check_box_outlined,
            getStr('checkbox_tool'),
            isProOnly: true,
            isProUnlocked: isProUnlocked,
          ),
          _buildToolButton(
            EditTool.pencil,
            Icons.gesture_rounded,
            getStr('pencil'),
            isProOnly: true,
            isProUnlocked: isProUnlocked,
          ),
          _buildToolButton(
            EditTool.eraser,
            Icons.cleaning_services_outlined,
            getStr('eraser'),
            isProOnly: true,
            isProUnlocked: isProUnlocked,
            customIcon: _buildEraserIcon(context, _activeTool == EditTool.eraser, true, isProUnlocked),
          ),
          _buildActionToolButton(
            icon: Icons.tune_rounded,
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
    final c = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          alignment: Alignment.center,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(icon, size: 22, color: c.brandPrimary),
              if (isProOnly && !isProUnlocked)
                PositionedDirectional(
                  end: -6,
                  top: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1),
                    decoration: BoxDecoration(
                      color: c.proBg,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: c.proText.withValues(alpha: 0.35), width: 0.6),
                    ),
                    child: Text(
                      'PRO',
                      style: TextStyle(color: c.proText, fontSize: 6.5, fontWeight: FontWeight.w700),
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
    final c = AppColors.of(context);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () => _switchTool(tool, isProOnly: isProOnly, isProUnlocked: isProUnlocked),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? c.brandPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              customIcon ??
                  Icon(
                    icon,
                    size: 22,
                    color: isActive ? c.onBrandPrimary : c.textSecondary,
                  ),
              if (isProOnly && !isProUnlocked)
                PositionedDirectional(
                  end: -5,
                  top: -5,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: c.proBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.proText.withValues(alpha: 0.35), width: 0.6),
                    ),
                    child: Icon(Icons.lock_rounded, size: 7, color: c.proText),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolSettingsPanel() {
    final c = AppColors.of(context);

    if (_activeTool == EditTool.checkbox) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: c.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: c.border, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.08),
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
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: InkWell(
                    onTap: () => setState(() => _activeCheckboxMark = symbol),
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSel ? c.brandPrimary : c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                        border: Border.all(color: isSel ? c.brandPrimary : c.border),
                      ),
                      child: Text(
                        symbol,
                        style: TextStyle(
                          color: isSel ? c.onBrandPrimary : c.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            Row(
              children: [
                const Color(0xFF15803D),
                const Color(0xFF1E3A8A),
                const Color(0xFFB91C1C),
                Colors.black,
              ].map((col) {
                final isSel = _checkboxColor == col;
                return Semantics(
                  label: 'Checkbox color',
                  selected: isSel,
                  child: GestureDetector(
                    onTap: () => setState(() => _checkboxColor = col),
                    child: Container(
                      width: 28,
                      height: 28,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: col,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSel ? c.brandPrimary : c.border,
                          width: isSel ? 2.5 : 1,
                        ),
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
        color: c.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: c.border, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.08),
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
                isPencil ? Icons.line_weight_rounded : Icons.crop_square_rounded,
                color: c.textSecondary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                isPencil ? '${getStr('brush_size')}: ${_pencilSize.toInt()}' : '${getStr('eraser_size')}: ${_eraserSize.toInt()}',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Expanded(
                child: Slider(
                  value: isPencil ? _pencilSize : _eraserSize,
                  min: isPencil ? 1.0 : 5.0,
                  max: isPencil ? 20.0 : 60.0,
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
              const SizedBox(width: 4),
              Tooltip(
                message: getStr('straight_line_mode'),
                child: Material(
                  color: _straightLineMode ? c.brandPrimarySubtle : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _straightLineMode = !_straightLineMode),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _straightLineMode ? c.brandPrimary : c.border,
                          width: _straightLineMode ? 1.5 : 1,
                        ),
                      ),
                      child: Icon(
                        Icons.horizontal_rule_rounded,
                        size: 20,
                        color: _straightLineMode ? c.brandPrimary : c.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (isPencil) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                ...[Colors.black, const Color(0xFF1B3B6F), const Color(0xFFB91C1C), const Color(0xFFF59E0B)].map((color) {
                  final bool isSelected = _pencilColor == color;
                  return GestureDetector(
                    onTap: () => setState(() => _pencilColor = color),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? c.brandPrimary
                              : (Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white.withValues(alpha: 0.25)
                                  : Colors.black.withValues(alpha: 0.14)),
                          width: isSelected ? 2.5 : 1,
                        ),
                      ),
                    ),
                  );
                }),
                const Spacer(),
                IconButton(
                  icon: Icon(Icons.colorize_rounded, color: c.textSecondary, size: 20),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: () {
                    setState(() => _isSamplingColor = true);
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
                  icon: Icon(Icons.palette_outlined, color: c.textSecondary, size: 20),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: _showCustomColorDialog,
                  tooltip: getStr('color_picker'),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  getStr('eraser_shape'),
                  style: TextStyle(color: c.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(getStr('square')),
                  selected: _eraserIsSquare,
                  onSelected: (val) => setState(() => _eraserIsSquare = true),
                  selectedColor: c.brandPrimary,
                  checkmarkColor: c.onBrandPrimary,
                  backgroundColor: c.surfaceSubtle,
                  labelStyle: TextStyle(
                    color: _eraserIsSquare ? c.onBrandPrimary : c.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(getStr('circle')),
                  selected: !_eraserIsSquare,
                  onSelected: (val) => setState(() => _eraserIsSquare = false),
                  selectedColor: c.brandPrimary,
                  checkmarkColor: c.onBrandPrimary,
                  backgroundColor: c.surfaceSubtle,
                  labelStyle: TextStyle(
                    color: !_eraserIsSquare ? c.onBrandPrimary : c.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(Icons.colorize_rounded, color: c.textSecondary, size: 20),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: () {
                    setState(() => _isSamplingColor = true);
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
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: _eraserColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.border, width: 1.5),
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

  // Default signature & tap-to-place state
  bool _isLoadingTapSignature = false;
  bool _hasDismissedTapHint = false;
  bool _hasTapPlaceSignature = false;
  String? _cachedDefaultSigName;
  Uint8List? _cachedDefaultSigBytes;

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
    _documentName = widget.pdfName;
    _currentPdfBytes = widget.pdfBytes;
    _currentSessionSignedPath = widget.filePath;
    if (widget.initialPageScanMetadata != null) {
      _pageScanMetadata =
          List<PageScanMetadata?>.from(widget.initialPageScanMetadata!);
    }
    defaultSignatureName.addListener(_onSignaturePrefsChanged);
    signaturesRevision.addListener(_onSignaturePrefsChanged);
    _refreshTapPlaceAvailability();
    if (_documentName.startsWith('scan_')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _autosaveDocumentToArchive(widget.pdfBytes);
      });
    }
  }

  @override
  void dispose() {
    _sigLongPressTimer?.cancel();
    _longPressRippleTimer?.cancel();
    _longPressTimer?.cancel();
    defaultSignatureName.removeListener(_onSignaturePrefsChanged);
    signaturesRevision.removeListener(_onSignaturePrefsChanged);
    _pdfViewerController.dispose();
    _cleanupHistoryCache();
    super.dispose();
  }

  void _onSignaturePrefsChanged() {
    _cachedDefaultSigName = null;
    _cachedDefaultSigBytes = null;
    _refreshTapPlaceAvailability();
  }

  Future<void> _refreshTapPlaceAvailability() async {
    final saved = await SignatureStorage.getSignatures();
    final resolution = resolveTapSignatureAction(
      savedSignatures: saved,
      defaultSignatureName: defaultSignatureName.value,
    );
    if (!mounted) return;
    setState(() {
      _hasTapPlaceSignature = resolution.type == TapSignatureActionType.placeFile;
    });
  }

  Future<void> _handlePageTapForSignature(double rx, double ry) async {
    if (_isLoadingTapSignature || _isProcessing || !mounted) return;
    _isLoadingTapSignature = true;
    try {
      if (!_hasDismissedTapHint) {
        setState(() => _hasDismissedTapHint = true);
      }

      final saved = await SignatureStorage.getSignatures();
      if (!mounted) return;

      final resolution = resolveTapSignatureAction(
        savedSignatures: saved,
        defaultSignatureName: defaultSignatureName.value,
      );

      if (resolution.type == TapSignatureActionType.placeFile && resolution.file != null) {
        final targetFile = resolution.file!;
        final baseName = signatureBasename(targetFile.path);
        Uint8List bytes;
        if (_cachedDefaultSigName == baseName && _cachedDefaultSigBytes != null) {
          bytes = _cachedDefaultSigBytes!;
        } else {
          bytes = await targetFile.readAsBytes();
          if (baseName == defaultSignatureName.value || saved.length == 1) {
            _cachedDefaultSigName = baseName;
            _cachedDefaultSigBytes = bytes;
          }
        }
        if (!mounted) return;
        HapticFeedback.selectionClick();
        await _loadSignatureFromBytes(bytes, initialRx: rx, initialRy: ry);
      } else {
        await _showSignatureSelectionSheet(targetRx: rx, targetRy: ry);
      }
    } catch (e) {
      debugPrint('Error placing signature on tap: $e');
      if (mounted) {
        await _showSignatureSelectionSheet(targetRx: rx, targetRy: ry);
      }
    } finally {
      _isLoadingTapSignature = false;
    }
  }


  Size? _getViewportSize() {
    if (_pdfViewerKey.currentContext == null) return null;
    final renderBox = _pdfViewerKey.currentContext!.findRenderObject() as RenderBox?;
    if (renderBox == null) return null;
    // Exclude the 100px bottom padding used for the floating toolbar space
    return Size(renderBox.size.width, (renderBox.size.height - 100).clamp(1.0, double.infinity));
  }

  double get _effectiveZoomLevel {
    try {
      final z = _pdfViewerController.zoomLevel;
      if (z > 0) return z;
    } catch (_) {}
    return _zoomLevel > 0 ? _zoomLevel : 1.0;
  }

  Offset get _safeScrollOffset {
    try {
      return _pdfViewerController.scrollOffset;
    } catch (_) {
      return Offset.zero;
    }
  }

  void _cancelSigLongPress() {
    _sigLongPressTimer?.cancel();
    _sigLongPressTimer = null;
    _sigLongPressStartPos = null;
  }

  void _onPdfPointerDown(PointerDownEvent event) {
    _pdfViewerPointerIds.add(event.pointer);

    // Dismiss one-time placement hint once the user starts interacting/reading
    if (_pdfViewerPointerIds.length > 1) {
      // Pinch-to-zoom started: immediately cancel any pending long-press
      _cancelSigLongPress();
      return;
    }

    if (_activeTool != EditTool.signature || _isProcessing || _isSamplingColor) {
      _cancelSigLongPress();
      return;
    }

    _cancelSigLongPress();
    final Offset startPos = event.localPosition;
    _sigLongPressStartPos = startPos;
    _sigLongPressTimer = Timer(const Duration(milliseconds: 450), () {
      _sigLongPressTimer = null;
      if (!mounted ||
          _pdfViewerPointerIds.length != 1 ||
          _activeTool != EditTool.signature ||
          _isProcessing ||
          _isSamplingColor) {
        return;
      }
      _triggerLongPressSignaturePlacement(startPos);
    });
  }

  void _onPdfPointerMove(PointerMoveEvent event) {
    if (_pdfViewerPointerIds.length != 1) {
      _cancelSigLongPress();
      return;
    }
    if (_sigLongPressTimer != null && _sigLongPressStartPos != null) {
      // Cancel immediately if finger moves beyond touch slop (scrolling / panning)
      if ((event.localPosition - _sigLongPressStartPos!).distance > 14.0) {
        _cancelSigLongPress();
      }
    }
  }

  void _onPdfPointerUp(PointerUpEvent event) {
    _pdfViewerPointerIds.remove(event.pointer);
    _cancelSigLongPress();
  }

  void _onPdfPointerCancel(PointerCancelEvent event) {
    _pdfViewerPointerIds.remove(event.pointer);
    _cancelSigLongPress();
  }

  void _triggerLongPressSignaturePlacement(Offset localPos) {
    final viewportSize = _getViewportSize();
    if (viewportSize == null || _pdfPageSizes.isEmpty) return;

    final target = resolvePdfTouchToPage(
      localPosition: localPos,
      viewportSize: viewportSize,
      pageSizes: _pdfPageSizes,
      pageRotations: _pdfPageRotations,
      zoomLevel: _effectiveZoomLevel,
      scrollOffset: _safeScrollOffset,
      pageSpacing: 12.0,
    );
    if (target == null) return;

    HapticFeedback.mediumImpact();

    // Brief visual confirmation ripple at the exact long-press point
    _longPressRippleTimer?.cancel();
    setState(() {
      _longPressRipplePos = localPos;
      if (target.pageNumber != _currentPage) {
        _currentPage = target.pageNumber;
      }
    });
    _longPressRippleTimer = Timer(const Duration(milliseconds: 360), () {
      if (mounted) {
        setState(() => _longPressRipplePos = null);
      }
    });

    if (_signatureBytes != null) {
      // Decision 2A: move active floating signature to the long-pressed spot
      setState(() {
        _overlayRx = target.rx;
        _overlayRy = target.ry;
      });
    } else {
      _handlePageTapForSignature(target.rx, target.ry);
    }
  }

  Rect? _getCurrentPageVisualRect() {
    final viewportSize = _getViewportSize();
    if (viewportSize == null || _pdfPageSizes.isEmpty) return null;
    return computePageVisualRect(
      pageIndex: _currentPage - 1,
      viewportSize: viewportSize,
      pageSizes: _pdfPageSizes,
      pageRotations: _pdfPageRotations,
      zoomLevel: _effectiveZoomLevel,
      scrollOffset: _safeScrollOffset,
      pageSpacing: 12.0,
    );
  }

  double _getWPageZoomed() {
    return _getCurrentPageVisualRect()?.width ?? 1.0;
  }

  double _getHPageZoomed() {
    return _getCurrentPageVisualRect()?.height ?? 1.0;
  }

  Offset _getPageStart() {
    return _getCurrentPageVisualRect()?.topLeft ?? Offset.zero;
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

    File chosenFile = resolveDefaultSignatureFile(
          savedSignatures,
          defaultSignatureName.value,
        ) ??
        savedSignatures.first;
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
      maxWidth: 2048,
      maxHeight: 2048,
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
      maxWidth: 2048,
      maxHeight: 2048,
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
    final List<PageScanMetadata?>? previousMeta =
        _metadataHistory.isNotEmpty ? _metadataHistory.removeLast() : null;
    try {
      final file = File(lastPath);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();

        _targetPageToRestore = _currentPage;
        setState(() {
          _currentPdfBytes = bytes;
          if (previousMeta != null) {
            _pageScanMetadata = previousMeta;
          }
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

    // 2. Open PageEditorScreen (passing preserved scan metadata for lossless re-editing)
    final result = await Navigator.push<PageEditorResult>(
      context,
      MaterialPageRoute(
        builder: (context) => PageEditorScreen(
          pdfBytes: currentPdfBytes,
          isPro: IapService.instance.isPro.value,
          initialPageScanMetadata: _pageScanMetadata,
        ),
      ),
    );

    // 3. If edits are returned, save old state to history and update active PDF
    if (result != null) {
      await _pushToHistory(currentPdfBytes);
      await _autosaveDocumentToArchive(result.pdfBytes);
      _targetPageToRestore = _currentPage;
      setState(() {
        _currentPdfBytes = result.pdfBytes;
        _pageScanMetadata =
            List<PageScanMetadata?>.from(result.pageScanMetadata);
        _pdfUpdateCounter++;
        _hasUnsavedChanges = true;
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
      if (pageIdx >= 0 &&
          pageIdx < _pageScanMetadata.length &&
          _pageScanMetadata[pageIdx] != null) {
        final meta = _pageScanMetadata[pageIdx]!;
        _pageScanMetadata[pageIdx] =
            meta.copyWith(rotation: (meta.rotation + 90) % 360);
      }
      _targetPageToRestore = _currentPage;
      setState(() {
        _currentPdfBytes = Uint8List.fromList(saved);
        _pdfUpdateCounter++;
        _hasUnsavedChanges = true;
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

      // Invalidate scan metadata for this page so future scan-edit renders the baked signature
      _invalidatePageScanMetadata(_currentPage - 1);

      // Autosave to internal archive (recent files list)
      await _autosaveDocumentToArchive(bakedBytes);

      _targetPageToRestore = _currentPage;
      setState(() {
        _currentPdfBytes = bakedBytes;
        _pdfUpdateCounter++;
        _hasUnsavedChanges = true;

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

  Future<void> _showSignatureSelectionSheet({double? targetRx, double? targetRy}) async {
    final List<File> savedSignatures = await SignatureStorage.getSignatures();
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final c = AppColors.of(ctx);
            final isRtlLang = isRtl(appLanguage.value);
            final isProUnlocked = IapService.instance.isPro.value;

            Widget actionCard({
              required IconData icon,
              required String label,
              required VoidCallback onTap,
              bool showPro = false,
            }) {
              return Expanded(
                child: Material(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  child: InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 54),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        border: Border.all(color: c.border, width: 1),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 18, color: c.brandPrimary),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (showPro) ...[
                            const SizedBox(width: 4),
                            const ProBadge(isPro: false, compact: true),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            return AppBottomSheetShell(
              textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
              title: getStr('select_or_add'),
              isScrollable: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Saved signatures FIRST for one-tap signing
                  Text(
                    getStr('saved_signatures'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 130,
                    child: savedSignatures.isEmpty
                        ? Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: c.surfaceSubtle,
                              borderRadius: BorderRadius.circular(AppRadius.control),
                              border: Border.all(color: c.border),
                            ),
                            child: Text(
                              getStr('no_saved_device'),
                              style: TextStyle(color: c.textSecondary, fontSize: 13),
                            ),
                          )
                        : ValueListenableBuilder<String?>(
                            valueListenable: defaultSignatureName,
                            builder: (context, currentDefaultName, _) {
                              final ordered = sortSignaturesWithDefaultFirst(
                                savedSignatures,
                                currentDefaultName,
                              );
                              return ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: ordered.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 10),
                                itemBuilder: (itemCtx, index) {
                                  final file = ordered[index];
                                  final label = getSignatureLabel(file, appLanguage.value);
                                  final baseName = signatureBasename(file.path);
                                  final isDefault = currentDefaultName == baseName;
                                  return InkWell(
                                    onTap: () async {
                                      Navigator.pop(sheetCtx);
                                      final bytes = await file.readAsBytes();
                                      if (!mounted) return;
                                      HapticFeedback.selectionClick();
                                      await _loadSignatureFromBytes(
                                        bytes,
                                        initialRx: targetRx,
                                        initialRy: targetRy,
                                      );
                                    },
                                    onLongPress: () => _deleteSignatureFromSheet(file.path, setSheetState, savedSignatures),
                                    borderRadius: BorderRadius.circular(AppRadius.control),
                                    child: Container(
                                      width: 136,
                                      clipBehavior: Clip.antiAlias,
                                      decoration: BoxDecoration(
                                        color: c.surface,
                                        borderRadius: BorderRadius.circular(AppRadius.control),
                                        border: Border.all(
                                          color: isDefault ? c.proText.withValues(alpha: 0.65) : c.border,
                                          width: isDefault ? 1.5 : 1.2,
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          Expanded(
                                            child: Stack(
                                              children: [
                                                Positioned.fill(
                                                  child: Container(
                                                    color: Colors.white,
                                                    padding: const EdgeInsets.fromLTRB(8, 28, 8, 6),
                                                    child: Center(
                                                      child: Image.file(file, fit: BoxFit.contain),
                                                    ),
                                                  ),
                                                ),
                                                PositionedDirectional(
                                                  top: 0,
                                                  start: 0,
                                                  child: _buildDefaultStarToggle(
                                                    context: itemCtx,
                                                    fileName: baseName,
                                                    isDefault: isDefault,
                                                    showLabelWhenDefault: false,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Divider(height: 1, color: c.border),
                                          Container(
                                            width: double.infinity,
                                            color: c.surfaceSubtle,
                                            padding: const EdgeInsetsDirectional.only(start: 8, end: 2),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    label,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: c.textPrimary,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                IconButton(
                                                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                                  padding: EdgeInsets.zero,
                                                  visualDensity: VisualDensity.compact,
                                                  icon: Icon(Icons.delete_outline, color: c.textSecondary, size: 15),
                                                  onPressed: () => _deleteSignatureFromSheet(file.path, setSheetState, savedSignatures),
                                                  tooltip: getStr('delete_signature'),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 12),
                  // 2. Uniform 2x2 grid for adding new signatures/stamps
                  Row(
                    children: [
                      actionCard(
                        icon: Icons.draw_rounded,
                        label: getStr('add_by_drawing'),
                        onTap: () async {
                          Navigator.pop(sheetCtx);
                          await _drawSignature();
                        },
                      ),
                      const SizedBox(width: 10),
                      actionCard(
                        icon: Icons.camera_alt_outlined,
                        label: getStr('camera'),
                        onTap: () async {
                          Navigator.pop(sheetCtx);
                          await _scanSignatureFromCamera();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      actionCard(
                        icon: Icons.photo_library_outlined,
                        label: getStr('gallery'),
                        onTap: () async {
                          Navigator.pop(sheetCtx);
                          await _pickSignatureFromGallery();
                        },
                      ),
                      const SizedBox(width: 10),
                      actionCard(
                        icon: Icons.verified_outlined,
                        label: getStr('business_stamp_generator'),
                        showPro: !isProUnlocked,
                        onTap: () async {
                          if (!isProUnlocked) {
                            Navigator.pop(sheetCtx);
                            PremiumPaywall.show(context);
                            return;
                          }
                          Navigator.pop(sheetCtx);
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
                      ),
                    ],
                  ),
                ],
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
      
      final targetPath = await _resolveArchiveTargetPath(archiveDir);
      final file = File(targetPath);
      await file.writeAsBytes(finalBytes);
      _hasUnsavedChanges = false;
      archiveRevision.value++;
      final filename = _wasExplicitlyRenamed
          ? ensurePdfExtension(_documentName)
          : targetPath.split(Platform.isWindows ? '\\' : '/').last;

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
      
      final targetPath = await _resolveArchiveTargetPath(archiveDir);
      final file = File(targetPath);
      await file.writeAsBytes(finalBytes);
      _hasUnsavedChanges = false;
      archiveRevision.value++;

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: ensurePdfExtension(_documentName))],
        subject: ensurePdfExtension(_documentName),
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
    final isRtlLang = isRtl(appLanguage.value);
    return showDialog<String>(
      context: context,
      builder: (context) => Directionality(
        textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          scrollable: true,
          title: Text(getStr('stamp_caption')),
          content: TextField(
            controller: controller,
            maxLines: 1,
            textAlignVertical: TextAlignVertical.center,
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

      await _pushToHistory(currentPdfBytes);
      _invalidateAllScanMetadata();

      setState(() {
        _currentPdfBytes = resultBytes;
        _pdfUpdateCounter++;
        _hasUnsavedChanges = true;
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
    final isRtlLang = isRtl(appLanguage.value);
    final isHe = appLanguage.value == 'he';
    final c = AppColors.of(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => AppBottomSheetShell(
        textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
        title: getStr('pdf_tools'),
        titleLeading: Icon(Icons.tune_rounded, color: c.brandPrimary),
        titleTrailing: ProBadge(isPro: isPro),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.layers_rounded, color: c.brandPrimary),
              title: Text(getStr('batch_sign_title')),
              subtitle: Text(isHe ? 'חתימה או ראשי תיבות בכל העמודים' : 'Apply signature or initials across pages'),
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
              leading: Icon(Icons.water_drop_outlined, color: c.brandPrimary),
              title: Text(getStr('add_watermark_title')),
              subtitle: Text(isHe ? 'הוספת סימן מים (סודי, טיוטה, נאמן למקור)' : 'Add custom watermark with opacity & angle'),
              onTap: () async {
                Navigator.pop(sheetContext);
                if (!isPro) {
                  PremiumPaywall.show(context);
                  return;
                }
                final result = await WatermarkEditorDialog.show(context, currentPdfBytes, _pdfViewerController.pageCount);
                if (result != null) {
                  await _pushToHistory(currentPdfBytes);
                  _invalidateAllScanMetadata();
                  setState(() {
                    _currentPdfBytes = result;
                    _pdfUpdateCounter++;
                    _hasUnsavedChanges = true;
                  });
                }
              },
            ),
            ListTile(
              leading: Icon(Icons.compress_rounded, color: c.brandPrimary),
              title: Text(getStr('pdf_compressor_title')),
              subtitle: Text(isHe ? 'דחיסה והקטנת גודל הקובץ (יעד מתחת ל-2MB)' : 'Reduce file size with target presets'),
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
                      initialFileName: _documentName,
                    ),
                  ),
                );
                if (result is Uint8List) {
                  await _pushToHistory(currentPdfBytes);
                  _invalidateAllScanMetadata();
                  setState(() {
                    _currentPdfBytes = result;
                    _pdfUpdateCounter++;
                    _hasUnsavedChanges = true;
                  });
                }
              },
            ),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: c.brandPrimary),
              title: Text(getStr('export_as_images')),
              subtitle: Text(isHe ? 'ייצוא עמודי המסמך לתמונות JPG' : 'Export document pages as high-quality JPGs'),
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
    final c = AppColors.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => AppBottomSheetShell(
        textDirection: isRtl(appLanguage.value) ? TextDirection.rtl : TextDirection.ltr,
        title: getStr('add_text_or_date'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.text_format_rounded, color: c.brandPrimary),
              title: Text(getStr('free_text')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _showTextInputDialog(
                  initialText: '',
                  title: getStr('free_text'),
                  isPrintedName: false,
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.date_range_outlined, color: c.brandPrimary),
              title: Text(getStr('current_date')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _showTextInputDialog(
                  initialText: _formatCurrentDate(),
                  title: getStr('current_date'),
                  isPrintedName: false,
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.badge_outlined, color: c.brandPrimary),
              title: Text(getStr('printed_name')),
              onTap: () async {
                Navigator.pop(sheetCtx);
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
      toolbarTop = activeSigTop - 58;
      if (toolbarTop < 10) {
        toolbarTop = activeSigTop + activeSigHeight + 14;
      }
      final double screenWidth = MediaQuery.of(context).size.width;
      const double toolbarEstimatedWidth = 216.0;
      toolbarLeft = (activeSigCenterX - toolbarEstimatedWidth / 2)
          .clamp(10.0, (screenWidth - toolbarEstimatedWidth - 10.0).clamp(10.0, double.infinity));
    }

    final isRtlLang = isRtl(appLanguage.value);
    final c = AppColors.of(context);
    final hasDirtyState = _signatureBytes != null || _hasUnsavedChanges;

    return PopScope(
      canPop: !_isProcessing && !hasDirtyState,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _isProcessing) return;
        final choice = await showDialog<String>(
          context: context,
          builder: (dlgCtx) => Directionality(
            textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
            child: AlertDialog(
              title: Text(getStr('unsaved_changes_title')),
              content: Text(getStr('unsaved_changes_desc')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dlgCtx, 'stay'),
                  child: Text(getStr('continue_editing')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dlgCtx, 'discard'),
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  child: Text(getStr('exit_without_saving')),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(dlgCtx, 'save'),
                  child: Text(getStr('save_and_exit')),
                ),
              ],
            ),
          ),
        );
        if (!mounted) return;
        if (choice == 'save') {
          if (_signatureBytes != null && _signatureImage != null) {
            await _confirmActiveSignaturePlacement();
          }
          await _saveToInternalArchive();
          if (mounted) Navigator.of(context).pop();
        } else if (choice == 'discard') {
          setState(() {
            _hasUnsavedChanges = false;
            _signatureBytes = null;
            _signatureImage = null;
          });
          Navigator.of(context).pop();
        }
      },
      child: Directionality(
        textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          appBar: AppBar(
            centerTitle: false,
            title: Tooltip(
              message: getStr('rename_document_tooltip'),
              child: InkWell(
                onTap: _promptAndRenameDocument,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _documentName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: RegExp(r'[\u0590-\u05FF]').hasMatch(_documentName)
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(Icons.edit_outlined, size: 15, color: c.textSecondary),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              if (_pdfHistoryPaths.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.undo_rounded),
                  onPressed: _undoLastSignature,
                  tooltip: getStr('undo_last'),
                ),
              ValueListenableBuilder<bool>(
                valueListenable: IapService.instance.isPro,
                builder: (builderContext, isProUnlocked, child) {
                  // Decision 1A: unlock Page Editor for scan/image documents created in this session
                  final bool canEditPages = isProUnlocked || widget.openedFromScanOrImage;
                  return IconButton(
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(Icons.auto_stories_outlined),
                        if (!canEditPages)
                          PositionedDirectional(
                            end: -4,
                            top: -4,
                            child: Container(
                              width: 11,
                              height: 11,
                              decoration: BoxDecoration(
                                color: c.proBg,
                                shape: BoxShape.circle,
                                border: Border.all(color: c.proText.withValues(alpha: 0.4), width: 0.6),
                              ),
                              child: Icon(Icons.lock_rounded, size: 6.5, color: c.proText),
                            ),
                          ),
                      ],
                    ),
                    onPressed: () {
                      if (canEditPages) {
                        _openPageEditor(context);
                      } else {
                        PremiumPaywall.show(context);
                      }
                    },
                    tooltip: getStr('page_editor_title'),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.rotate_right_rounded),
                onPressed: _rotateCurrentPage,
                tooltip: getStr('rotate_page'),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10, start: 4),
                child: Center(
                  child: Semantics(
                    identifier: 'finish_export_btn',
                    hint: getStr('a11y_finish_export_hint'),
                    button: true,
                    child: FilledButton(
                      onPressed: _isProcessing ? null : _openFinishExportSheet,
                      style: FilledButton.styleFrom(
                        backgroundColor: c.brandPrimary,
                        foregroundColor: c.onBrandPrimary,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        textStyle: const TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(getStr('finish')),
                    ),
                  ),
                ),
              ),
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
                        child: Semantics(
                          identifier: 'pdf_page_canvas',
                          label: _pdfPageSizes.isNotEmpty
                              ? getStr('page_indicator')
                                  .replaceAll('{current}', '$_currentPage')
                                  .replaceAll('{total}', '${_pdfPageSizes.length}')
                              : _documentName,
                          hint: _activeTool == EditTool.signature
                              ? (_signatureBytes == null
                                  ? getStr('a11y_canvas_tap_place_hint')
                                  : getStr('a11y_canvas_move_hint'))
                              : null,
                          // Non-competing Listener detects stationary 450ms long-press
                          // while letting SfPdfViewer handle scroll, pan, pinch-to-zoom,
                          // and double-tap zoom natively with zero gesture interference.
                          child: Listener(
                            behavior: HitTestBehavior.translucent,
                            onPointerDown: _onPdfPointerDown,
                            onPointerMove: _onPdfPointerMove,
                            onPointerUp: _onPdfPointerUp,
                            onPointerCancel: _onPdfPointerCancel,
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: SfPdfViewer.memory(
                                currentPdfBytes,
                                key: ValueKey('pdf_viewer_$_pdfUpdateCounter'),
                                controller: _pdfViewerController,
                                canShowScrollHead: false,
                                canShowScrollStatus: false,
                                pageLayoutMode: PdfPageLayoutMode.continuous,
                                pageSpacing: 12,
                                scrollDirection: PdfScrollDirection.vertical,
                                enableDoubleTapZooming: true,
                                maxZoomLevel: 6.0,
                                interactionMode: PdfInteractionMode.pan,
                                enableTextSelection: false,
                                enableDocumentLinkAnnotation: false,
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
                                    _zoomLevel = _pdfViewerController.zoomLevel > 0
                                        ? _pdfViewerController.zoomLevel
                                        : 1.0;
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
                                  final double prev = _zoomLevel;
                                  _zoomLevel = details.newZoomLevel;
                                  if (_signatureBytes != null ||
                                      (prev > 1.08) != (_zoomLevel > 1.08) ||
                                      _zoomLevel > 1.08) {
                                    setState(() {});
                                  }
                                },
                                onPageChanged: (PdfPageChangedDetails details) {
                                  if (_currentPage != details.newPageNumber) {
                                    setState(() {
                                      _currentPage = details.newPageNumber;
                                      _zoomLevel = _effectiveZoomLevel;
                                    });
                                  }
                                },
                              ),
                            ),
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
                            left: activeSigWidth - 12,
                            top: activeSigHeight - 12,
                            child: Semantics(
                              label: 'Resize signature',
                              button: true,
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
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: c.brandPrimary,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 2),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.22),
                                            blurRadius: 4,
                                            offset: const Offset(0, 1),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Floating Contextual Toolbar (Theme-aware)
              if (_signatureBytes != null && _signatureImage != null)
                Positioned(
                  left: toolbarLeft,
                  top: toolbarTop,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.4 : 0.14),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                      border: Border.all(color: c.border, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(Icons.delete_outline, color: c.danger, size: 20),
                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                          tooltip: getStr('delete_signature'),
                          onPressed: () {
                            setState(() {
                              _signatureBytes = null;
                              _signatureImage = null;
                              _signatureCaption = null;
                            });
                          },
                        ),
                        Container(height: 18, width: 1, color: c.border),
                        IconButton(
                          icon: Icon(Icons.closed_caption_outlined, color: c.brandPrimary, size: 20),
                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                          tooltip: getStr('edit_caption'),
                          onPressed: () async {
                            final newCaption = await _promptCaption(context, _signatureCaption ?? '');
                            if (newCaption != null) {
                              setState(() => _signatureCaption = newCaption);
                            }
                          },
                        ),
                        Container(height: 18, width: 1, color: c.border),
                        IconButton(
                          icon: Icon(Icons.rotate_right_rounded, color: c.brandPrimary, size: 20),
                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                          tooltip: getStr('rotate_90'),
                          onPressed: () {
                            setState(() {
                              _overlayRotation = (_overlayRotation + pi / 2) % (2 * pi);
                            });
                          },
                        ),
                        Container(height: 18, width: 1, color: c.border),
                        Semantics(
                          identifier: 'confirm_bake_signature_btn',
                          label: getStr('a11y_confirm_bake_signature'),
                          button: true,
                          child: IconButton(
                            icon: Icon(Icons.check_rounded, color: c.success, size: 22),
                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            tooltip: getStr('a11y_confirm_bake_signature'),
                            onPressed: _confirmActiveSignaturePlacement,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Decision D4A: Subtle one-time hint pill above page indicator & floating toolbar
              Positioned(
                bottom: 132,
                left: 16,
                right: 16,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: (_activeTool == EditTool.signature &&
                            _signatureBytes == null &&
                            !_hasDismissedTapHint &&
                            _hasTapPlaceSignature &&
                            !_isProcessing)
                        ? 1.0
                        : 0.0,
                    duration: const Duration(milliseconds: 220),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: c.surface.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: c.border, width: 1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.touch_app_outlined, size: 15, color: c.brandPrimary),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                getStr('tap_to_place_signature_hint'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: c.textSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Brief visual ripple feedback at the long-press placement point
              if (_longPressRipplePos != null)
                Positioned(
                  left: _longPressRipplePos!.dx - 24,
                  top: _longPressRipplePos!.dy - 24,
                  child: IgnorePointer(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.brandPrimary.withValues(alpha: 0.22),
                        border: Border.all(
                          color: c.brandPrimary,
                          width: 2.0,
                        ),
                      ),
                    ),
                  ),
                ),

              // Floating Page Number Indicator + Zoom Reset Pill (RTL-aware + tabular figures)
              if (_pdfPageSizes.isNotEmpty)
                PositionedDirectional(
                  bottom: 20 + (_activeTool == EditTool.pencil || _activeTool == EditTool.eraser ? 148 : 68),
                  start: 16,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827).withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          getStr('page_indicator')
                              .replaceAll('{current}', '$_currentPage')
                              .replaceAll('{total}', '${_pdfPageSizes.length}'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (_zoomLevel > 1.08) ...[
                        const SizedBox(width: 8),
                        Material(
                          color: const Color(0xFF111827).withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              _pdfViewerController.zoomLevel = 1.0;
                              setState(() => _zoomLevel = 1.0);
                            },
                            child: Tooltip(
                              message: getStr('reset_zoom'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.zoom_out_map_rounded, size: 14, color: Colors.white),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${_zoomLevel.toStringAsFixed(1)}x',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // Assistant Quick-Sign Approval Banner (Deep Link from Muse / External)
              if (_showAssistantBanner && widget.assistantRequest != null && _signatureBytes != null)
                Positioned(
                  top: 12,
                  left: 14,
                  right: 14,
                  child: Directionality(
                    textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      color: c.brandPrimary,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.draw_rounded, color: c.onBrandPrimary, size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    appLanguage.value == 'he'
                                        ? 'מוכן לחתימה (${widget.assistantRequest!.sourceLabel}) • ניתן להזיז ולשנות גודל'
                                        : 'Ready to sign (${widget.assistantRequest!.sourceLabel}) • Drag to adjust',
                                    style: TextStyle(
                                      color: c.onBrandPrimary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => setState(() => _showAssistantBanner = false),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(Icons.close, color: c.onBrandPrimary.withValues(alpha: 0.8), size: 18),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: c.success,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 42),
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
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: c.onBrandPrimary,
                                    side: BorderSide(color: c.onBrandPrimary.withValues(alpha: 0.5)),
                                    minimumSize: const Size(0, 42),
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
                AppLoadingOverlay(
                  message: _processingMessage.isNotEmpty ? _processingMessage : getStr('processing'),
                ),
            ],
          ),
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

  SignatureInkAnalysis? _cachedAnalysis;
  int _cachedLeft = -1;
  int _cachedTop = -1;
  int _cachedRight = -1;
  int _cachedBottom = -1;

  bool _isLoading = true;
  bool _isSaving = false;

  // Normalized Crop Bounding Box coordinates
  double cropLeft = 0.1;
  double cropTop = 0.1;
  double cropRight = 0.9;
  double cropBottom = 0.9;

  // Cleaning Settings: 0.0 is auto-calibrated baseline; slider only fine-tunes.
  double _fineTune = 0.0;
  String _inkColor = 'original'; // 'original', 'black', 'blue'

  int _activeCorner = -1; // 0: TL, 1: TR, 2: BL, 3: BR
  bool _isPanningBox = false;
  Offset _panStartNormalizedOffset = Offset.zero;

  bool _isProcessingPreview = false;
  bool _needsProcessAgain = false;

  SignatureInkColor _parseInkColor(String value) {
    switch (value) {
      case 'black':
        return SignatureInkColor.black;
      case 'blue':
        return SignatureInkColor.blue;
      default:
        return SignatureInkColor.original;
    }
  }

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
      imageOriginal.dispose();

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
      _cachedAnalysis = null;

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
    final int right = (cropRight * width).round().clamp(left, width - 1);
    final int bottom = (cropBottom * height).round().clamp(top, height - 1);

    final int croppedWidth = right - left + 1;
    final int croppedHeight = bottom - top + 1;

    if (croppedWidth <= 0 || croppedHeight <= 0) return;

    if (_cachedAnalysis == null ||
        _cachedLeft != left ||
        _cachedTop != top ||
        _cachedRight != right ||
        _cachedBottom != bottom) {
      _cachedAnalysis = SignatureCleaner.analyzeCroppedRgba(
        fullRgba: _previewRawPixels!,
        fullWidth: width,
        fullHeight: height,
        cropLeft: left,
        cropTop: top,
        cropRight: right,
        cropBottom: bottom,
        bgGridMaxDim: 160,
      );
      _cachedLeft = left;
      _cachedTop = top;
      _cachedRight = right;
      _cachedBottom = bottom;
    }

    final cleaned = SignatureCleaner.renderCleanedPixels(
      _cachedAnalysis!,
      fineTune: _fineTune,
      inkColor: _parseInkColor(_inkColor),
      autoTrim: false,
    );

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      cleaned.pixels,
      cleaned.width,
      cleaned.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final processedImg = await completer.future;

    if (mounted) {
      setState(() {
        _processedPreviewImage = processedImg;
      });
    } else {
      processedImg.dispose();
    }
  }

  Future<Uint8List> _processFullImage() async {
    final codec = await ui.instantiateImageCodec(widget.imageBytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;

    final int width = image.width;
    final int height = image.height;

    final ByteData? bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (bd == null) return widget.imageBytes;

    final Uint8List pixels = bd.buffer.asUint8List();

    final int left = (cropLeft * width).round().clamp(0, width - 1);
    final int top = (cropTop * height).round().clamp(0, height - 1);
    final int right = (cropRight * width).round().clamp(left, width - 1);
    final int bottom = (cropBottom * height).round().clamp(top, height - 1);

    final CleanedRgbaResult result = await compute(cleanSignatureRgbaIsolate, {
      'fullRgba': pixels,
      'fullWidth': width,
      'fullHeight': height,
      'cropLeft': left,
      'cropTop': top,
      'cropRight': right,
      'cropBottom': bottom,
      'fineTune': _fineTune,
      'inkColorIndex': _parseInkColor(_inkColor).index,
      'autoTrim': true,
      'bgGridMaxDim': 200,
    });

    if (result.width <= 0 || result.height <= 0) return widget.imageBytes;

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      result.pixels,
      result.width,
      result.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final croppedImage = await completer.future;

    try {
      final ByteData? pngData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);
      if (pngData == null) return widget.imageBytes;
      return pngData.buffer.asUint8List();
    } finally {
      croppedImage.dispose();
    }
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
    final c = AppColors.of(context);
    final isRtlLang = isRtl(appLanguage.value);
    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('crop_clean_title')),
          centerTitle: true,
          actions: [
            if (!_isLoading && !_isSaving)
              IconButton(
                icon: Icon(Icons.check_rounded, color: c.success, size: 28),
                onPressed: _onSave,
                tooltip: getStr('crop_clean_save_tooltip'),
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
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          color: Theme.of(context).colorScheme.surface,
                          child: LayoutBuilder(
                            builder: (context, bottomConstraints) {
                              final bool isShort = bottomConstraints.maxHeight < 250;
                              final controls = Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: isShort ? MainAxisSize.min : MainAxisSize.max,
                                children: [
                                  // 1. Ink color picker
                                  Text(
                                    getStr('select_ink_color'),
                                    style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      _inkColorButton(getStr('ink_original'), 'original'),
                                      const SizedBox(width: 8),
                                      _inkColorButton(getStr('ink_black'), 'black'),
                                      const SizedBox(width: 8),
                                      _inkColorButton(getStr('ink_blue'), 'blue'),
                                    ],
                                  ),
                                  SizedBox(height: isShort ? 8 : 10),
                                  // 2. Auto Fine-Tune Slider
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          getStr('cleanup_fine_tune'),
                                          style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _fineTune.abs() < 0.02 ? c.successSubtle : c.brandPrimarySubtle,
                                          borderRadius: BorderRadius.circular(AppRadius.chip),
                                        ),
                                        child: Text(
                                          _fineTune.abs() < 0.02
                                              ? getStr('cleanup_auto')
                                              : '${_fineTune > 0 ? '+' : ''}${(_fineTune * 100).round()}%',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: _fineTune.abs() < 0.02 ? c.success : c.brandPrimary,
                                          ),
                                        ),
                                      ),
                                      if (_fineTune.abs() >= 0.02)
                                        TextButton(
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(0, 30),
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            visualDensity: VisualDensity.compact,
                                          ),
                                          onPressed: () {
                                            setState(() => _fineTune = 0.0);
                                            _triggerPreviewUpdate();
                                          },
                                          child: Text(
                                            getStr('cleanup_reset_auto'),
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                    ],
                                  ),
                                  SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 4,
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                    ),
                                    child: Slider(
                                      value: _fineTune,
                                      min: -1.0,
                                      max: 1.0,
                                      onChanged: (val) {
                                        setState(() {
                                          _fineTune = val.abs() < 0.04 ? 0.0 : val;
                                        });
                                        _triggerPreviewUpdate();
                                      },
                                    ),
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        getStr('cleanup_keep_more_ink'),
                                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                                      ),
                                      Text(
                                        getStr('cleanup_cleaner_bg'),
                                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  // 3. Live Preview
                                  Text(
                                    getStr('preview_transparent'),
                                    style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
                                  ),
                                  const SizedBox(height: 6),
                                  if (isShort)
                                    SizedBox(
                                      height: 96,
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
                                    )
                                  else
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
                              );

                              if (isShort) {
                                return SingleChildScrollView(child: controls);
                              }
                              return controls;
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isSaving)
                    AppLoadingOverlay(message: getStr('saving_cleaning')),
                ],
              ),
        ),
      ),
    );
  }

  Widget _inkColorButton(String text, String value) {
    final isSelected = _inkColor == value;
    final c = AppColors.of(context);
    return Expanded(
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: isSelected ? c.brandPrimary : c.surfaceSubtle,
          foregroundColor: isSelected ? c.onBrandPrimary : c.textPrimary,
          elevation: 0,
          side: BorderSide(color: isSelected ? c.brandPrimary : c.border),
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
  final TextEditingController _searchController = TextEditingController();
  List<_ArchiveEntry> _allEntries = [];
  String _query = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    archiveRevision.addListener(_onArchiveChanged);
    _loadArchiveFiles();
  }

  @override
  void dispose() {
    archiveRevision.removeListener(_onArchiveChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onArchiveChanged() {
    if (mounted) _loadArchiveFiles();
  }

  Future<void> _loadArchiveFiles() async {
    setState(() => _isLoading = true);
    final entries = await _loadArchiveEntries();
    if (!mounted) return;
    setState(() {
      _allEntries = entries;
      _isLoading = false;
    });
  }

  List<_ArchiveEntry> get _filteredEntries {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _allEntries;
    return _allEntries.where((e) => e.displayName.toLowerCase().contains(q)).toList();
  }

  Future<void> _deleteFile(File file) async {
    final c = AppColors.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: isRtl(appLanguage.value) ? TextDirection.rtl : TextDirection.ltr,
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
              style: TextButton.styleFrom(foregroundColor: c.danger),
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
        archiveRevision.value++;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('delete_file_error')))),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final c = AppColors.of(context);
    final filtered = _filteredEntries;

    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('archive_title')),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: _isLoading
                  ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: const [
                        AppSkeletonCard(),
                        SizedBox(height: 10),
                        AppSkeletonCard(),
                        SizedBox(height: 10),
                        AppSkeletonCard(),
                      ],
                    )
                  : _allEntries.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: AppEmptyState(
                              icon: Icons.archive_outlined,
                              title: getStr('no_archived_files'),
                              subtitle: getStr('recent_empty_subtitle'),
                              primaryActionLabel: getStr('pick_first_doc'),
                              primaryActionIcon: Icons.upload_file_rounded,
                              onPrimaryAction: () => Navigator.of(context).pop(),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            // Decision 8C: Instant in-memory search
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                              child: TextField(
                                controller: _searchController,
                                onChanged: (val) => setState(() => _query = val),
                                decoration: InputDecoration(
                                  hintText: getStr('search_archive_hint'),
                                  prefixIcon: Icon(Icons.search_rounded, color: c.textSecondary),
                                  suffixIcon: _query.isNotEmpty
                                      ? IconButton(
                                          icon: Icon(Icons.close_rounded, color: c.textSecondary),
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() => _query = '');
                                          },
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            Expanded(
                              child: filtered.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: AppEmptyState(
                                          icon: Icons.search_off_rounded,
                                          title: getStr('no_search_results').replaceAll('{query}', _query.trim()),
                                          primaryActionLabel: getStr('clear_search'),
                                          primaryActionIcon: Icons.close_rounded,
                                          onPrimaryAction: () {
                                            _searchController.clear();
                                            setState(() => _query = '');
                                          },
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                                      itemBuilder: (context, index) {
                                        final entry = filtered[index];
                                        return AppDocumentCard(
                                          leading: PdfThumbnailWidget(pdfFile: entry.file),
                                          title: entry.displayName,
                                          subtitle: '\u200E${entry.dateStr}\u200E • \u200E${entry.sizeStr}\u200E',
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                icon: Icon(Icons.share_outlined, color: c.brandPrimary, size: 20),
                                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                                tooltip: getStr('share_document'),
                                                onPressed: () => Share.shareXFiles([
                                                  XFile(
                                                    entry.file.path,
                                                    mimeType: 'application/pdf',
                                                    name: entry.displayName,
                                                  ),
                                                ], subject: entry.displayName),
                                              ),
                                              IconButton(
                                                icon: Icon(Icons.delete_outline, color: c.danger, size: 20),
                                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                                tooltip: getStr('delete'),
                                                onPressed: () => _deleteFile(entry.file),
                                              ),
                                            ],
                                          ),
                                          onTap: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (context) => PdfReaderScreen(
                                                  file: entry.file,
                                                  displayName: entry.displayName,
                                                ),
                                              ),
                                            );
                                          },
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
    );
  }
}

class PdfReaderScreen extends StatefulWidget {
  final File file;
  final String displayName;

  const PdfReaderScreen({super.key, required this.file, required this.displayName});

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  late File _currentFile;
  late String _displayName;
  int _viewerRevision = 0;

  @override
  void initState() {
    super.initState();
    _currentFile = widget.file;
    _displayName = widget.displayName;
  }

  Future<void> _promptAndRename() async {
    final newBaseName = await showRenameDocumentDialog(
      context,
      currentName: _displayName,
    );
    if (newBaseName == null || !mounted) return;

    try {
      final parentDir = _currentFile.parent;
      final targetPath = await resolveUniqueArchiveFilePath(
        parentDir,
        newBaseName,
        currentPath: _currentFile.path,
      );
      if (targetPath != _currentFile.path && await _currentFile.exists()) {
        final renamedFile = await _currentFile.rename(targetPath);
        final updatedDisplay = getPdfDisplayName(renamedFile);
        archiveRevision.value++;
        if (!mounted) return;
        setState(() {
          _currentFile = renamedFile;
          _displayName = updatedDisplay;
          _viewerRevision++;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              getStr('rename_document_success')
                  .replaceAll('{name}', updatedDisplay),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error renaming archived PDF: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final c = AppColors.of(context);
    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Tooltip(
            message: getStr('rename_document_tooltip'),
            child: InkWell(
              onTap: _promptAndRename,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: RegExp(r'[\u0590-\u05FF]').hasMatch(_displayName)
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(Icons.edit_outlined, size: 15, color: c.textSecondary),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_document),
              tooltip: getStr('edit_sign'),
              onPressed: () async {
                try {
                  final bytes = await _currentFile.readAsBytes();
                  if (context.mounted) {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => EditorScreen(
                          pdfBytes: bytes,
                          pdfName: _displayName,
                          filePath: _currentFile.path,
                          onDocumentRenamed: (renamed) {
                            if (mounted) {
                              setState(() {
                                _currentFile = File(renamed.filePath);
                                _displayName = renamed.displayName;
                                _viewerRevision++;
                              });
                            }
                          },
                        ),
                      ),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error')))),
                    );
                  }
                }
              },
            ),
            IconButton(
              icon: const Icon(Icons.share_outlined),
              tooltip: getStr('share_document'),
              onPressed: () => Share.shareXFiles([
                XFile(
                  _currentFile.path,
                  mimeType: 'application/pdf',
                  name: _displayName,
                ),
              ], subject: _displayName),
            ),
          ],
        ),
        body: Directionality(
          textDirection: TextDirection.ltr,
          child: SfPdfViewer.file(
            _currentFile,
            key: ValueKey('reader_$_viewerRevision'),
            canShowScrollHead: true,
            canShowScrollStatus: false,
            scrollDirection: PdfScrollDirection.vertical,
            enableDoubleTapZooming: true,
            maxZoomLevel: 6.0,
            interactionMode: PdfInteractionMode.pan,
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
        ..color = const Color(0xFF2563EB) // Executive Ink blue guide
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

Widget _buildDefaultStarToggle({
  required BuildContext context,
  required String fileName,
  required bool isDefault,
  required bool showLabelWhenDefault,
}) {
  final c = AppColors.of(context);
  return Semantics(
    label: isDefault
        ? getStr('remove_default_signature')
        : getStr('set_as_default_signature'),
    button: true,
    toggled: isDefault,
    child: Tooltip(
      message: isDefault
          ? getStr('remove_default_signature')
          : getStr('set_as_default_signature'),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        onTap: () async {
          HapticFeedback.selectionClick();
          await AppSettings.setDefaultSignatureName(isDefault ? null : fileName);
        },
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          alignment: AlignmentDirectional.topStart,
          padding: const EdgeInsets.all(6),
          child: isDefault
              ? Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: showLabelWhenDefault ? 7 : 5,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.proBg,
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    border: Border.all(
                      color: c.proText.withValues(alpha: 0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star_rounded, size: 14, color: c.proText),
                      if (showLabelWhenDefault) ...[
                        const SizedBox(width: 3),
                        Text(
                          getStr('default_signature'),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: c.proText,
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              : Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                  ),
                  child: const Icon(
                    Icons.star_outline_rounded,
                    size: 16,
                    color: Color(0xFF64748B),
                  ),
                ),
        ),
      ),
    ),
  );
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
