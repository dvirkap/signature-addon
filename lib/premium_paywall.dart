import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'iap_service.dart';
import 'main.dart'; // To access appLanguage, getStr, and settings

class PremiumPaywall extends StatefulWidget {
  const PremiumPaywall({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const PremiumPaywall(),
    );
  }

  @override
  State<PremiumPaywall> createState() => _PremiumPaywallState();
}

class _PremiumPaywallState extends State<PremiumPaywall> {
  @override
  void initState() {
    super.initState();
    // Listen to changes in Pro status to dismiss paywall automatically if purchase finishes
    IapService.instance.isPro.addListener(_onProStatusChanged);
    // Attempt to load product details if not loaded yet
    if (IapService.instance.proProduct.value == null) {
      IapService.instance.loadProductDetails();
    }
  }

  @override
  void dispose() {
    IapService.instance.isPro.removeListener(_onProStatusChanged);
    super.dispose();
  }

  void _onProStatusChanged() {
    if (IapService.instance.isPro.value && mounted) {
      Navigator.pop(context); // Close paywall
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('purchase_success')),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _handleBuy() async {
    final success = await IapService.instance.buyPro();
    if (!success && mounted && !IapService.instance.isPro.value) {
      final errorMsg = IapService.instance.lastError.value ?? getStr('purchase_failed');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _handleRestore() async {
    final bool success = await IapService.instance.restorePurchases(silent: false);
    if (!mounted) return;

    if (IapService.instance.isPro.value) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('restore_success')),
          backgroundColor: Colors.green,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('restore_failed')),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = appLanguage.value == 'he';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textColor = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final subtitleColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final dividerColor = isDark ? const Color(0xFF334155) : const Color(0xFFEEF2F6);
    final iconColor = isDark ? const Color(0xFF818CF8) : const Color(0xFF6366F1);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle indicator
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[700] : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Header / Badge
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF6366F1).withOpacity(0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.star_rounded, color: Colors.white, size: 18),
                      SizedBox(width: 5),
                      Text(
                        'PRO',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Title
            Text(
              getStr('pro_feature_title'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 6),
            // Description
            Text(
              getStr('pro_feature_desc'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: subtitleColor,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 18),
            Divider(color: dividerColor),
            const SizedBox(height: 12),
            // Benefit Checkmarks
            _buildBenefitItem(Icons.dark_mode_outlined, getStr('pro_feature_dark_mode'), iconColor, textColor),
            _buildBenefitItem(Icons.auto_awesome, isRtl ? 'חתימה מרובת עמודים וראשי תיבות בלחיצה אחת' : 'Batch sign & initials on all pages', iconColor, textColor),
            _buildBenefitItem(Icons.verified_outlined, isRtl ? 'מחולל חותמות עסקיות מעוצבות עם לוגו' : 'Custom business stamp designer with live preview', iconColor, textColor),
            _buildBenefitItem(Icons.compress, isRtl ? 'דחיסת PDF חכמה לפי יעד משקל (מתחת ל-2MB)' : 'Smart PDF compressor (Target <2MB / email)', iconColor, textColor),
            _buildBenefitItem(Icons.call_merge, isRtl ? 'מיזוג מספר קבצים ופיצול עמודים' : 'Merge multiple PDFs & extract pages', iconColor, textColor),
            _buildBenefitItem(Icons.water_drop_outlined, isRtl ? 'הוספת סימני מים מותאמים אישית' : 'Custom watermark (opacity, angle, text)', iconColor, textColor),
            _buildBenefitItem(Icons.picture_as_pdf, isRtl ? 'המרת תמונות ל-PDF וייצוא דפים ל-JPG' : 'Convert images to PDF & export pages to JPG', iconColor, textColor),
            _buildBenefitItem(Icons.pages_outlined, isRtl ? 'עריכת דפי מסמך (סיבוב, מחיקה, הוספת דפים)' : 'Edit PDF pages (Rotate, delete, insert)', iconColor, textColor),
            _buildBenefitItem(Icons.camera_enhance_outlined, isRtl ? 'סריקת דפים מהמצלמה עם פילטרים מיוחדים' : 'Scan pages with B&W contrast filters', iconColor, textColor),
            _buildBenefitItem(Icons.gesture, isRtl ? 'ציור וסימון חופשי בשרבוט (בצבעים שונים)' : 'Draw & highlight freely with scribble (custom colors)', iconColor, textColor),
            _buildBenefitItem(Icons.cleaning_services, isRtl ? 'מחק מרובע ועגול ונעילת ציר אופקי' : 'Square & round eraser with horizontal axis lock', iconColor, textColor),
            const SizedBox(height: 18),
            Divider(color: dividerColor),
            const SizedBox(height: 16),
            // Upgrade button with loading & live product price
            ValueListenableBuilder<bool>(
              valueListenable: IapService.instance.isLoading,
              builder: (context, isLoading, _) {
                return ValueListenableBuilder<ProductDetails?>(
                  valueListenable: IapService.instance.proProduct,
                  builder: (context, product, _) {
                    final String buttonText = product != null
                        ? '${getStr('upgrade_to_pro')} • ${product.price}'
                        : getStr('upgrade_to_pro');

                    return ElevatedButton(
                      onPressed: isLoading ? null : _handleBuy,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: const Color(0xFF6366F1),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        elevation: 3,
                      ),
                      child: isLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : Text(
                              buttonText,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 10),
            // Restore purchases button
            Center(
              child: TextButton(
                onPressed: _handleRestore,
                child: Text(
                  getStr('restore_purchases'),
                  style: TextStyle(
                    color: subtitleColor,
                    fontSize: 13,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _buildBenefitItem(IconData icon, String text, Color iconColor, Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: textColor,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
