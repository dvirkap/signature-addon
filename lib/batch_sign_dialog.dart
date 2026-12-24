import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'main.dart'; // For getStr, appLanguage, SignatureStorage, getSignatureLabel
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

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
    final isRtl = appLanguage.value == 'he';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.85,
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
            // Handle bar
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

            // Header with PRO badge
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome, color: Color(0xFF6366F1), size: 22),
                    const SizedBox(width: 8),
                    Text(
                      getStr('batch_sign_title'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'PRO',
                        style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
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
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFF6366F1)))
                  : _savedSignatures.isEmpty
                      ? Center(
                          child: Text(
                            getStr('no_saved_signatures_prompt'),
                            style: const TextStyle(color: Colors.grey),
                          ),
                        )
                      : SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. Signature Picker
                              _buildSectionTitle(getStr('select_signature_or_initials')),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 85,
                                child: ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _savedSignatures.length,
                                  itemBuilder: (context, index) {
                                    final file = _savedSignatures[index];
                                    final isSelected = _selectedFile?.path == file.path;
                                    return GestureDetector(
                                      onTap: () => _onSelectSignature(file),
                                      child: Container(
                                        width: 100,
                                        margin: const EdgeInsets.only(left: 8),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: isSelected ? const Color(0xFF6366F1) : const Color(0xFFE2E8F0),
                                            width: isSelected ? 2.5 : 1.2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: isSelected
                                                  ? const Color(0xFF6366F1).withOpacity(0.3)
                                                  : Colors.black.withOpacity(0.04),
                                              blurRadius: isSelected ? 8 : 4,
                                            ),
                                          ],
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
                              const SizedBox(height: 8),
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
                                activeColor: const Color(0xFF6366F1),
                                inactiveColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                label: '${(_relativeWidth * 100).toInt()}%',
                                onChanged: (v) => setState(() => _relativeWidth = v),
                              ),
                            ],
                          ),
                        ),
            ),

            const SizedBox(height: 12),
            ElevatedButton.icon(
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
              icon: const Icon(Icons.done_all),
              label: Text(
                getStr('apply_batch_sign'),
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

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(
        color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
    );
  }

  Widget _buildCornerChip(BatchPlacementCorner corner, String label) {
    final isSelected = _corner == corner;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: const Color(0xFF6366F1),
      backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
      side: BorderSide(
        color: isSelected
            ? const Color(0xFF6366F1)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : (isDark ? Colors.white70 : const Color(0xFF334155)),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (_) => setState(() => _corner = corner),
    );
  }

  Widget _buildRuleOption(BatchPageRule rule, String label) {
    final isSelected = _pageRule == rule;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: () => setState(() => _pageRule = rule),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 6.0),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? const Color(0xFF6366F1) : Colors.grey,
              size: 20,
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? (isDark ? Colors.white : const Color(0xFF0F172A))
                    : (isDark ? Colors.grey[400] : const Color(0xFF64748B)),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 14,
              ),
            ),
          ],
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: isDark ? Colors.grey : const Color(0xFF64748B), fontSize: 12)),
          Row(
            children: [
              IconButton(
                icon: Icon(Icons.remove, color: isDark ? Colors.white : const Color(0xFF0F172A), size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: value > min ? () => onChanged(value - 1) : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Text(
                  '$value',
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.add, color: isDark ? Colors.white : const Color(0xFF0F172A), size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: value < max ? () => onChanged(value + 1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
