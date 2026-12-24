import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/incoming_document_context.dart';

void main() {
  group('IncomingDocumentContext.fromIntentMap', () {
    test('enables write-back for writable original PDF with sourceUri', () {
      final ctx = IncomingDocumentContext.fromIntentMap(
        {
          'sourceUri': 'content://com.google.android.apps.docs.storage/document/123',
          'sourcePackage': 'com.google.android.apps.docs',
          'sourceAppLabel': 'Drive',
          'intentAction': 'android.intent.action.EDIT',
          'canWriteBack': true,
          'canShareBackToSource': true,
        },
        isOriginalPdf: true,
      );

      expect(ctx.canWriteBack, isTrue);
      expect(ctx.canShareBackToSource, isTrue);
      expect(ctx.hasRoundTripOption, isTrue);
      expect(ctx.sourceAppLabel, 'Drive');
    });

    test('falls back to share-back for read-only WhatsApp PDF', () {
      final ctx = IncomingDocumentContext.fromIntentMap(
        {
          'sourceUri': 'content://com.whatsapp.provider.media/item/42',
          'sourcePackage': 'com.whatsapp',
          'sourceAppLabel': 'WhatsApp',
          'intentAction': 'android.intent.action.SEND',
          'canWriteBack': false,
          'canShareBackToSource': true,
        },
        isOriginalPdf: true,
      );

      expect(ctx.canWriteBack, isFalse);
      expect(ctx.canShareBackToSource, isTrue);
      expect(ctx.hasRoundTripOption, isTrue);
      expect(ctx.sourceAppLabel, 'WhatsApp');
    });

    test('disables write-back when incoming file was converted from non-PDF', () {
      final ctx = IncomingDocumentContext.fromIntentMap(
        {
          'sourceUri': 'content://com.example.docs/file.docx',
          'sourcePackage': 'com.example.docs',
          'sourceAppLabel': 'Docs',
          'intentAction': 'android.intent.action.EDIT',
          'canWriteBack': true,
          'canShareBackToSource': true,
        },
        isOriginalPdf: false,
      );

      expect(ctx.canWriteBack, isFalse);
      expect(ctx.canShareBackToSource, isTrue);
      expect(ctx.hasRoundTripOption, isTrue);
    });

    test('handles empty map gracefully without round-trip options', () {
      final ctx = IncomingDocumentContext.fromIntentMap({}, isOriginalPdf: true);

      expect(ctx.sourceUri, isNull);
      expect(ctx.sourcePackage, isNull);
      expect(ctx.canWriteBack, isFalse);
      expect(ctx.canShareBackToSource, isFalse);
      expect(ctx.hasRoundTripOption, isFalse);
    });
  });
}
