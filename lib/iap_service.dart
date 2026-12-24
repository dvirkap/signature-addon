import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'main.dart'; // To access AppSettings

class IapService {
  static final IapService instance = IapService._internal();

  IapService._internal();

  static const String proProductId = 'just_sign_pro_upgrade';

  /// Set to `true` for Closed Testing builds so every tester who opens the app
  /// automatically receives permanent Pro access persisted in `app_settings.json`.
  /// Flip to `false` when releasing to public Production — existing testers keep Pro forever.
  static const bool grantEarlyTesterPro = false;

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  final ValueNotifier<bool> isPro = ValueNotifier<bool>(false);
  final ValueNotifier<ProductDetails?> proProduct = ValueNotifier<ProductDetails?>(null);
  final ValueNotifier<bool> isLoading = ValueNotifier<bool>(false);
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  // Initialize IAP status and start listening to Google Play purchase stream
  Future<void> initialize() async {
    // 1. Load cached Pro status from local storage (and grant early-tester lifetime Pro when enabled)
    try {
      final settings = await AppSettings.readSettings();
      bool unlocked = (settings['is_pro'] == true) || (settings['early_tester_pro'] == true);
      if (grantEarlyTesterPro && !unlocked) {
        unlocked = true;
        await AppSettings.writeSetting('is_pro', true);
        await AppSettings.writeSetting('early_tester_pro', true);
        debugPrint('IAP: Early-tester lifetime Pro granted and persisted.');
      }
      isPro.value = unlocked;
      debugPrint('IAP: Loaded Pro status: ${isPro.value}');
    } catch (e) {
      if (grantEarlyTesterPro) {
        isPro.value = true;
      }
      debugPrint('IAP: Error reading cached settings: $e');
    }

    // 2. Listen to purchase stream
    _subscription = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onDone: () => _subscription?.cancel(),
      onError: (error) {
        debugPrint('IAP: Purchase stream error: $error');
        isLoading.value = false;
        lastError.value = error.toString();
      },
    );

    // 3. Verify store availability
    try {
      final isAvailable = await _iap.isAvailable();
      if (!isAvailable) {
        debugPrint('IAP: Store is currently not available');
        return;
      }

      // 4. Fetch product details from Google Play
      await loadProductDetails();

      // 5. Silent restore on launch (to keep status in sync across installs)
      await restorePurchases(silent: true);
    } catch (e) {
      debugPrint('IAP: Error during store initialization: $e');
    }
  }

  // Fetch product information (Price, Title, Currency) from Google Play Console
  Future<void> loadProductDetails() async {
    try {
      final ProductDetailsResponse response =
          await _iap.queryProductDetails({proProductId});

      if (response.error != null) {
        debugPrint('IAP: Query product error: ${response.error!.message}');
        return;
      }

      if (response.notFoundIDs.isNotEmpty) {
        debugPrint('IAP: Product ID not found in Google Play: ${response.notFoundIDs}');
      }

      if (response.productDetails.isNotEmpty) {
        proProduct.value = response.productDetails.first;
        debugPrint('IAP: Product loaded: ${proProduct.value?.title} (${proProduct.value?.price})');
      }
    } catch (e) {
      debugPrint('IAP: Error fetching product details: $e');
    }
  }

  // Handle updates emitted by Google Play Billing
  void _onPurchaseUpdate(List<PurchaseDetails> purchaseDetailsList) async {
    for (final purchase in purchaseDetailsList) {
      if (purchase.productID == proProductId) {
        debugPrint('IAP: Purchase status update: ${purchase.status}');
        switch (purchase.status) {
          case PurchaseStatus.purchased:
          case PurchaseStatus.restored:
            await _unlockPro();
            // Acknowledge the purchase with Google Play to prevent automatic refund
            if (purchase.pendingCompletePurchase) {
              await _iap.completePurchase(purchase);
            }
            isLoading.value = false;
            break;
          case PurchaseStatus.error:
            debugPrint('IAP: Purchase failed with error: ${purchase.error?.message}');
            lastError.value = purchase.error?.message;
            isLoading.value = false;
            break;
          case PurchaseStatus.canceled:
            debugPrint('IAP: Purchase cancelled by user');
            isLoading.value = false;
            break;
          case PurchaseStatus.pending:
            isLoading.value = true;
            break;
        }
      }
    }
  }

  // Unlock Pro status and persist to local storage
  Future<void> _unlockPro() async {
    isPro.value = true;
    await AppSettings.writeSetting('is_pro', true);
    debugPrint('IAP: Pro status unlocked and persisted.');
  }

  // Trigger Google Play native purchase sheet
  Future<bool> buyPro() async {
    try {
      if (proProduct.value == null) {
        isLoading.value = true;
        await loadProductDetails();
      }

      final product = proProduct.value;
      if (product == null) {
        isLoading.value = false;
        debugPrint('IAP: Cannot purchase, product details unavailable from Google Play.');
        return false;
      }

      isLoading.value = true;
      final PurchaseParam purchaseParam = PurchaseParam(productDetails: product);
      final bool started = await _iap.buyNonConsumable(purchaseParam: purchaseParam);
      if (!started) {
        isLoading.value = false;
      }
      return started;
    } catch (e) {
      isLoading.value = false;
      lastError.value = e.toString();
      debugPrint('IAP: Error triggering buyPro: $e');
      return false;
    }
  }

  // Restore previous purchases for user's Google account
  Future<bool> restorePurchases({bool silent = false}) async {
    try {
      if (!silent) {
        isLoading.value = true;
      }
      await _iap.restorePurchases();
      return true;
    } catch (e) {
      debugPrint('IAP: Error in restorePurchases: $e');
      if (!silent) {
        lastError.value = e.toString();
      }
      return false;
    } finally {
      if (!silent) {
        // Small delay to allow stream to update if any
        Future.delayed(const Duration(milliseconds: 800), () {
          isLoading.value = false;
        });
      }
    }
  }

  void dispose() {
    _subscription?.cancel();
  }
}

