import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/deep_link_service.dart';

void main() {
  group('AssistantSignRequest.fromUri', () {
    test('returns null for non-freesign schemes', () {
      expect(AssistantSignRequest.fromUri(Uri.parse('https://example.com/doc.pdf')), isNull);
      expect(AssistantSignRequest.fromUri(Uri.parse('file:///tmp/doc.pdf')), isNull);
    });

    test('parses defaults for minimal freesign://sign URI', () {
      final req = AssistantSignRequest.fromUri(Uri.parse('freesign://sign'));
      expect(req, isNotNull);
      expect(req!.sourceUrl, isNull);
      expect(req.fileName, 'document.pdf');
      expect(req.pageSpec, 'last');
      expect(req.resolveTargetPage(5), 5);
      expect(req.rx, closeTo(0.24, 0.001));
      expect(req.ry, closeTo(0.84, 0.001));
      expect(req.rw, closeTo(0.26, 0.001));
      expect(req.includeDate, isFalse);
      expect(req.sourceLabel, 'Muse');
    });

    test('parses HTTPS URL, position preset, date, caption, and signature query', () {
      final uri = Uri.parse(
        'freesign://sign?url=https%3A%2F%2Fexample.com%2Ffiles%2Fcontract.pdf&page=2&pos=bottom-right&w=0.3&sig=%D7%97%D7%AA%D7%99%D7%9E%D7%94&date=true&caption=%D7%93%D7%91%D7%99%D7%A8&source=Meta%20Muse',
      );
      final req = AssistantSignRequest.fromUri(uri);
      expect(req, isNotNull);
      expect(req!.sourceUrl, 'https://example.com/files/contract.pdf');
      expect(req.sourceHost, 'example.com');
      expect(req.fileName, 'contract.pdf');
      expect(req.pageSpec, '2');
      expect(req.resolveTargetPage(5), 2);
      expect(req.rx, closeTo(0.76, 0.001));
      expect(req.ry, closeTo(0.84, 0.001));
      expect(req.rw, closeTo(0.3, 0.001));
      expect(req.signatureQuery, 'חתימה');
      expect(req.includeDate, isTrue);
      expect(req.sourceLabel, 'Meta Muse');
      expect(req.resolveCaption(DateTime(2026, 12, 24)), 'דביר • 24/12/2026');
    });

    test('rejects insecure HTTP remote URLs', () {
      final uri = Uri.parse('freesign://sign?url=http%3A%2F%2Finsecure.example.com%2Fdoc.pdf');
      final req = AssistantSignRequest.fromUri(uri);
      expect(req, isNotNull);
      expect(req!.sourceUrl, isNull);
    });

    test('supports explicit x/y clamping and batch all-pages mode', () {
      final uri = Uri.parse('freesign://sign?page=all&x=1.5&y=-0.2&w=0.9');
      final req = AssistantSignRequest.fromUri(uri);
      expect(req, isNotNull);
      expect(req!.isBatchAllPages, isTrue);
      expect(req.rx, closeTo(0.95, 0.001));
      expect(req.ry, closeTo(0.05, 0.001));
      expect(req.rw, closeTo(0.65, 0.001));
    });
  });
}
