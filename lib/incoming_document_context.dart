/// Metadata captured from an incoming Android `VIEW` / `EDIT` / `SEND` intent
/// so the Export sheet can offer round-trip save-back or share-back to the
/// originating app.
class IncomingDocumentContext {
  final String? sourceUri;
  final String? sourcePackage;
  final String? sourceAppLabel;
  final String? intentAction;
  final bool canWriteBack;
  final bool canShareBackToSource;
  final bool isOriginalPdf;

  const IncomingDocumentContext({
    this.sourceUri,
    this.sourcePackage,
    this.sourceAppLabel,
    this.intentAction,
    this.canWriteBack = false,
    this.canShareBackToSource = false,
    this.isOriginalPdf = true,
  });

  /// Safely builds context from the native `MethodChannel` map.
  /// Direct URI write-back is only enabled when the original incoming file was
  /// a PDF and the source provider reported write capability.
  factory IncomingDocumentContext.fromIntentMap(
    Map<dynamic, dynamic> map, {
    required bool isOriginalPdf,
  }) {
    final rawUri = map['sourceUri']?.toString().trim();
    final sourceUri = (rawUri != null && rawUri.isNotEmpty) ? rawUri : null;

    final rawPkg = map['sourcePackage']?.toString().trim();
    final sourcePackage = (rawPkg != null && rawPkg.isNotEmpty) ? rawPkg : null;

    final rawLabel = map['sourceAppLabel']?.toString().trim();
    final sourceAppLabel = (rawLabel != null && rawLabel.isNotEmpty) ? rawLabel : null;

    final rawAction = map['intentAction']?.toString().trim();
    final intentAction = (rawAction != null && rawAction.isNotEmpty) ? rawAction : null;

    final canWriteBack = isOriginalPdf && (map['canWriteBack'] == true) && sourceUri != null;
    final canShareBack = (map['canShareBackToSource'] == true) && sourcePackage != null;

    return IncomingDocumentContext(
      sourceUri: sourceUri,
      sourcePackage: sourcePackage,
      sourceAppLabel: sourceAppLabel,
      intentAction: intentAction,
      canWriteBack: canWriteBack,
      canShareBackToSource: canShareBack,
      isOriginalPdf: isOriginalPdf,
    );
  }

  /// Whether there is any meaningful round-trip target to surface in the UI.
  bool get hasRoundTripOption => canWriteBack || canShareBackToSource;
}
