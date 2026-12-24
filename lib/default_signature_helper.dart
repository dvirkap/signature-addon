import 'dart:io';

/// Returns only the file name component across Unix and Windows paths so saved
/// default preferences stay resilient if the app sandbox path changes.
String signatureBasename(String path) {
  return path.split('/').last.split('\\').last;
}

/// Returns a new list with the matching default signature moved first while
/// preserving the original order for all remaining signatures.
List<File> sortSignaturesWithDefaultFirst(
  List<File> files,
  String? defaultSignatureName,
) {
  if (defaultSignatureName == null || defaultSignatureName.isEmpty || files.length <= 1) {
    return List<File>.from(files);
  }
  final defaultIndex = files.indexWhere(
    (f) => signatureBasename(f.path) == defaultSignatureName,
  );
  if (defaultIndex <= 0) {
    return List<File>.from(files);
  }
  final sorted = List<File>.from(files);
  final defaultFile = sorted.removeAt(defaultIndex);
  sorted.insert(0, defaultFile);
  return sorted;
}

/// Returns the default signature file when present on disk, otherwise falls
/// back to the first saved signature, or null if none exist.
File? resolveDefaultSignatureFile(
  List<File> savedSignatures,
  String? defaultSignatureName,
) {
  if (savedSignatures.isEmpty) return null;
  if (defaultSignatureName != null && defaultSignatureName.isNotEmpty) {
    for (final file in savedSignatures) {
      if (signatureBasename(file.path) == defaultSignatureName) {
        return file;
      }
    }
  }
  return savedSignatures.first;
}

enum TapSignatureActionType {
  placeFile,
  openPicker,
}

class TapSignatureResolution {
  final TapSignatureActionType type;
  final File? file;

  const TapSignatureResolution._(this.type, this.file);

  const TapSignatureResolution.placeFile(File file)
      : this._(TapSignatureActionType.placeFile, file);

  const TapSignatureResolution.openPicker()
      : this._(TapSignatureActionType.openPicker, null);
}

/// Smart tap-to-place decision (1A):
/// - Default star exists on disk -> place it immediately at the tap spot.
/// - No default, but exactly 1 saved signature -> place it immediately.
/// - 0 signatures or 2+ signatures without a default -> open picker sheet.
TapSignatureResolution resolveTapSignatureAction({
  required List<File> savedSignatures,
  required String? defaultSignatureName,
}) {
  if (savedSignatures.isEmpty) {
    return const TapSignatureResolution.openPicker();
  }

  if (defaultSignatureName != null && defaultSignatureName.isNotEmpty) {
    for (final file in savedSignatures) {
      if (signatureBasename(file.path) == defaultSignatureName) {
        return TapSignatureResolution.placeFile(file);
      }
    }
  }

  if (savedSignatures.length == 1) {
    return TapSignatureResolution.placeFile(savedSignatures.first);
  }

  return const TapSignatureResolution.openPicker();
}
