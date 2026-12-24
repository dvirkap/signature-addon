import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'main.dart'; // For getStr, appLanguage, formatFileSize
import 'pdf_tools_service.dart';
import 'document_scan_editor.dart';
import 'office_conversion_service.dart';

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

  double _qualityFactor = 0.6; // Medium/Balanced default
  String _selectedPreset = 'balanced'; // 'high', 'balanced', 'max', 'target_2mb', 'target_5mb'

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
      double factor = _qualityFactor;
      if (_selectedPreset == 'high') factor = 0.85;
      if (_selectedPreset == 'balanced') factor = 0.60;
      if (_selectedPreset == 'max') factor = 0.25;
      if (_selectedPreset == 'target_2mb') factor = 0.35;
      if (_selectedPreset == 'target_5mb') factor = 0.55;

      final res = await PdfToolsService.compressPdf(_sourceBytes!, qualityFactor: factor);
      setState(() {
        _compressedBytes = res;
      });
    } catch (e) {
      debugPrint('Compression error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${getStr('error')}: $e'), backgroundColor: Colors.red),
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

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(getStr('pdf_compressor_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(width: 8),
              _buildProBadge(),
            ],
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. File Selector Card
              if (_sourceBytes == null)
                InkWell(
                  onTap: _pickFile,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.upload_file_rounded, color: Color(0xFF6366F1), size: 48),
                        const SizedBox(height: 12),
                        Text(
                          getStr('pick_pdf_to_compress'),
                          style: TextStyle(
                            color: theme.colorScheme.onSurface,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          getStr('supports_all_pdf'),
                          style: TextStyle(color: isDark ? Colors.grey : const Color(0xFF64748B), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFEF4444), size: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _fileName,
                              style: TextStyle(color: theme.colorScheme.onSurface, fontWeight: FontWeight.bold, fontSize: 14),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${getStr('original_size')}: ${formatFileSize(_sourceBytes!.length)}',
                              style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _pickFile,
                        icon: const Icon(Icons.refresh, color: Color(0xFF6366F1)),
                        tooltip: getStr('change_file'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 24),

              if (_sourceBytes != null) ...[
                // Compression Presets
                Text(
                  getStr('compression_level'),
                  style: TextStyle(
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 10),
                _buildPresetTile('balanced', getStr('preset_balanced'), getStr('preset_balanced_desc'), Icons.balance),
                const SizedBox(height: 8),
                _buildPresetTile('high', getStr('preset_high_quality'), getStr('preset_high_quality_desc'), Icons.high_quality),
                const SizedBox(height: 8),
                _buildPresetTile('max', getStr('preset_max_compress'), getStr('preset_max_compress_desc'), Icons.compress),
                const SizedBox(height: 8),
                _buildPresetTile('target_2mb', getStr('preset_target_2mb'), getStr('preset_target_2mb_desc'), Icons.gavel),
                const SizedBox(height: 8),
                _buildPresetTile('target_5mb', getStr('preset_target_5mb'), getStr('preset_target_5mb_desc'), Icons.email_outlined),
                const SizedBox(height: 24),

                // Compress Button
                ElevatedButton.icon(
                  onPressed: _isCompressing ? null : _compress,
                  icon: _isCompressing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.bolt),
                  label: Text(
                    _isCompressing ? getStr('compressing_document') : getStr('start_compression'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6366F1),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 3,
                  ),
                ),
              ],

              // Compression Result Card
              if (_compressedBytes != null && _sourceBytes != null) ...[
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF047857), Color(0xFF059669)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(color: const Color(0xFF10B981).withOpacity(0.35), blurRadius: 12, offset: const Offset(0, 4)),
                    ],
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.check_circle_outline, color: Colors.white, size: 44),
                      const SizedBox(height: 8),
                      Text(
                        getStr('compression_complete'),
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _buildStatColumn(getStr('before'), formatFileSize(_sourceBytes!.length)),
                          const Icon(Icons.arrow_forward, color: Colors.white70),
                          _buildStatColumn(getStr('after'), formatFileSize(_compressedBytes!.length)),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => Navigator.pop(context, _compressedBytes),
                              icon: const Icon(Icons.edit_document, color: Colors.white),
                              label: Text(getStr('open_in_editor'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Colors.white, width: 1.5),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _shareCompressed,
                              icon: const Icon(Icons.share),
                              label: Text(getStr('share'), style: const TextStyle(fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xFF047857),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                elevation: 2,
                              ),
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
    );
  }

  Widget _buildPresetTile(String id, String title, String subtitle, IconData icon) {
    final isSelected = _selectedPreset == id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: () => setState(() => _selectedPreset = id),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? const Color(0xFF334155) : const Color(0xFFEEF2FF))
              : (isDark ? const Color(0xFF1E293B) : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? const Color(0xFF6366F1) : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isSelected ? 1.5 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(color: const Color(0xFF6366F1).withOpacity(0.15), blurRadius: 6),
                ]
              : [],
        ),
        child: Row(
          children: [
            Icon(icon, color: isSelected ? const Color(0xFF6366F1) : (isDark ? Colors.grey : const Color(0xFF64748B)), size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isSelected
                          ? const Color(0xFF6366F1)
                          : (isDark ? Colors.white : const Color(0xFF0F172A)),
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected) const Icon(Icons.radio_button_checked, color: Color(0xFF6366F1), size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildStatColumn(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ],
    );
  }

  Widget _buildProBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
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
      setState(() {
        _selectedFiles.addAll(result.files);
      });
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
      if (mounted) {
        Navigator.pop(context, mergedBytes);
      }
    } catch (e) {
      debugPrint('Merge error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${getStr('error')}: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isMerging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(getStr('merge_pdfs_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(width: 8),
              _buildProBadge(),
            ],
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _pickPdfs,
                icon: const Icon(Icons.add_rounded),
                label: Text(getStr('add_pdf_files'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF6366F1),
                  side: const BorderSide(color: Color(0xFF6366F1), width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const SizedBox(height: 12),
              if (_selectedFiles.isNotEmpty)
                Text(
                  getStr('drag_to_reorder_hint'),
                  style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B), fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 12),
              Expanded(
                child: _selectedFiles.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.call_merge_rounded, size: 54, color: isDark ? Colors.grey[700] : Colors.grey[300]),
                            const SizedBox(height: 12),
                            Text(
                              getStr('select_at_least_2_pdfs'),
                              style: TextStyle(color: isDark ? Colors.grey : const Color(0xFF64748B), fontSize: 14),
                            ),
                          ],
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
                          return Container(
                            key: ValueKey('${file.path}_$index'),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1E293B) : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ListTile(
                              leading: const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFEF4444)),
                              title: Text(
                                file.name,
                                style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 14, fontWeight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                formatFileSize(file.size),
                                style: TextStyle(color: isDark ? Colors.grey : const Color(0xFF64748B), fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                    onPressed: () => setState(() => _selectedFiles.removeAt(index)),
                                  ),
                                  const Icon(Icons.drag_handle, color: Colors.grey),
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
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.call_merge),
                label: Text(
                  _isMerging ? getStr('merging_documents') : '${getStr('merge_and_open')} (${_selectedFiles.length})',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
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
  double _rotationAngle = -45;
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
      if (mounted) {
        Navigator.pop(context, resultBytes);
      }
    } catch (e) {
      debugPrint('Watermark error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${getStr('error')}: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    final presets = isRtl ? _presetsHe : _presetsEn;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.75,
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[700] : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.water_drop, color: Color(0xFF6366F1), size: 22),
                    const SizedBox(width: 8),
                    Text(
                      getStr('add_watermark_title'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close, color: theme.colorScheme.onSurface.withOpacity(0.7)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _textController,
                      style: TextStyle(color: theme.colorScheme.onSurface),
                      decoration: InputDecoration(
                        labelText: getStr('watermark_text_label'),
                        labelStyle: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                        filled: true,
                        fillColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: presets.map((p) {
                          return Padding(
                            padding: const EdgeInsets.only(left: 8.0),
                            child: ActionChip(
                              label: Text(
                                p,
                                style: TextStyle(
                                  color: isDark ? Colors.white : const Color(0xFF334155),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                              side: BorderSide(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              ),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              onPressed: () => setState(() => _textController.text = p),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '${getStr('opacity')}: ${(_opacity * 100).toInt()}%',
                      style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569), fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Slider(
                      value: _opacity,
                      min: 0.05,
                      max: 0.60,
                      activeColor: const Color(0xFF6366F1),
                      inactiveColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      onChanged: (v) => setState(() => _opacity = v),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${getStr('font_size')}: ${_fontSize.toInt()}',
                      style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569), fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Slider(
                      value: _fontSize,
                      min: 20,
                      max: 80,
                      activeColor: const Color(0xFF6366F1),
                      inactiveColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      onChanged: (v) => setState(() => _fontSize = v),
                    ),
                  ],
                ),
              ),
            ),
            ElevatedButton.icon(
              onPressed: _isApplying ? null : _applyWatermark,
              icon: _isApplying
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(
                _isApplying ? getStr('applying_watermark') : getStr('apply_watermark_to_all_pages'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6366F1),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 3,
              ),
            ),
          ],
        ),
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
  bool _isConverting = false;

  Future<void> _pickImages() async {
    final picker = ImagePicker();
    final List<XFile> picked = await picker.pickMultiImage();
    if (picked.isNotEmpty) {
      for (final xfile in picked) {
        final bytes = await xfile.readAsBytes();
        setState(() => _images.add(bytes));
      }
    }
  }

  Future<void> _editCropDeskew(int index) async {
    final dynamic result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DocumentScanEditorScreen(imageBytes: _images[index]),
      ),
    );
    if (result != null) {
      Uint8List? newBytes;
      if (result is ScanEditorResult) {
        newBytes = result.processedBytes;
      } else if (result is Uint8List) {
        newBytes = result;
      }
      if (newBytes != null) {
        setState(() {
          _images[index] = newBytes!;
        });
      }
    }
  }

  Future<void> _createPdfAndOpen() async {
    if (_images.isEmpty) return;
    setState(() => _isConverting = true);

    try {
      final pdfBytes = await PdfToolsService.imagesToPdf(_images);
      if (mounted) {
        Navigator.pop(context, pdfBytes);
      }
    } catch (e) {
      debugPrint('Images to PDF error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${getStr('error')}: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isConverting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(getStr('images_to_pdf_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(width: 8),
              _buildProBadge(),
            ],
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _pickImages,
                icon: const Icon(Icons.add_photo_alternate_rounded),
                label: Text(getStr('pick_images_from_gallery'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF6366F1),
                  side: const BorderSide(color: Color(0xFF6366F1), width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const SizedBox(height: 12),
              if (_images.isNotEmpty)
                Text(
                  getStr('tap_image_to_crop_deskew'),
                  style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B), fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 12),
              Expanded(
                child: _images.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.photo_library_outlined, size: 54, color: isDark ? Colors.grey[700] : Colors.grey[300]),
                            const SizedBox(height: 12),
                            Text(
                              getStr('no_images_selected'),
                              style: TextStyle(color: isDark ? Colors.grey : const Color(0xFF64748B), fontSize: 14),
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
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
                                  borderRadius: BorderRadius.circular(16),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Image.memory(_images[index], fit: BoxFit.cover),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.redAccent, size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    onPressed: () => setState(() => _images.removeAt(index)),
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 8,
                                left: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.75),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.crop_rotate, color: Color(0xFF818CF8), size: 14),
                                      const SizedBox(width: 4),
                                      Text(
                                        getStr('crop_deskew'),
                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _images.isEmpty || _isConverting ? null : _createPdfAndOpen,
                icon: _isConverting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded),
                label: Text(
                  _isConverting ? getStr('creating_pdf') : '${getStr('create_pdf_and_open')} (${_images.length})',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
    );
  }
}

// ==========================================
// 8. OFFICE (WORD/EXCEL) TO PDF CONVERTER SCREEN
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
      allowedExtensions: [
        'doc',
        'docx',
        'xls',
        'xlsx',
        'ppt',
        'pptx',
        'rtf',
        'odt',
        'ods',
      ],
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
      setState(() {
        _convertedPdfBytes = res;
      });
    } catch (e) {
      debugPrint('Office conversion error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$e'),
            backgroundColor: Colors.red.shade700,
            duration: const Duration(seconds: 5),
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
    final pdfFileName = '$baseName.pdf';
    final file = File('${tempDir.path}/$pdfFileName');
    await file.writeAsBytes(_convertedPdfBytes!);
    await Share.shareXFiles([XFile(file.path)], text: 'מסמך PDF שהומר מ-$_sourceFileName');
  }

  IconData _getFileIcon(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.xls') || lower.endsWith('.xlsx') || lower.endsWith('.ods')) {
      return Icons.table_chart_rounded;
    }
    if (lower.endsWith('.ppt') || lower.endsWith('.pptx')) {
      return Icons.slideshow_rounded;
    }
    return Icons.description_rounded;
  }

  Color _getFileColor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.xls') || lower.endsWith('.xlsx') || lower.endsWith('.ods')) {
      return const Color(0xFF10B981);
    }
    if (lower.endsWith('.ppt') || lower.endsWith('.pptx')) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFF2563EB);
  }

  @override
  Widget build(BuildContext context) {
    final isHe = appLanguage.value == 'he';
    return Directionality(
      textDirection: isHe ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(getStr('word_excel_to_pdf')),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        _sourceFileBytes != null ? _getFileIcon(_sourceFileName) : Icons.cloud_upload_outlined,
                        size: 56,
                        color: _sourceFileBytes != null ? _getFileColor(_sourceFileName) : const Color(0xFF6366F1),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _sourceFileBytes != null ? _sourceFileName : getStr('select_office_doc'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        textAlign: TextAlign.center,
                      ),
                      if (_sourceFileBytes != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          formatFileSize(_sourceFileSize),
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: _isConverting ? null : _pickOfficeFile,
                        icon: const Icon(Icons.file_open_rounded),
                        label: Text(_sourceFileBytes == null ? (isHe ? 'בחר קובץ Word / Excel' : 'Choose Document') : (isHe ? 'החלף קובץ' : 'Change Document')),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              if (_sourceFileBytes != null && _convertedPdfBytes == null) ...[
                ElevatedButton.icon(
                  onPressed: _isConverting ? null : _convertDocument,
                  icon: _isConverting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.picture_as_pdf_rounded),
                  label: Text(
                    _isConverting ? (isHe ? 'ממיר מסמך ל-PDF...' : 'Converting to PDF...') : (isHe ? 'המר עכשיו ל-PDF' : 'Convert to PDF Now'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ],
              if (_convertedPdfBytes != null) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF10B981).withOpacity(0.3)),
                  ),
                  child: Column(
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.check_circle, color: Color(0xFF10B981), size: 24),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'המסמך הומר בהצלחה ל-PDF!',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF065F46)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'גודל PDF שנוצר: ${formatFileSize(_convertedPdfBytes!.length)}',
                        style: const TextStyle(fontSize: 13, color: Color(0xFF047857)),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(context, _convertedPdfBytes);
                              },
                              icon: const Icon(Icons.draw_rounded),
                              label: const Text('פתח לחתימה בעורך', style: TextStyle(fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton.filledTonal(
                            onPressed: _shareConvertedPdf,
                            icon: const Icon(Icons.share_rounded),
                            tooltip: 'שתף PDF',
                            style: IconButton.styleFrom(
                              padding: const EdgeInsets.all(14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
    );
  }
}

