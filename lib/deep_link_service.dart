import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

/// Represents a structured local signing request delivered via `freesign://` deep link
/// (for example from Meta Muse or another AI assistant / external app).
class AssistantSignRequest {
  final Uri rawUri;
  final String? sourceUrl;
  final String fileName;
  final String pageSpec; // "last", "all", or 1-indexed integer string e.g. "1"
  final double rx; // 0.0 - 1.0 horizontal center
  final double ry; // 0.0 - 1.0 vertical center
  final double rw; // 0.05 - 0.8 relative width
  final String? signatureQuery;
  final bool includeDate;
  final String? caption;
  final String sourceLabel;

  const AssistantSignRequest({
    required this.rawUri,
    this.sourceUrl,
    required this.fileName,
    required this.pageSpec,
    required this.rx,
    required this.ry,
    required this.rw,
    this.signatureQuery,
    required this.includeDate,
    this.caption,
    required this.sourceLabel,
  });

  bool get isBatchAllPages => pageSpec.toLowerCase() == 'all';

  /// Parses a `freesign://sign?...` or `freesign://open?...` URI.
  /// Returns null if the URI scheme is not `freesign`.
  static AssistantSignRequest? fromUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'freesign') return null;

    final params = uri.queryParameters;

    // Only allow HTTPS remote URLs for security
    String? validatedUrl;
    final rawUrl = params['url']?.trim();
    if (rawUrl != null && rawUrl.isNotEmpty) {
      final parsedRemote = Uri.tryParse(rawUrl);
      if (parsedRemote != null &&
          parsedRemote.scheme.toLowerCase() == 'https' &&
          parsedRemote.host.isNotEmpty) {
        validatedUrl = rawUrl;
      }
    }

    // Determine filename
    String fileName = params['name']?.trim() ?? '';
    if (fileName.isEmpty && validatedUrl != null) {
      final remoteUri = Uri.tryParse(validatedUrl);
      if (remoteUri != null && remoteUri.pathSegments.isNotEmpty) {
        final lastSeg = Uri.decodeComponent(remoteUri.pathSegments.last);
        if (lastSeg.contains('.')) {
          fileName = lastSeg;
        }
      }
    }
    if (fileName.isEmpty) {
      fileName = 'document.pdf';
    }

    // Page target ("last", "all", or positive page number)
    String pageSpec = (params['page'] ?? 'last').trim().toLowerCase();
    if (pageSpec != 'last' && pageSpec != 'all') {
      final parsedPage = int.tryParse(pageSpec);
      if (parsedPage == null || parsedPage < 1) {
        pageSpec = 'last';
      } else {
        pageSpec = parsedPage.toString();
      }
    }

    // Named position presets (default: bottom-left for Hebrew RTL documents)
    double rx = 0.24;
    double ry = 0.84;
    final pos = (params['pos'] ?? 'bottom-left').trim().toLowerCase();
    switch (pos) {
      case 'bottom-right':
      case 'br':
        rx = 0.76;
        ry = 0.84;
        break;
      case 'bottom-center':
      case 'bc':
      case 'center-bottom':
        rx = 0.50;
        ry = 0.84;
        break;
      case 'top-left':
      case 'tl':
        rx = 0.24;
        ry = 0.16;
        break;
      case 'top-right':
      case 'tr':
        rx = 0.76;
        ry = 0.16;
        break;
      case 'center':
        rx = 0.50;
        ry = 0.50;
        break;
      case 'bottom-left':
      case 'bl':
      default:
        rx = 0.24;
        ry = 0.84;
        break;
    }

    // Explicit x / y override presets when provided
    final parsedX = double.tryParse(params['x'] ?? '');
    if (parsedX != null) {
      rx = parsedX.clamp(0.05, 0.95);
    }
    final parsedY = double.tryParse(params['y'] ?? '');
    if (parsedY != null) {
      ry = parsedY.clamp(0.05, 0.95);
    }

    // Relative signature width (default 0.26 of page width)
    double rw = 0.26;
    final parsedW = double.tryParse(params['w'] ?? '');
    if (parsedW != null) {
      rw = parsedW.clamp(0.08, 0.65);
    }

    final sigQuery = params['sig']?.trim();
    final dateParam = (params['date'] ?? '').trim().toLowerCase();
    final includeDate = dateParam == 'true' || dateParam == '1' || dateParam == 'yes';

    final rawCaption = params['caption']?.trim();
    final sourceLabel = (params['source']?.trim().isNotEmpty == true)
        ? params['source']!.trim()
        : 'Muse';

    return AssistantSignRequest(
      rawUri: uri,
      sourceUrl: validatedUrl,
      fileName: fileName,
      pageSpec: pageSpec,
      rx: rx,
      ry: ry,
      rw: rw,
      signatureQuery: (sigQuery != null && sigQuery.isNotEmpty) ? sigQuery : null,
      includeDate: includeDate,
      caption: (rawCaption != null && rawCaption.isNotEmpty) ? rawCaption : null,
      sourceLabel: sourceLabel,
    );
  }

  /// Resolves the 1-indexed target page for a document with [totalPages].
  int resolveTargetPage(int totalPages) {
    if (totalPages <= 1) return 1;
    if (pageSpec == 'last') return totalPages;
    if (pageSpec == 'all') return 1;
    final parsed = int.tryParse(pageSpec) ?? totalPages;
    return parsed.clamp(1, totalPages);
  }

  /// Builds the caption text to place under the signature, if requested.
  String? resolveCaption([DateTime? now]) {
    final parts = <String>[];
    if (caption != null && caption!.isNotEmpty) {
      parts.add(caption!);
    }
    if (includeDate) {
      final d = now ?? DateTime.now();
      final dd = d.day.toString().padLeft(2, '0');
      final mm = d.month.toString().padLeft(2, '0');
      parts.add('$dd/$mm/${d.year}');
    }
    if (parts.isEmpty) return null;
    return parts.join(' • ');
  }

  /// Extracts host name for safe display in the user confirmation dialog.
  String? get sourceHost {
    if (sourceUrl == null) return null;
    return Uri.tryParse(sourceUrl!)?.host;
  }
}

class DownloadedRemoteDocument {
  final Uint8List bytes;
  final String fileName;

  const DownloadedRemoteDocument({
    required this.bytes,
    required this.fileName,
  });
}

class DeepLinkService {
  static const int maxDownloadBytes = 30 * 1024 * 1024; // 30 MB safety limit
  static const Duration downloadTimeout = Duration(seconds: 25);

  /// Downloads a remote HTTPS document directly onto the user's device.
  static Future<DownloadedRemoteDocument> downloadDocument(
    String url, {
    String fallbackFileName = 'document.pdf',
  }) async {
    final uri = Uri.parse(url);
    if (uri.scheme.toLowerCase() != 'https') {
      throw Exception('רק קישורי HTTPS מאובטחים נתמכים להורדת מסמכים.');
    }

    final client = HttpClient()..connectionTimeout = downloadTimeout;
    try {
      final request = await client.getUrl(uri).timeout(downloadTimeout);
      request.followRedirects = true;
      request.maxRedirects = 5;
      final response = await request.close().timeout(downloadTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('שגיאה בהורדת המסמך (קוד ${response.statusCode}).');
      }

      if (response.contentLength > maxDownloadBytes) {
        throw Exception('הקובץ גדול מדי להורדה ישירה (מקסימום 30MB).');
      }

      final builder = BytesBuilder(copy: false);
      int total = 0;
      await for (final chunk in response.timeout(downloadTimeout)) {
        total += chunk.length;
        if (total > maxDownloadBytes) {
          throw Exception('הקובץ גדול מדי להורדה ישירה (מקסימום 30MB).');
        }
        builder.add(chunk);
      }

      String resolvedName = fallbackFileName;
      final disposition = response.headers.value('content-disposition');
      if (disposition != null) {
        final match = RegExp(r'''filename\*?=(?:UTF-8''|")?([^";\r\n]+)''', caseSensitive: false)
            .firstMatch(disposition);
        if (match != null && match.group(1) != null) {
          try {
            resolvedName = Uri.decodeComponent(match.group(1)!.trim().replaceAll('"', ''));
          } catch (_) {
            resolvedName = match.group(1)!.trim().replaceAll('"', '');
          }
        }
      }

      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        throw Exception('הקובץ שהורד ריק.');
      }

      debugPrint('DeepLinkService: Downloaded ${bytes.length} bytes as $resolvedName');
      return DownloadedRemoteDocument(bytes: bytes, fileName: resolvedName);
    } finally {
      client.close(force: true);
    }
  }
}
