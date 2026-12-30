import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/app_theme.dart';
import 'package:signature_addon/main.dart';
import 'package:signature_addon/page_editor.dart';
import 'package:signature_addon/pdf_editor_helpers.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

Uint8List _createSamplePdfBytes(int pageCount) {
  final doc = sf.PdfDocument();
  for (int i = 0; i < pageCount; i++) {
    doc.pages.add();
  }
  final bytes = Uint8List.fromList(doc.saveSync());
  doc.dispose();
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CRITICAL REGRESSION: PDF touch-to-page <-> overlay coordinate round-trip identity', () {
    void verifyRoundTrip({
      required String label,
      required Offset touchPos,
      required Size viewportSize,
      required List<Size> pageSizes,
      required List<int> pageRotations,
      required double zoomLevel,
      required Offset scrollOffset,
      required int expectedPageNumber,
    }) {
      final target = resolvePdfTouchToPage(
        localPosition: touchPos,
        viewportSize: viewportSize,
        pageSizes: pageSizes,
        pageRotations: pageRotations,
        zoomLevel: zoomLevel,
        scrollOffset: scrollOffset,
      );
      expect(target, isNotNull, reason: '$label: expected non-null touch target');
      expect(target!.pageNumber, expectedPageNumber, reason: '$label: wrong page');

      // Reconstruct the exact screen position where EditorScreen.build() places the floating signature
      final pageRect = computePageVisualRect(
        pageIndex: target.pageNumber - 1,
        viewportSize: viewportSize,
        pageSizes: pageSizes,
        pageRotations: pageRotations,
        zoomLevel: zoomLevel,
        scrollOffset: scrollOffset,
      );
      expect(pageRect, isNotNull);

      final reconstructedX = pageRect!.left + target.rx * pageRect.width;
      final reconstructedY = pageRect.top + target.ry * pageRect.height;

      expect(
        (reconstructedX - touchPos.dx).abs(),
        lessThan(0.01),
        reason: '$label: X drift exceeds 0.01px',
      );
      expect(
        (reconstructedY - touchPos.dy).abs(),
        lessThan(0.01),
        reason: '$label: Y drift exceeds 0.01px',
      );
    }

    test('single page 1.0x centered vertically matches to < 0.01px', () {
      verifyRoundTrip(
        label: 'single-page centered',
        touchPos: const Offset(310.5, 420.25), // right side (Hebrew signature line!)
        viewportSize: const Size(400, 800),
        pageSizes: const [Size(595, 842)],
        pageRotations: const [0],
        zoomLevel: 1.0,
        scrollOffset: Offset.zero,
        expectedPageNumber: 1,
      );
    });

    test('multi-page scrolled vertically resolves page 2 accurately', () {
      // Each A4 page on 400px viewport has height = 400 * (842/595) ≈ 566.05px + 12px spacing
      verifyRoundTrip(
        label: 'multi-page scrolled to page 2',
        touchPos: const Offset(295.0, 260.0),
        viewportSize: const Size(400, 700),
        pageSizes: const [Size(595, 842), Size(595, 842), Size(595, 842)],
        pageRotations: const [0, 0, 0],
        zoomLevel: 1.0,
        scrollOffset: const Offset(0, 620),
        expectedPageNumber: 2,
      );
    });

    test('zoomed 2.5x with horizontal & vertical pan preserves exact coordinate', () {
      verifyRoundTrip(
        label: 'zoomed 2.5x panned',
        touchPos: const Offset(185.0, 340.0),
        viewportSize: const Size(400, 700),
        pageSizes: const [Size(595, 842), Size(595, 842)],
        pageRotations: const [0, 0],
        zoomLevel: 2.5,
        scrollOffset: const Offset(110, 480),
        expectedPageNumber: 2,
      );
    });

    test('rotated 90° and 270° pages swap visual aspect ratio accurately', () {
      for (final rot in [0, 90, 180, 270]) {
        verifyRoundTrip(
          label: 'rotation $rot deg',
          touchPos: const Offset(220.0, 350.0),
          viewportSize: const Size(400, 700),
          pageSizes: const [Size(595, 842)],
          pageRotations: [rot],
          zoomLevel: 1.5,
          scrollOffset: const Offset(40, 20),
          expectedPageNumber: 1,
        );
      }
    });

    test('returns null safely for empty pages or touches outside viewport', () {
      expect(
        resolvePdfTouchToPage(
          localPosition: const Offset(100, 100),
          viewportSize: const Size(400, 700),
          pageSizes: const [],
          pageRotations: const [],
          zoomLevel: 1.0,
          scrollOffset: Offset.zero,
        ),
        isNull,
      );
      expect(
        resolvePdfTouchToPage(
          localPosition: const Offset(100, 10), // far above vertically centered short page
          viewportSize: const Size(400, 900),
          pageSizes: const [Size(842, 595)], // landscape: height ~282px centered at y=[309..591]
          pageRotations: const [0],
          zoomLevel: 1.0,
          scrollOffset: Offset.zero,
        ),
        isNull,
      );
    });
  });

  group('Document filename sanitization & collision-free archive path', () {
    test('sanitizes Hebrew/English names, illegal chars, duplicate .pdf, and empty input', () {
      expect(sanitizeDocumentBaseName('  חוזה שכירות.pdf  '), 'חוזה שכירות');
      expect(sanitizeDocumentBaseName('Contract.PDF.pdf'), 'Contract');
      expect(sanitizeDocumentBaseName('a/b\\c:d*e?f"g<h>i|j'), 'a b c d e f g h i j');
      expect(sanitizeDocumentBaseName('   ...  '), '');
      expect(ensurePdfExtension('הסכם עבודה'), 'הסכם עבודה.pdf');
      expect(ensurePdfExtension('report.pdf'), 'report.pdf');
      expect(ensurePdfExtension('   '), 'document.pdf');
    });

    test('resolveUniqueArchiveFilePath avoids overwriting existing archive files', () async {
      final tempDir = await Directory.systemTemp.createTemp('freesign_rename_test_');
      try {
        final p1 = await resolveUniqueArchiveFilePath(tempDir, 'חוזה');
        expect(p1.endsWith('חוזה.pdf'), isTrue);
        await File(p1).writeAsBytes([1, 2, 3]);

        // Re-renaming the same file to its own currentPath keeps the same path
        final samePath = await resolveUniqueArchiveFilePath(
          tempDir,
          'חוזה',
          currentPath: p1,
        );
        expect(samePath, p1);

        // Another file requesting the same name gets "חוזה (2).pdf"
        final p2 = await resolveUniqueArchiveFilePath(tempDir, 'חוזה');
        expect(p2.endsWith('חוזה (2).pdf'), isTrue);
        await File(p2).writeAsBytes([4, 5, 6]);

        final p3 = await resolveUniqueArchiveFilePath(tempDir, 'חוזה');
        expect(p3.endsWith('חוזה (3).pdf'), isTrue);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });

  group('DocumentRenameDialog widget tests', () {
    testWidgets('pre-fills base name without .pdf, validates empty, and returns Hebrew name', (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => const DocumentRenameDialog(
                      locale: 'he',
                      initialName: 'scan_12345.pdf',
                      title: 'שנה שם מסמך',
                      hint: 'הזן שם חדש למסמך',
                      emptyError: 'נא להזין שם תקין',
                      cancelLabel: 'ביטול',
                      saveLabel: 'שמור',
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Pre-filled without .pdf
      expect(find.text('scan_12345'), findsOneWidget);

      // Rejects empty name
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('שמור'));
      await tester.pump();
      expect(find.text('נא להזין שם תקין'), findsOneWidget);
      expect(result, isNull);

      // Accepts valid Hebrew name
      await tester.enterText(find.byType(TextField), 'חוזה דירה.pdf');
      await tester.tap(find.text('שמור'));
      await tester.pumpAndSettle();
      expect(result, 'חוזה דירה');
    });

    testWidgets('has zero overflow in landscape with keyboard open', (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(800, 360),
              viewInsets: EdgeInsets.only(bottom: 190),
            ),
            child: Scaffold(
              body: DocumentRenameDialog(
                locale: 'he',
                initialName: 'document.pdf',
                title: 'שנה שם מסמך',
                hint: 'הזן שם חדש למסמך',
                emptyError: 'נא להזין שם תקין',
                cancelLabel: 'ביטול',
                saveLabel: 'שמור',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('PageEditorScreen retroactive full-editing availability', () {
    testWidgets('shows crop/scan edit button for ALL existing PDF pages even without scan metadata', (tester) async {
      appLanguage.value = 'he';
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pdfBytes = _createSamplePdfBytes(2);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: PageEditorScreen(
            pdfBytes: pdfBytes,
            isPro: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      // Both pages must expose full scan/corner/filter edit icon alongside rotate & delete
      expect(find.byIcon(Icons.crop_rounded), findsNWidgets(2));
      expect(find.byIcon(Icons.rotate_left_rounded), findsNWidgets(2));
      expect(find.byIcon(Icons.rotate_right_rounded), findsNWidgets(2));
      expect(find.byIcon(Icons.delete_outline_rounded), findsNWidgets(2));
    });
  });
}
