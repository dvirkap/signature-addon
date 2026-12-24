import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Service responsible for converting Word and Excel documents to PDF
/// 100% on-device (offline) with high-fidelity Hebrew RTL and font rendering.
class OfficeConversionService {
  static const List<String> supportedExtensions = [
    'doc',
    'docx',
    'xls',
    'xlsx',
    'rtf',
    'odt',
    'ods',
  ];

  /// Checks whether a given filename or path is an Office document supported for conversion
  static bool isOfficeFile(String fileNameOrPath) {
    final clean = fileNameOrPath.toLowerCase().split('?').first.split('#').first;
    final dotIndex = clean.lastIndexOf('.');
    if (dotIndex == -1) return false;
    final ext = clean.substring(dotIndex + 1);
    return supportedExtensions.contains(ext);
  }

  /// Converts office document bytes (Word/Excel) to PDF bytes 100% on-device
  static Future<Uint8List> convertOfficeToPdf({
    required Uint8List fileBytes,
    required String fileName,
    BuildContext? context,
  }) async {
    if (context != null && context.mounted) {
      final res = await showDialog<Uint8List>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => OfficeConversionDialog(
          fileBytes: fileBytes,
          fileName: fileName,
        ),
      );
      if (res != null) return res;
      throw Exception('המרת המסמך בוטלה או נכשלה.');
    } else {
      return _convertHeadless(fileBytes: fileBytes, fileName: fileName);
    }
  }

  static Future<Uint8List> _convertHeadless({
    required Uint8List fileBytes,
    required String fileName,
  }) async {
    final completer = Completer<Uint8List>();
    final buffer = StringBuffer();
    late final WebViewController controller;

    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setOnConsoleMessage((JavaScriptConsoleMessage msg) {
        debugPrint('JS [${msg.level.name}]: ${msg.message}');
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (WebResourceError error) {
            debugPrint('Converter Resource Error: ${error.errorCode} - ${error.description}');
          },
        ),
      )
      ..addJavaScriptChannel(
        'FlutterOfficeBridge',
        onMessageReceived: (JavaScriptMessage message) async {
          try {
            final data = jsonDecode(message.message) as Map<String, dynamic>;
            final status = data['status'] as String?;

            if (status == 'ready') {
              final base64Input = base64Encode(fileBytes);
              final safeFileName = fileName.replaceAll("'", "\\'");
              await controller.runJavaScript("window.initFileBuffer('$safeFileName');");
              const chunkSize = 64 * 1024;
              for (int i = 0; i < base64Input.length; i += chunkSize) {
                final end = (i + chunkSize < base64Input.length) ? i + chunkSize : base64Input.length;
                final chunk = base64Input.substring(i, end);
                await controller.runJavaScript("window.appendFileChunk('$chunk');");
              }
              await controller.runJavaScript("window.processBufferedFile();");
            } else if (status == 'chunk') {
              final chunk = data['chunk'] as String? ?? '';
              buffer.write(chunk);
            } else if (status == 'done') {
              final fullBase64 = buffer.toString();
              final pdfBytes = base64Decode(fullBase64);
              if (!completer.isCompleted) completer.complete(pdfBytes);
            } else if (status == 'error') {
              final err = data['error'] as String? ?? 'Unknown conversion error';
              if (!completer.isCompleted) completer.completeError(Exception('שגיאה בהמרת המסמך: $err'));
            }
          } catch (e) {
            if (!completer.isCompleted) completer.completeError(e);
          }
        },
      );

    if (controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      androidController.setAllowFileAccess(true);
      androidController.setAllowContentAccess(true);
    }

    controller.loadFlutterAsset('assets/www/converter_engine.html');

    return completer.future.timeout(
      const Duration(seconds: 45),
      onTimeout: () => throw Exception('המרת המסמך ארכה זמן רב מדי (Timeout).'),
    );
  }
}

/// Sleek animated modal dialog that handles on-device document conversion
class OfficeConversionDialog extends StatefulWidget {
  final Uint8List fileBytes;
  final String fileName;

  const OfficeConversionDialog({
    super.key,
    required this.fileBytes,
    required this.fileName,
  });

  @override
  State<OfficeConversionDialog> createState() => _OfficeConversionDialogState();
}

class _OfficeConversionDialogState extends State<OfficeConversionDialog> {
  late final WebViewController _controller;
  String _statusMessage = 'מכין מנוע המרה מקומי...';
  final StringBuffer _pdfBase64Buffer = StringBuffer();
  bool _hasStarted = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setOnConsoleMessage((JavaScriptConsoleMessage msg) {
        debugPrint('JS Converter [${msg.level.name}]: ${msg.message}');
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (WebResourceError error) {
            debugPrint('Converter Resource Error: ${error.errorCode} - ${error.description}');
          },
        ),
      )
      ..addJavaScriptChannel(
        'FlutterOfficeBridge',
        onMessageReceived: (JavaScriptMessage message) async {
          try {
            final data = jsonDecode(message.message) as Map<String, dynamic>;
            final status = data['status'] as String?;

            if (status == 'ready' && !_hasStarted) {
              _hasStarted = true;
              final base64Input = base64Encode(widget.fileBytes);
              final safeFileName = widget.fileName.replaceAll("'", "\\'");
              await _controller.runJavaScript("window.initFileBuffer('$safeFileName');");
              const chunkSize = 64 * 1024;
              for (int i = 0; i < base64Input.length; i += chunkSize) {
                final end = (i + chunkSize < base64Input.length) ? i + chunkSize : base64Input.length;
                final chunk = base64Input.substring(i, end);
                await _controller.runJavaScript("window.appendFileChunk('$chunk');");
              }
              await _controller.runJavaScript("window.processBufferedFile();");
            } else if (status == 'progress') {
              final msg = data['message'] as String? ?? 'מעבד מסמך...';
              if (mounted) {
                setState(() => _statusMessage = msg);
              }
            } else if (status == 'chunk') {
              final chunk = data['chunk'] as String? ?? '';
              _pdfBase64Buffer.write(chunk);
            } else if (status == 'done') {
              final fullBase64 = _pdfBase64Buffer.toString();
              final pdfBytes = base64Decode(fullBase64);
              if (mounted) {
                Navigator.of(context).pop(pdfBytes);
              }
            } else if (status == 'error') {
              final err = data['error'] as String? ?? 'שגיאה בהמרת המסמך';
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('שגיאה: $err'),
                    backgroundColor: Colors.red.shade700,
                  ),
                );
                Navigator.of(context).pop(null);
              }
            }
          } catch (e) {
            debugPrint('Error parsing converter message: $e');
          }
        },
      );

    if (_controller.platform is AndroidWebViewController) {
      final androidController = _controller.platform as AndroidWebViewController;
      androidController.setAllowFileAccess(true);
      androidController.setAllowContentAccess(true);
    }

    _controller.loadFlutterAsset('assets/www/converter_engine.html');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWord = widget.fileName.toLowerCase().endsWith('.docx') || widget.fileName.toLowerCase().endsWith('.doc');

    return PopScope(
      canPop: false,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Icon Header
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: (isWord ? const Color(0xFF2563EB) : const Color(0xFF10B981)).withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isWord ? Icons.description_rounded : Icons.table_chart_rounded,
                      color: isWord ? const Color(0xFF2563EB) : const Color(0xFF10B981),
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: 18),
                  
                  // Title
                  Text(
                    'ממיר ${isWord ? "Word" : "Excel"} ל-PDF',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  
                  // Subtitle
                  Text(
                    '100% מקומי במכשיר • ללא אינטרנט • פרטיות מלאה',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  
                  // Progress Bar
                  const LinearProgressIndicator(
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                    minHeight: 6,
                    backgroundColor: Color(0xFFE2E8F0),
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF6366F1)),
                  ),
                  const SizedBox(height: 16),
                  
                  // Status text
                  Text(
                    _statusMessage,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4F46E5),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            
            // Mounted offscreen with real A4 layout dimensions (850x1200) for full GPU & canvas rasterization
            Positioned(
              left: -99999,
              top: -99999,
              child: SizedBox(
                width: 850,
                height: 1200,
                child: WebViewWidget(controller: _controller),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
