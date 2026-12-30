import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'app_theme.dart';
import 'iap_service.dart';
import 'main.dart'; // For getStr, appLanguage, isRtl, SignatureStorage, getSignatureLabel
import 'signature_draw_screen.dart';
import 'ui_components.dart';

enum BatchPlacementCorner {
  bottomLeft,
  bottomRight,
  bottomCenter,
  topLeft,
  topRight,
}

enum BatchPageRule {
  allPages,
  excludeFirst,
  excludeLast,
  customRange,
}

class BatchSignConfig {
  final Uint8List signatureBytes;
  final BatchPlacementCorner corner;
  final BatchPageRule pageRule;
  final int totalPages;
  final int customStartPage;
  final int customEndPage;
  final double relativeWidth; // e.g. 0.15 for 15% width

  BatchSignConfig({
    required this.signatureBytes,
    required this.corner,
    required this.pageRule,
    required this.totalPages,
    this.customStartPage = 1,
    this.customEndPage = 1,
    this.relativeWidth = 0.15,
  });

  List<int> getTargetPages() {
    final List<int> pages = [];
    switch (pageRule) {
      case BatchPageRule.allPages:
        for (int i = 1; i <= totalPages; i++) {
          pages.add(i);
        }
        break;
      case BatchPageRule.excludeFirst:
        for (int i = 2; i <= totalPages; i++) {
          pages.add(i);
        }
        break;
      case BatchPageRule.excludeLast:
        for (int i = 1; i < totalPages; i++) {
          pages.add(i);
        }
        break;
      case BatchPageRule.customRange:
        final start = customStartPage.clamp(1, totalPages);
        final end = customEndPage.clamp(start, totalPages);
        for (int i = start; i <= end; i++) {
          pages.add(i);
        }
        break;
    }
    return pages;
  }
}

class BatchSignDialog extends StatefulWidget {
  final int totalPages;
  final Uint8List pdfBytes;

  const BatchSignDialog({
    super.key,
    required this.totalPages,
    required this.pdfBytes,
  });

  static Future<BatchSignConfig?> show(BuildContext context, int totalPages, Uint8List pdfBytes) {
    return showModalBottomSheet<BatchSignConfig>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => BatchSignDialog(
        totalPages: totalPages,
        pdfBytes: pdfBytes,
      ),
    );
  }

  @override
  State<BatchSignDialog> createState() => _BatchSignDialogState();
}

class _BatchSignDialogState extends State<BatchSignDialog> {
  List<File> _savedSignatures = [];
  File? _selectedFile;
  Uint8List? _selectedBytes;

  BatchPlacementCorner _corner = BatchPlacementCorner.bottomLeft;
  BatchPageRule _pageRule = BatchPageRule.allPages;
  double _relativeWidth = 0.16; // 16% width (ideal for initials)
  int _customStart = 1;
  int _customEnd = 1;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _customEnd = widget.totalPages;
    _loadSignatures();
  }

  Future<void> _loadSignatures() async {
    final list = await SignatureStorage.getSignatures();
    if (mounted) {
      setState(() {
        _savedSignatures = list;
        if (list.isNotEmpty) {
          _selectedFile = list.first;
        }
        _isLoading = false;
      });
      if (_selectedFile != null) {
        _selectedBytes = await _selectedFile!.readAsBytes();
      }
    }
  }

  Future<void> _onSelectSignature(File file) async {
    final bytes = await file.readAsBytes();
    setState(() {
      _selectedFile = file;
      _selectedBytes = bytes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final c = AppColors.of(context);

    return AppBottomSheetShell(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      title: getStr('batch_sign_title'),
      titleLeading: Icon(Icons.layers_rounded, color: c.brandPrimary, size: 22),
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
      maxHeightFraction: 0.85,
      footer: ElevatedButton.icon(
        onPressed: _selectedBytes == null
            ? null
            : () {
                final config = BatchSignConfig(
                  signatureBytes: _selectedBytes!,
                  corner: _corner,
                  pageRule: _pageRule,
                  totalPages: widget.totalPages,
                  customStartPage: _customStart,
                  customEndPage: _customEnd,
                  relativeWidth: _relativeWidth,
                );
                Navigator.pop(context, config);
              },
        icon: const Icon(Icons.done_all_rounded),
        label: Text(getStr('apply_batch_sign')),
        style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
      ),
      child: _isLoading
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator(color: c.brandPrimary)),
            )
          : _savedSignatures.isEmpty
              ? AppEmptyState(
                  icon: Icons.draw_outlined,
                  title: getStr('no_saved_signatures_prompt'),
                  subtitle: getStr('no_signatures_draw_cta'),
                  primaryActionLabel: getStr('draw_signature_cta'),
                  primaryActionIcon: Icons.draw_rounded,
                  onPrimaryAction: () async {
                    final processed = await Navigator.push<Uint8List>(
                      context,
                      MaterialPageRoute(builder: (context) => const SignatureDrawScreen()),
                    );
                    if (processed != null && mounted) {
                      await SignatureStorage.saveSignature(processed, process: false);
                      await _loadSignatures();
                    }
                  },
                  secondaryActionLabel: getStr('gallery'),
                  secondaryActionIcon: Icons.photo_library_outlined,
                  onSecondaryAction: () async {
                    final picker = ImagePicker();
                    final XFile? image = await picker.pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 2048,
                      maxHeight: 2048,
                    );
                    if (image != null) {
                      final bytes = await image.readAsBytes();
                      if (!context.mounted) return;
                      final processed = await Navigator.push<Uint8List>(
                        context,
                        MaterialPageRoute(
                          builder: (context) => SignatureCropEditorScreen(imageBytes: bytes),
                        ),
                      );
                      if (processed != null && mounted) {
                        await SignatureStorage.saveSignature(processed, process: false);
                        await _loadSignatures();
                      }
                    }
                  },
                  tertiaryActionLabel: getStr('camera'),
                  tertiaryActionIcon: Icons.camera_alt_outlined,
                  onTertiaryAction: () async {
                    final picker = ImagePicker();
                    final XFile? image = await picker.pickImage(
                      source: ImageSource.camera,
                      maxWidth: 2048,
                      maxHeight: 2048,
                    );
                    if (image != null) {
                      final bytes = await image.readAsBytes();
                      if (!context.mounted) return;
                      final processed = await Navigator.push<Uint8List>(
                        context,
                        MaterialPageRoute(
                          builder: (context) => SignatureCropEditorScreen(imageBytes: bytes),
                        ),
                      );
                      if (processed != null && mounted) {
                        await SignatureStorage.saveSignature(processed, process: false);
                        await _loadSignatures();
                      }
                    }
                  },
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Signature Picker
                    _buildSectionTitle(getStr('select_signature_or_initials')),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 86,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _savedSignatures.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final file = _savedSignatures[index];
                          final isSelected = _selectedFile?.path == file.path;
                          return InkWell(
                            onTap: () => _onSelectSignature(file),
                            borderRadius: BorderRadius.circular(AppRadius.control),
                            child: Container(
                              width: 104,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(AppRadius.control),
                                border: Border.all(
                                  color: isSelected ? c.brandPrimary : c.border,
                                  width: isSelected ? 2.5 : 1,
                                ),
                              ),
                              padding: const EdgeInsets.all(8),
                              child: Image.file(file, fit: BoxFit.contain),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 18),

                    // 2. Corner Placement
                    _buildSectionTitle(getStr('placement_position')),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildCornerChip(BatchPlacementCorner.bottomLeft, getStr('corner_bottom_left')),
                        _buildCornerChip(BatchPlacementCorner.bottomRight, getStr('corner_bottom_right')),
                        _buildCornerChip(BatchPlacementCorner.bottomCenter, getStr('corner_bottom_center')),
                        _buildCornerChip(BatchPlacementCorner.topLeft, getStr('corner_top_left')),
                        _buildCornerChip(BatchPlacementCorner.topRight, getStr('corner_top_right')),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // 3. Page Selection Rules
                    _buildSectionTitle(getStr('pages_to_sign')),
                    const SizedBox(height: 6),
                    _buildRuleOption(
                      BatchPageRule.allPages,
                      '${getStr('rule_all_pages')} (${widget.totalPages})',
                    ),
                    if (widget.totalPages > 1)
                      _buildRuleOption(
                        BatchPageRule.excludeFirst,
                        '${getStr('rule_exclude_first')} (2-${widget.totalPages})',
                      ),
                    if (widget.totalPages > 1)
                      _buildRuleOption(
                        BatchPageRule.excludeLast,
                        '${getStr('rule_exclude_last')} (1-${widget.totalPages - 1})',
                      ),
                    _buildRuleOption(
                      BatchPageRule.customRange,
                      getStr('rule_custom_range'),
                    ),

                    if (_pageRule == BatchPageRule.customRange) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _buildNumberPicker(
                              label: getStr('from_page'),
                              value: _customStart,
                              min: 1,
                              max: _customEnd,
                              onChanged: (v) => setState(() => _customStart = v),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _buildNumberPicker(
                              label: getStr('to_page'),
                              value: _customEnd,
                              min: _customStart,
                              max: widget.totalPages,
                              onChanged: (v) => setState(() => _customEnd = v),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),

                    // 4. Size slider
                    _buildSectionTitle('${getStr('signature_size')}: ${(_relativeWidth * 100).toInt()}%'),
                    Slider(
                      value: _relativeWidth,
                      min: 0.08,
                      max: 0.35,
                      divisions: 27,
                      label: '${(_relativeWidth * 100).toInt()}%',
                      onChanged: (v) => setState(() => _relativeWidth = v),
                    ),
                  ],
                ),
    );
  }

  Widget _buildSectionTitle(String title) {
    final c = AppColors.of(context);
    return Text(
      title,
      style: TextStyle(
        color: c.textSecondary,
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
    );
  }

  Widget _buildCornerChip(BatchPlacementCorner corner, String label) {
    final isSelected = _corner == corner;
    final c = AppColors.of(context);

    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: c.brandPrimary,
      backgroundColor: c.surfaceSubtle,
      side: BorderSide(color: isSelected ? c.brandPrimary : c.border),
      labelStyle: TextStyle(
        color: isSelected ? c.onBrandPrimary : c.textPrimary,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        fontSize: 12,
      ),
      onSelected: (_) => setState(() => _corner = corner),
    );
  }

  Widget _buildRuleOption(BatchPageRule rule, String label) {
    final isSelected = _pageRule == rule;
    final c = AppColors.of(context);

    return InkWell(
      onTap: () => setState(() => _pageRule = rule),
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            children: [
              Icon(
                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: isSelected ? c.brandPrimary : c.textSecondary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: isSelected ? c.textPrimary : c.textSecondary,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNumberPicker({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    final c = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: c.textSecondary, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(Icons.remove, color: c.textPrimary, size: 18),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: value > min ? () => onChanged(value - 1) : null,
              ),
              Text(
                '$value',
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              IconButton(
                icon: Icon(Icons.add, color: c.textPrimary, size: 18),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: value < max ? () => onChanged(value + 1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
