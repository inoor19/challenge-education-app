import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../core/api/api_client.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/models/api_models.dart';
import '../../../core/providers/api_provider.dart';
import '../services/iap_service.dart';

class PackageState {
  final List<QuestionPackage> packages;
  final bool isLoading;
  final bool isPurchasing;
  final String? error;
  final String? successMessage;
  final Map<String, ProductDetails> storeProducts;

  const PackageState({
    this.packages = const [],
    this.isLoading = false,
    this.isPurchasing = false,
    this.error,
    this.successMessage,
    this.storeProducts = const {},
  });

  PackageState copyWith({
    List<QuestionPackage>? packages,
    bool? isLoading,
    bool? isPurchasing,
    String? error,
    String? successMessage,
    bool clearMessages = false,
    Map<String, ProductDetails>? storeProducts,
  }) =>
      PackageState(
        packages: packages ?? this.packages,
        isLoading: isLoading ?? this.isLoading,
        isPurchasing: isPurchasing ?? this.isPurchasing,
        error: clearMessages ? null : error,
        successMessage: clearMessages ? null : successMessage,
        storeProducts: storeProducts ?? this.storeProducts,
      );

  /// The store's own localized, formatted price for [package] on [store]
  /// (e.g. "SAR 34.99"), if we've fetched it. Null on web/desktop, before
  /// the store has responded, or if the product isn't set up in the store
  /// yet - callers must keep a fallback for that.
  String? storePriceFor(QuestionPackage package, String store) {
    final productId = package.productIdForStore(store);
    if (productId == null) return null;
    return storeProducts[productId]?.price;
  }
}

class PackageNotifier extends StateNotifier<PackageState> {
  final ApiClient _api;
  final IapService _iap;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  final Map<String, QuestionPackage> _packagesByProductId = {};

  PackageNotifier(this._api, this._iap) : super(const PackageState()) {
    _purchaseSub = _iap.purchaseUpdates.listen(_handlePurchaseUpdates);
  }

  @override
  void dispose() {
    _purchaseSub?.cancel();
    super.dispose();
  }

  Future<void> loadPackages() async {
    state = state.copyWith(isLoading: true, clearMessages: true);
    try {
      final data = await _api.getPackages();
      final packages = data.map((j) => QuestionPackage.fromJson(j)).toList();
      _indexProducts(packages);
      state = state.copyWith(packages: packages, isLoading: false);
      unawaited(_loadStorePrices(packages));
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: AppError.message(
          e,
          fallback: 'تعذر تحميل الحزم. حاول مجدداً.',
        ),
      );
    }
  }

  /// Fetches the store's own price for every paid package so the UI can show
  /// what the store will actually charge instead of our database's price
  /// field. Best-effort: failures are swallowed since callers fall back to
  /// the database price when a store price isn't available.
  Future<void> _loadStorePrices(List<QuestionPackage> packages) async {
    final productIds = packages
        .where((p) => !p.isFree)
        .map((p) => p.productIdForStore(_iap.store))
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    if (productIds.isEmpty) return;

    final products = await _iap.loadProducts(productIds);
    if (products.isEmpty) return;

    state = state.copyWith(
      storeProducts: {...state.storeProducts, ...products},
    );
  }

  Future<void> buy(QuestionPackage package) async {
    if (package.isOwned || package.isFree) return;
    state = state.copyWith(isPurchasing: true, clearMessages: true);
    try {
      await _iap.buyPackage(package);
    } catch (e) {
      state = state.copyWith(
        isPurchasing: false,
        error: AppError.message(
          e,
          fallback: 'تعذر بدء عملية الشراء. حاول مجدداً.',
        ),
      );
    }
  }

  Future<void> restore() async {
    state = state.copyWith(isPurchasing: true, clearMessages: true);
    try {
      await _iap.restorePurchases();
      final restored = await _api.restorePurchases([]);
      final owned = (restored['owned_packages'] as List? ?? [])
          .map((j) => QuestionPackage.fromJson(j))
          .toList();
      _mergeOwned(owned);
      state = state.copyWith(
        isPurchasing: false,
        successMessage: 'تم طلب استعادة المشتريات.',
      );
    } catch (e) {
      state = state.copyWith(
        isPurchasing: false,
        error: AppError.message(
          e,
          fallback: 'تعذر استعادة المشتريات. حاول مجدداً.',
        ),
      );
    }
  }

  Future<void> _handlePurchaseUpdates(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      final package = _packagesByProductId[purchase.productID];
      if (package == null) continue;

      // Only mark the store transaction as delivered once we know it truly
      // was. For "purchased"/"restored" this stays false until our backend
      // confirms the receipt with Apple/Google below — completing (iOS) or
      // acknowledging (Android) a purchase we couldn't verify would silence
      // the store's own automatic refund protection for a purchase the user
      // paid for but never actually received the content for.
      var shouldComplete = true;

      if (purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored) {
        shouldComplete = false;
        try {
          final result = await _api.verifyPurchase(
            _iap.payloadForPurchase(package: package, purchase: purchase),
          );
          final owned = (result['owned_packages'] as List? ?? [])
              .map((j) => QuestionPackage.fromJson(j))
              .toList();
          _mergeOwned(owned);

          final purchaseInfo = result['purchase'] as Map<String, dynamic>?;
          final verifiedStatus = purchaseInfo?['status'] as String?;

          switch (verifiedStatus) {
            case 'verified':
              shouldComplete = true;
              state = state.copyWith(
                isPurchasing: false,
                successMessage: 'تم تفعيل الحزمة بنجاح.',
              );
              break;
            case 'pending':
              // Apple/Google side is still being confirmed (or our server
              // briefly failed to reach the store) - don't claim success.
              state = state.copyWith(
                isPurchasing: false,
                successMessage:
                    'تم استلام عملية الشراء وجاري تأكيدها، قد يستغرق ذلك بضع دقائق.',
              );
              break;
            default:
              state = state.copyWith(
                isPurchasing: false,
                error:
                    'تعذر تأكيد عملية الشراء. تواصل مع الدعم إذا استمرت المشكلة.',
              );
          }
        } catch (e) {
          state = state.copyWith(
            isPurchasing: false,
            error: AppError.message(
              e,
              fallback: 'تعذر التحقق من الشراء. حاول مجدداً.',
            ),
          );
        }
      } else if (purchase.status == PurchaseStatus.error) {
        state = state.copyWith(
          isPurchasing: false,
          error: 'فشلت عملية الشراء. حاول مجدداً أو تحقق من إعدادات المتجر.',
        );
      } else if (purchase.status == PurchaseStatus.canceled) {
        state = state.copyWith(isPurchasing: false);
      }

      if (shouldComplete) {
        await _iap.completePurchase(purchase);
      }
    }
  }

  void _indexProducts(List<QuestionPackage> packages) {
    _packagesByProductId.clear();
    for (final package in packages) {
      for (final store in ['android', 'ios']) {
        final productId = package.productIdForStore(store);
        if (productId != null && productId.isNotEmpty) {
          _packagesByProductId[productId] = package;
        }
      }
    }
  }

  void _mergeOwned(List<QuestionPackage> ownedPackages) {
    final ownedIds = ownedPackages.map((p) => p.id).toSet();
    final packages = state.packages
        .map((package) => ownedIds.contains(package.id)
            ? QuestionPackage(
                id: package.id,
                title: package.title,
                description: package.description,
                grade: package.grade,
                subject: package.subject,
                chapter: package.chapter,
                lesson: package.lesson,
                chapters: package.chapters,
                lessons: package.lessons,
                isFree: package.isFree,
                price: package.price,
                platformProductId: package.platformProductId,
                androidProductId: package.androidProductId,
                iosProductId: package.iosProductId,
                purchaseType: package.purchaseType,
                isActive: package.isActive,
                questionsCount: package.questionsCount,
                isOwned: true,
              )
            : package)
        .toList();
    _indexProducts(packages);
    state = state.copyWith(packages: packages);
  }
}

final iapServiceProvider = Provider<IapService>((ref) => IapService());

final packageProvider =
    StateNotifierProvider<PackageNotifier, PackageState>((ref) {
  return PackageNotifier(
    ref.watch(apiClientProvider),
    ref.watch(iapServiceProvider),
  );
});
