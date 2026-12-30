import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'app_theme.dart';
import 'document_scan_editor.dart';
import 'iap_service.dart';
import 'main.dart'; // getStr, appLanguage, isRtl, formatFileSize
import 'office_conversion_service.dart';
import 'page_editor.dart';
import 'pdf_tools_service.dart';
import 'ui_components.dart';

// ==========================================
// 1. PDF COMPRESSOR SCREEN
// ==========================================
class PdfCompressorScreen extends StatefulWidget {
  final Uint8List? initialPdfBytes;
  final String? initialFileName;

  const PdfCompressorScreen({
    super.key,
    this.initialPdfBytes,
    this.initialFileName,
  });

  @override
  State<PdfCompressorScreen> createState() => _PdfCompressorScreenState();
}

class _PdfCompressorScreenState extends State<PdfCompressorScreen> {
  Uint8List? _sourceBytes;
  String _fileName = '';
  Uint8List? _compressedBytes;
  bool _isCompressing = false;

  String _selectedPreset = 'balanced';

  @override
  void initState() {
    super.initState();
    if (widget.initialPdfBytes != null) {
      _sourceBytes = widget.initialPdfBytes;
      _fileName = widget.initialFileName ?? 'document.pdf';
    }
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      final bytes = await file.readAsBytes();
      setState(() {
        _sourceBytes = bytes;
        _fileName = result.files.single.name;
        _compressedBytes = null;
      });
    }
  }

  Future<void> _compress() async {
    if (_sourceBytes == null) return;
    setState(() => _isCompressing = true);

    try {
      double factor = 0.60;
      if (_selectedPreset == 'high') factor = 0.85;
      if (_selectedPreset == 'balanced') factor = 0.60;
      if (_selectedPreset == 'max') factor = 0.25;
      if (_selectedPreset == 'target_2mb') factor = 0.35;
      if (_selectedPreset == 'target_5mb') factor = 0.55;

      final res = await PdfToolsService.compressPdf(_sourceBytes!, qualityFactor: factor);
      if (mounted) setState(() => _compressedBytes = res);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error'))),
            backgroundColor: AppColors.of(context).danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCompressing = false);
    }
  }

  Future<void> _shareCompressed() async {
    if (_compressedBytes == null) return;
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/compressed_$_fileName');
    await file.writeAsBytes(_compressedBytes!);
    await Share.shareXFiles([XFile(file.path)], text: getStr('share_compressed_pdf'));
  }

  int _savingsPercent() {
    if (_sourceBytes == null || _compressedBytes == null || _sourceBytes!.isEmpty) return 0;
    final saved = _sourceBytes!.length - _compressedBytes!.length;
    if (saved <= 0) return 0;
    return ((saved / _sourceBytes!.length) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final c = AppColors.of(context);
    final savings = _savingsPercent();

    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  getStr('pdf_compressor_title'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              ProBadge(isPro: IapService.instance.isPro.value, compact: true),
            ],
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_sourceBytes == null)
                    AppEmptyState(
                      icon: Icons.upload_file_rounded,
                      title: getStr('pick_pdf_to_compress'),
                      subtitle: getStr('supports_all_pdf'),
                      primaryActionLabel: getStr('pick_pdf'),
                      primaryActionIcon: Icons.picture_as_pdf_rounded,
                      onPrimaryAction: _pickFile,
                    )
                  else
                    AppDocumentCard(
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.dangerSubtle,
                          borderRadius: BorderRadius.circular(AppRadius.control),
                        ),
                        child: Icon(Icons.picture_as_pdf_rounded, color: c.danger, size: 24),
                      ),
                      title: _fileName,
                      subtitle: '${getStr('original_size')}: ${formatFileSize(_sourceBytes!.length)}',
                      trailing: IconButton(
                        onPressed: _pickFile,
                        icon: Icon(Icons.refresh_rounded, color: c.brandPrimary),
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                        tooltip: getStr('change_file'),
                      ),
                    ),
                  const SizedBox(height: 24),

                  if (_sourceBytes != null) ...[
                    Text(
                      getStr('compression_level'),
                      style: TextStyle(color: c.textSecondary, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    _buildPresetTile('balanced', getStr('preset_balanced'), getStr('preset_balanced_desc'), Icons.balance_rounded),
                    const SizedBox(height: 8),
                    _buildPresetTile('high', getStr('preset_high_quality'), getStr('preset_high_quality_desc'), Icons.high_quality_outlined),
                    const SizedBox(height: 8),
                    _buildPresetTile('max', getStr('preset_max_compress'), getStr('preset_max_compress_desc'), Icons.compress_rounded),
                    const SizedBox(height: 8),
                    _buildPresetTile('target_2mb', getStr('preset_target_2mb'), getStr('preset_target_2mb_desc'), Icons.gavel_rounded),
                    const SizedBox(height: 8),
                    _buildPresetTile('target_5mb', getStr('preset_target_5mb'), getStr('preset_target_5mb_desc'), Icons.email_outlined),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: _isCompressing ? null : _compress,
                      icon: _isCompressing
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: c.onBrandPrimary, strokeWidth: 2),
                            )
                          : const Icon(Icons.bolt_rounded),
                      label: Text(_isCompressing ? getStr('compressing_document') : getStr('start_compression')),
                      style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                    ),
                  ],

                  if (_compressedBytes != null && _sourceBytes != null) ...[
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: c.successSubtle,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(color: c.success.withValues(alpha: 0.4), width: 1.2),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.check_circle_rounded, color: c.success, size: 28),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  getStr('compression_complete'),
                                  style: TextStyle(color: c.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (savings > 0) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: c.success,
                                    borderRadius: BorderRadius.circular(AppRadius.chip),
                                  ),
                                  child: Text(
                                    '-$savings%',
                                    style: TextStyle(
                                      color: Theme.of(context).brightness == Brightness.dark
                                          ? const Color(0xFF0B1120)
                                          : Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildStatColumn(getStr('before'), formatFileSize(_sourceBytes!.length), c),
                              Icon(Icons.arrow_forward_rounded, color: c.textSecondary),
                              _buildStatColumn(getStr('after'), formatFileSize(_compressedBytes!.length), c),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => Navigator.pop(context, _compressedBytes),
                                  icon: const Icon(Icons.edit_document, size: 18),
                                  label: Text(getStr('open_in_editor')),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: c.surface,
                                    foregroundColor: c.brandPrimary,
                                    side: BorderSide(color: c.brandPrimary.withValues(alpha: 0.4)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: _shareCompressed,
                                  icon: const Icon(Icons.share_rounded, size: 18),
                                  label: Text(getStr('share')),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPresetTile(String id, String title, String subtitle, IconData icon) {
    final isSelected = _selectedPreset == id;
    final c = AppColors.of(context);

    return Material(
      color: isSelected ? c.brandPrimarySubtle : c.surface,
      borderRadius: BorderRadius.circular(AppRadius.control),
      child: InkWell(
        onTap: () => setState(() => _selectedPreset = id),
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.control),
            border: Border.all(
              color: isSelected ? c.brandPrimary : c.border,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: isSelected ? c.brandPrimary : c.textSecondary, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: isSelected ? c.brandPrimary : c.textPrimary,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: isSelected ? c.brandPrimary : c.border,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatColumn(String label, String value, AppColors c) {
    return Column(
      children: [
        Text(label, style: TextStyle(color: c.textSecondary, fontSize: 12)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: c.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 16,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

// ==========================================
// 2. PDF MERGE SCREEN
// ==========================================
class PdfMergeScreen extends StatefulWidget {
  const PdfMergeScreen({super.key});

  @override
  State<PdfMergeScreen> createState() => _PdfMergeScreenState();
}

class _PdfMergeScreenState extends State<PdfMergeScreen> {
  final List<PlatformFile> _selectedFiles = [];
  bool _isMerging = false;

  Future<void> _pickPdfs() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      allowMultiple: true,
    );

    if (result != null) {
      setState(() => _selectedFiles.addAll(result.files));
    }
  }

  Future<void> _mergeAndOpen() async {
    if (_selectedFiles.length < 2) return;
    setState(() => _isMerging = true);

    try {
      final List<Uint8List> pdfList = [];
      for (final f in _selectedFiles) {
        if (f.path != null) {
          final bytes = await File(f.path!).readAsBytes();
          pdfList.add(bytes);
        }
      }

      final mergedBytes = await PdfToolsService.mergePdfs(pdfList);
      if (mounted) Navigator.pop(context, mergedBytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error'))),
            backgroundColor: AppColors.of(context).danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isMerging = false);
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
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  getStr('merge_pdfs_title'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              ProBadge(isPro: IapService.instance.isPro.value, compact: true),
            ],
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickPdfs,
                      icon: const Icon(Icons.add_rounded),
                      label: Text(getStr('add_pdf_files')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.brandPrimary,
                        side: BorderSide(color: c.brandPrimary, width: 1.2),
                        minimumSize: const Size(double.infinity, 50),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_selectedFiles.isNotEmpty)
                      Text(
                        getStr('drag_to_reorder_hint'),
                        style: TextStyle(color: c.textSecondary, fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: _selectedFiles.isEmpty
                          ? Center(
                              child: AppEmptyState(
                                icon: Icons.call_merge_rounded,
                                title: getStr('select_at_least_2_pdfs'),
                                primaryActionLabel: getStr('add_pdf_files'),
                                primaryActionIcon: Icons.add_rounded,
                                onPrimaryAction: _pickPdfs,
                              ),
                            )
                          : ReorderableListView.builder(
                              itemCount: _selectedFiles.length,
                              onReorder: (oldIndex, newIndex) {
                                setState(() {
                                  if (oldIndex < newIndex) newIndex -= 1;
                                  final item = _selectedFiles.removeAt(oldIndex);
                                  _selectedFiles.insert(newIndex, item);
                                });
                              },
                              itemBuilder: (context, index) {
                                final file = _selectedFiles[index];
                                return Padding(
                                  key: ValueKey('${file.path}_$index'),
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: AppDocumentCard(
                                    leading: Icon(Icons.picture_as_pdf_rounded, color: c.danger, size: 26),
                                    title: file.name,
                                    subtitle: formatFileSize(file.size),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: Icon(Icons.delete_outline, color: c.danger, size: 20),
                                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                          onPressed: () => setState(() => _selectedFiles.removeAt(index)),
                                        ),
                                        Icon(Icons.drag_handle_rounded, color: c.textSecondary),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _selectedFiles.length < 2 || _isMerging ? null : _mergeAndOpen,
                      icon: _isMerging
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: c.onBrandPrimary, strokeWidth: 2),
                            )
                          : const Icon(Icons.call_merge_rounded),
                      label: Text(
                        _isMerging
                            ? getStr('merging_documents')
                            : '${getStr('merge_and_open')} (${_selectedFiles.length})',
                      ),
                      style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                    ),
                    if (_selectedFiles.length == 1) ...[
                      const SizedBox(height: 8),
                      Text(
                        getStr('add_one_more_pdf_hint'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textSecondary, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// 3. WATERMARK EDITOR DIALOG
// ==========================================
class WatermarkEditorDialog extends StatefulWidget {
  final Uint8List pdfBytes;
  final int totalPages;

  const WatermarkEditorDialog({
    super.key,
    required this.pdfBytes,
    required this.totalPages,
  });

  static Future<Uint8List?> show(BuildContext context, Uint8List pdfBytes, int totalPages) {
    return showModalBottomSheet<Uint8List>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => WatermarkEditorDialog(
        pdfBytes: pdfBytes,
        totalPages: totalPages,
      ),
    );
  }

  @override
  State<WatermarkEditorDialog> createState() => _WatermarkEditorDialogState();
}

class _WatermarkEditorDialogState extends State<WatermarkEditorDialog> {
  final TextEditingController _textController = TextEditingController(text: 'סודי');
  double _opacity = 0.22;
  double _fontSize = 45;
  final double _rotationAngle = -45;
  bool _isApplying = false;

  final List<String> _presetsHe = ['סודי', 'טיוטה', 'העתק נאמן למקור', 'לשימוש פנימי בלבד', 'בוטל'];
  final List<String> _presetsEn = ['CONFIDENTIAL', 'DRAFT', 'ORIGINAL', 'INTERNAL ONLY', 'VOID'];

  @override
  void initState() {
    super.initState();
    if (appLanguage.value != 'he') {
      _textController.text = 'CONFIDENTIAL';
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _applyWatermark() async {
    if (_textController.text.trim().isEmpty) return;
    setState(() => _isApplying = true);

    try {
      final config = WatermarkConfig(
        text: _textController.text.trim(),
        opacity: _opacity,
        fontSize: _fontSize,
        rotationAngle: _rotationAngle,
      );
      final resultBytes = await PdfToolsService.applyWatermark(widget.pdfBytes, config);
      if (mounted) Navigator.pop(context, resultBytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error'))),
            backgroundColor: AppColors.of(context).danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final isHe = appLanguage.value == 'he';
    final presets = isHe ? _presetsHe : _presetsEn;
    final c = AppColors.of(context);

    return AppBottomSheetShell(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      title: getStr('add_watermark_title'),
      titleLeading: Icon(Icons.water_drop_outlined, color: c.brandPrimary, size: 22),
      titleTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ProBadge(isPro: IapService.instance.isPro.value, compact: true),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: Icon(Icons.close_rounded, color: c.textSecondary),
          ),
        ],
      ),
      isScrollable: true,
      maxHeightFraction: 0.78,
      footer: ElevatedButton.icon(
        onPressed: _isApplying ? null : _applyWatermark,
        icon: _isApplying
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(color: c.onBrandPrimary, strokeWidth: 2),
              )
            : const Icon(Icons.check_rounded),
        label: Text(_isApplying ? getStr('applying_watermark') : getStr('apply_watermark_to_all_pages')),
        style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _textController,
            style: TextStyle(color: c.textPrimary),
            decoration: InputDecoration(labelText: getStr('watermark_text_label')),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: presets.map((p) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ActionChip(
                    label: Text(
                      p,
                      style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600, fontSize: 12),
                    ),
                    backgroundColor: c.surfaceSubtle,
                    side: BorderSide(color: c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
                    onPressed: () => setState(() => _textController.text = p),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '${getStr('opacity')}: ${(_opacity * 100).toInt()}%',
            style: TextStyle(
              color: c.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Slider(
            value: _opacity,
            min: 0.05,
            max: 0.60,
            onChanged: (v) => setState(() => _opacity = v),
          ),
          const SizedBox(height: 8),
          Text(
            '${getStr('font_size')}: ${_fontSize.toInt()}',
            style: TextStyle(
              color: c.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Slider(
            value: _fontSize,
            min: 20,
            max: 80,
            onChanged: (v) => setState(() => _fontSize = v),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// 4. IMAGES TO PDF (WITH CROP & DESKEW)
// ==========================================
class ImagesToPdfScreen extends StatefulWidget {
  const ImagesToPdfScreen({super.key});

  @override
  State<ImagesToPdfScreen> createState() => _ImagesToPdfScreenState();
}

class _ImagesToPdfScreenState extends State<ImagesToPdfScreen> {
  final List<Uint8List> _images = [];
  final List<PageScanMetadata?> _scanMeta = [];
  bool _isConverting = false;

  Future<void> _pickImages() async {
    final picker = ImagePicker();
    final List<XFile> picked = await picker.pickMultiImage();
    if (picked.isNotEmpty) {
      for (final xfile in picked) {
        final bytes = await xfile.readAsBytes();
        setState(() {
          _images.add(bytes);
          _scanMeta.add(PageScanMetadata(
            originalBytes: bytes,
            corners: const [
              Offset(0.0, 0.0),
              Offset(1.0, 0.0),
              Offset(0.0, 1.0),
              Offset(1.0, 1.0),
            ],
            filter: 'original',
            rotation: 0,
          ));
        });
      }
    }
  }

  Future<void> _editCropDeskew(int index) async {
    final meta = index < _scanMeta.length ? _scanMeta[index] : null;
    final dynamic result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DocumentScanEditorScreen(
          imageBytes: meta?.originalBytes ?? _images[index],
          initialCorners: meta?.corners,
          initialFilter: meta?.filter,
          initialRotation: meta?.rotation,
        ),
      ),
    );
    if (result != null) {
      if (result is ScanEditorResult) {
        setState(() {
          _images[index] = result.processedBytes;
          _scanMeta[index] = PageScanMetadata(
            originalBytes: result.originalBytes,
            corners: result.corners,
            filter: result.filter,
            rotation: result.rotation,
          );
        });
      } else if (result is Uint8List) {
        setState(() => _images[index] = result);
      }
    }
  }

  Future<void> _createPdfAndOpen() async {
    if (_images.isEmpty) return;
    setState(() => _isConverting = true);

    try {
      final pdfBytes = await PdfToolsService.imagesToPdf(_images);
      if (mounted) {
        Navigator.pop(
          context,
          PageEditorResult(
            pdfBytes: pdfBytes,
            pageScanMetadata: List<PageScanMetadata?>.from(_scanMeta),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error'))),
            backgroundColor: AppColors.of(context).danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isConverting = false);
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
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  getStr('images_to_pdf_title'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              ProBadge(isPro: IapService.instance.isPro.value, compact: true),
            ],
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickImages,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(getStr('pick_images_from_gallery')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.brandPrimary,
                        side: BorderSide(color: c.brandPrimary, width: 1.2),
                        minimumSize: const Size(double.infinity, 50),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_images.isNotEmpty)
                      Text(
                        getStr('tap_image_to_crop_deskew'),
                        style: TextStyle(color: c.textSecondary, fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: _images.isEmpty
                          ? Center(
                              child: AppEmptyState(
                                icon: Icons.photo_library_outlined,
                                title: getStr('no_images_selected'),
                                primaryActionLabel: getStr('pick_images_from_gallery'),
                                primaryActionIcon: Icons.add_photo_alternate_outlined,
                                onPrimaryAction: _pickImages,
                              ),
                            )
                          : LayoutBuilder(
                              builder: (context, constraints) {
                                final crossAxisCount = constraints.maxWidth >= 900
                                    ? 4
                                    : (constraints.maxWidth >= 600 ? 3 : 2);
                                return GridView.builder(
                                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: crossAxisCount,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 0.75,
                                  ),
                                  itemCount: _images.length,
                                  itemBuilder: (context, index) {
                                    return Stack(
                                      children: [
                                        Positioned.fill(
                                          child: InkWell(
                                            onTap: () => _editCropDeskew(index),
                                            borderRadius: BorderRadius.circular(AppRadius.card),
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: c.surface,
                                                borderRadius: BorderRadius.circular(AppRadius.card),
                                                border: Border.all(color: c.border, width: 1),
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: Image.memory(_images[index], fit: BoxFit.cover),
                                            ),
                                          ),
                                        ),
                                        PositionedDirectional(
                                          top: 0,
                                          end: 0,
                                          child: IconButton(
                                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                            icon: Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.65),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(Icons.delete_outline, color: c.danger, size: 16),
                                            ),
                                            onPressed: () => setState(() {
                                              _images.removeAt(index);
                                              if (index < _scanMeta.length) {
                                                _scanMeta.removeAt(index);
                                              }
                                            }),
                                            tooltip: getStr('delete'),
                                          ),
                                        ),
                                        Positioned(
                                          bottom: 8,
                                          left: 8,
                                          right: 8,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF111827).withValues(alpha: 0.8),
                                              borderRadius: BorderRadius.circular(AppRadius.chip),
                                            ),
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                const Icon(Icons.crop_rotate, color: Colors.white, size: 14),
                                                const SizedBox(width: 4),
                                                Flexible(
                                                  child: Text(
                                                    getStr('crop_deskew'),
                                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _images.isEmpty || _isConverting ? null : _createPdfAndOpen,
                      icon: _isConverting
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: c.onBrandPrimary, strokeWidth: 2),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded),
                      label: Text(
                        _isConverting
                            ? getStr('creating_pdf')
                            : '${getStr('create_pdf_and_open')} (${_images.length})',
                      ),
                      style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// 5. OFFICE (WORD/EXCEL) TO PDF CONVERTER SCREEN
// ==========================================
class OfficeToPdfScreen extends StatefulWidget {
  const OfficeToPdfScreen({super.key});

  @override
  State<OfficeToPdfScreen> createState() => _OfficeToPdfScreenState();
}

class _OfficeToPdfScreenState extends State<OfficeToPdfScreen> {
  Uint8List? _sourceFileBytes;
  String _sourceFileName = '';
  int _sourceFileSize = 0;
  Uint8List? _convertedPdfBytes;
  bool _isConverting = false;

  Future<void> _pickOfficeFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'rtf', 'odt', 'ods'],
    );

    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      final bytes = await file.readAsBytes();
      setState(() {
        _sourceFileBytes = bytes;
        _sourceFileName = result.files.single.name;
        _sourceFileSize = bytes.length;
        _convertedPdfBytes = null;
      });
    }
  }

  Future<void> _convertDocument() async {
    if (_sourceFileBytes == null) return;
    setState(() => _isConverting = true);

    try {
      final res = await OfficeConversionService.convertOfficeToPdf(
        context: context,
        fileBytes: _sourceFileBytes!,
        fileName: _sourceFileName,
      );
      if (mounted) setState(() => _convertedPdfBytes = res);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e, fallbackMessage: getStr('generic_error'))),
            backgroundColor: AppColors.of(context).danger,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isConverting = false);
    }
  }

  Future<void> _shareConvertedPdf() async {
    if (_convertedPdfBytes == null) return;
    final tempDir = await getTemporaryDirectory();
    final dotIdx = _sourceFileName.lastIndexOf('.');
    final baseName = dotIdx != -1 ? _sourceFileName.substring(0, dotIdx) : _sourceFileName;
    final file = File('${tempDir.path}/$baseName.pdf');
    await file.writeAsBytes(_convertedPdfBytes!);
    await Share.shareXFiles([XFile(file.path)], text: '$baseName.pdf');
  }

  IconData _getFileIcon(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.xls') || lower.endsWith('.xlsx') || lower.endsWith('.ods')) {
      return Icons.table_chart_outlined;
    }
    if (lower.endsWith('.ppt') || lower.endsWith('.pptx')) {
      return Icons.slideshow_outlined;
    }
    return Icons.description_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final c = AppColors.of(context);

    return Directionality(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  getStr('word_excel_to_pdf'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              ProBadge(isPro: IapService.instance.isPro.value, compact: true),
            ],
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_sourceFileBytes == null)
                    AppEmptyState(
                      icon: Icons.description_outlined,
                      title: getStr('select_office_doc'),
                      subtitle: getStr('word_excel_to_pdf_desc'),
                      primaryActionLabel: getStr('choose_office_btn'),
                      primaryActionIcon: Icons.file_open_rounded,
                      onPrimaryAction: _pickOfficeFile,
                    )
                  else
                    AppDocumentCard(
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.brandPrimarySubtle,
                          borderRadius: BorderRadius.circular(AppRadius.control),
                        ),
                        child: Icon(_getFileIcon(_sourceFileName), color: c.brandPrimary, size: 24),
                      ),
                      title: _sourceFileName,
                      subtitle: formatFileSize(_sourceFileSize),
                      trailing: IconButton(
                        onPressed: _isConverting ? null : _pickOfficeFile,
                        icon: Icon(Icons.refresh_rounded, color: c.brandPrimary),
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                        tooltip: getStr('change_document'),
                      ),
                    ),
                  const SizedBox(height: 20),
                  if (_sourceFileBytes != null && _convertedPdfBytes == null)
                    ElevatedButton.icon(
                      onPressed: _isConverting ? null : _convertDocument,
                      icon: _isConverting
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: c.onBrandPrimary, strokeWidth: 2),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded),
                      label: Text(_isConverting ? getStr('converting_now_btn') : getStr('convert_now_btn')),
                      style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                    ),
                  if (_convertedPdfBytes != null) ...[
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: c.successSubtle,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(color: c.success.withValues(alpha: 0.4), width: 1.2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.check_circle_rounded, color: c.success, size: 26),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  getStr('office_converted_success'),
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.textPrimary),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${getStr('office_pdf_size')} ${formatFileSize(_convertedPdfBytes!.length)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.textSecondary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => Navigator.pop(context, _convertedPdfBytes),
                                  icon: const Icon(Icons.draw_rounded, size: 18),
                                  label: Text(getStr('open_to_sign')),
                                ),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton.icon(
                                onPressed: _shareConvertedPdf,
                                icon: const Icon(Icons.share_rounded, size: 18),
                                label: Text(getStr('share_pdf')),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: c.surface,
                                  minimumSize: const Size(0, 48),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
