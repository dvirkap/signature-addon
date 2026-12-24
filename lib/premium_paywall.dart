import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'app_theme.dart';
import 'iap_service.dart';
import 'main.dart'; // appLanguage, getStr, isRtl
import 'ui_components.dart';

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
    IapService.instance.isPro.addListener(_onProStatusChanged);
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
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('purchase_success')),
          backgroundColor: AppColors.of(context).success,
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
          backgroundColor: AppColors.of(context).danger,
        ),
      );
    }
  }

  Future<void> _handleRestore() async {
    await IapService.instance.restorePurchases(silent: false);
    if (!mounted) return;

    final c = AppColors.of(context);
    if (IapService.instance.isPro.value) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('restore_success')),
          backgroundColor: c.success,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(getStr('restore_failed')),
          backgroundColor: c.proText,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtlLang = isRtl(appLanguage.value);
    final isHe = appLanguage.value == 'he';
    final c = AppColors.of(context);

    // 6 focused, grouped benefits (Dark mode removed — now free for all users)
    final benefits = <(IconData, String)>[
      (
        Icons.layers_rounded,
        isHe ? 'חתימה מרובת עמודים וראשי תיבות בלחיצה אחת' : 'Batch sign & initials across pages in one tap',
      ),
      (
        Icons.verified_outlined,
        isHe ? 'מחולל חותמות עסקיות מעוצבות עם תצוגה חיה' : 'Custom business stamp designer with live preview',
      ),
      (
        Icons.compress_rounded,
        isHe ? 'דחיסת PDF חכמה לפי יעד משקל (מתחת ל-2MB)' : 'Smart PDF compressor with target presets (<2MB)',
      ),
      (
        Icons.call_merge_rounded,
        isHe ? 'מיזוג קבצים, עריכת דפים והוספת סימן מים' : 'Merge PDFs, edit/reorder pages & add watermarks',
      ),
      (
        Icons.description_outlined,
        isHe ? 'המרת Word / Excel / תמונות ל-PDF וייצוא JPG' : 'Convert Word, Excel & images to PDF + JPG export',
      ),
      (
        Icons.gesture_rounded,
        isHe ? 'ציור חופשי, צ׳קבוקס, מחק חכם וסריקה מתקדמת' : 'Freehand drawing, checkmarks, smart eraser & scan filters',
      ),
    ];

    return AppBottomSheetShell(
      textDirection: isRtlLang ? TextDirection.rtl : TextDirection.ltr,
      isScrollable: true,
      maxHeightFraction: 0.85,
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                      minimumSize: const Size(double.infinity, 52),
                    ),
                    child: isLoading
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              color: c.onBrandPrimary,
                              strokeWidth: 2.2,
                            ),
                          )
                        : Text(buttonText),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              onPressed: _handleRestore,
              child: Text(
                getStr('restore_purchases'),
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Center(child: const ProBadge(isPro: false)),
          const SizedBox(height: 12),
          Text(
            getStr('pro_feature_title'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            getStr('pro_feature_desc'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              color: c.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          // Prominent trust pill from /office-hours
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.brandPrimarySubtle,
              borderRadius: BorderRadius.circular(AppRadius.control),
              border: Border.all(color: c.brandPrimary.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline_rounded, size: 15, color: c.brandPrimary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    getStr('trust_one_time_privacy'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.brandPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Divider(color: c.border, height: 1),
          const SizedBox(height: 10),
          for (final item in benefits)
            _buildBenefitItem(item.$1, item.$2, c),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildBenefitItem(IconData icon, String text, AppColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadius.chip),
              border: Border.all(color: c.border, width: 0.8),
            ),
            child: Icon(icon, color: c.brandPrimary, size: 17),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
