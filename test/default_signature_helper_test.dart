import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/default_signature_helper.dart';

void main() {
  group('signatureBasename', () {
    test('extracts basename from Unix, Windows, and bare filenames', () {
      expect(signatureBasename('/data/user/0/app/signatures/sig_1_a.png'), 'sig_1_a.png');
      expect(signatureBasename(r'C:\Users\dev\signatures\sig_2_b.png'), 'sig_2_b.png');
      expect(signatureBasename('sig_3.png'), 'sig_3.png');
    });
  });

  group('sortSignaturesWithDefaultFirst', () {
    final f1 = File('/tmp/sig_1.png');
    final f2 = File('/tmp/sig_2.png');
    final f3 = File('/tmp/sig_3.png');

    test('moves matching default to index 0 and preserves order for others', () {
      final sorted = sortSignaturesWithDefaultFirst([f1, f2, f3], 'sig_3.png');
      expect(sorted.map((f) => f.path).toList(), [f3.path, f1.path, f2.path]);
    });

    test('returns copy unchanged when default is null, already first, or missing', () {
      expect(sortSignaturesWithDefaultFirst([f1, f2, f3], null).map((f) => f.path).toList(),
          [f1.path, f2.path, f3.path]);
      expect(sortSignaturesWithDefaultFirst([f1, f2, f3], 'sig_1.png').map((f) => f.path).toList(),
          [f1.path, f2.path, f3.path]);
      expect(sortSignaturesWithDefaultFirst([f1, f2, f3], 'deleted.png').map((f) => f.path).toList(),
          [f1.path, f2.path, f3.path]);
    });
  });

  group('resolveDefaultSignatureFile', () {
    final f1 = File('/tmp/sig_1.png');
    final f2 = File('/tmp/sig_2.png');

    test('prefers matching default, falls back to first, returns null when empty', () {
      expect(resolveDefaultSignatureFile([f1, f2], 'sig_2.png')?.path, f2.path);
      expect(resolveDefaultSignatureFile([f1, f2], 'missing.png')?.path, f1.path);
      expect(resolveDefaultSignatureFile([], 'sig_1.png'), isNull);
    });
  });

  group('resolveTapSignatureAction (Decision 1A)', () {
    final f1 = File('/tmp/sig_1.png');
    final f2 = File('/tmp/sig_2.png');

    test('returns openPicker when no signatures exist', () {
      final res = resolveTapSignatureAction(savedSignatures: [], defaultSignatureName: null);
      expect(res.type, TapSignatureActionType.openPicker);
      expect(res.file, isNull);
    });

    test('places default signature when it exists on disk', () {
      final res = resolveTapSignatureAction(
        savedSignatures: [f1, f2],
        defaultSignatureName: 'sig_2.png',
      );
      expect(res.type, TapSignatureActionType.placeFile);
      expect(res.file?.path, f2.path);
    });

    test('places single signature immediately even without explicit star', () {
      final res = resolveTapSignatureAction(
        savedSignatures: [f1],
        defaultSignatureName: null,
      );
      expect(res.type, TapSignatureActionType.placeFile);
      expect(res.file?.path, f1.path);
    });

    test('places single signature when previous default was deleted', () {
      final res = resolveTapSignatureAction(
        savedSignatures: [f1],
        defaultSignatureName: 'deleted.png',
      );
      expect(res.type, TapSignatureActionType.placeFile);
      expect(res.file?.path, f1.path);
    });

    test('opens picker when 2+ signatures exist and no valid default is set', () {
      expect(
        resolveTapSignatureAction(
          savedSignatures: [f1, f2],
          defaultSignatureName: null,
        ).type,
        TapSignatureActionType.openPicker,
      );
      expect(
        resolveTapSignatureAction(
          savedSignatures: [f1, f2],
          defaultSignatureName: 'deleted.png',
        ).type,
        TapSignatureActionType.openPicker,
      );
    });
  });
}
