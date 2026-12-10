import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../database/database_provider.dart';

/// FinFlow Pro subscriptions in the Play Console (Monetize → Products →
/// Subscriptions). Prices are set there: ₹149 a month, ₹999 a year.
const proMonthlyId = 'finflow_pro_monthly';
const proYearlyId = 'finflow_pro_yearly';
const proProductIds = {proMonthlyId, proYearlyId};

/// The bits of Google Play billing FinFlow uses; faked in tests.
abstract class StoreApi {
  Stream<List<PurchaseDetails>> get purchaseStream;
  Future<bool> isAvailable();
  Future<List<ProductDetails>> products(Set<String> ids);
  Future<bool> buy(ProductDetails product);
  Future<void> complete(PurchaseDetails purchase);

  /// Active purchases right now, or null when Play couldn't be asked
  /// (offline, not signed in to Play).
  Future<List<PurchaseDetails>?> activePurchases();
}

class PlayStoreApi implements StoreApi {
  InAppPurchase get _iap => InAppPurchase.instance;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<List<ProductDetails>> products(Set<String> ids) async {
    final response = await _iap.queryProductDetails(ids);
    return response.productDetails;
  }

  @override
  Future<bool> buy(ProductDetails product) => _iap.buyNonConsumable(
    purchaseParam: PurchaseParam(productDetails: product),
  );

  @override
  Future<void> complete(PurchaseDetails purchase) =>
      _iap.completePurchase(purchase);

  @override
  Future<List<PurchaseDetails>?> activePurchases() async {
    final android = _iap
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final response = await android.queryPastPurchases();
    if (response.error != null) return null;
    return response.pastPurchases;
  }
}

/// Whether [purchases] include an active FinFlow Pro subscription.
bool hasActivePro(Iterable<PurchaseDetails> purchases) => purchases.any(
  (p) =>
      proProductIds.contains(p.productID) &&
      (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored),
);

/// What the Pro screen shows.
class BillingState {
  const BillingState({
    this.available = false,
    this.products = const [],
    this.busy = false,
    this.message,
  });

  /// Google Play billing works on this phone.
  final bool available;

  /// Monthly then yearly, with Play's prices.
  final List<ProductDetails> products;
  final bool busy;
  final String? message;

  BillingState copyWith({
    bool? available,
    List<ProductDetails>? products,
    bool? busy,
    String? message,
    bool clearMessage = false,
  }) => BillingState(
    available: available ?? this.available,
    products: products ?? this.products,
    busy: busy ?? this.busy,
    message: clearMessage ? null : (message ?? this.message),
  );
}

/// FinFlow Pro from Google Play (step 8.1). Pro is on while Play reports an
/// active subscription: checked at every start (so it comes back after a
/// reinstall and goes away after a cancellation runs out) and on every
/// purchase. Offline, the last known state is kept. Purchases are
/// acknowledged, as Play refunds unacknowledged ones after 3 days.
///
/// Known risk (accepted for launch): the check runs on the phone, with no
/// server verification; fixed in P10.
class BillingController extends StateNotifier<BillingState> {
  BillingController(this._ref, this._store, {this.keepManualPro = kDebugMode})
    : super(const BillingState());

  final Ref _ref;
  final StoreApi _store;

  /// Debug builds keep the developer's manual Pro switch (Settings):
  /// billing then only ever turns Pro on.
  final bool keepManualPro;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _started = false;

  Future<void> _setPro(bool on) async {
    if (!on && keepManualPro) return;
    await _ref.read(appDatabaseProvider).setPro(on);
  }

  /// Listens for purchases and syncs Pro with Play. Safe to call again.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _sub = _store.purchaseStream.listen(
        _onPurchases,
        onError: (Object e) => debugPrint('Billing stream failed: $e'),
      );
      final available = await _store.isAvailable();
      if (!mounted) return;
      state = state.copyWith(available: available);
      if (!available) return;
      final active = await _store.activePurchases();
      if (active != null) {
        for (final p in active) {
          if (p.pendingCompletePurchase) await _store.complete(p);
        }
        await _setPro(hasActivePro(active));
      }
      final products = [...await _store.products(proProductIds)]
        ..sort((a, b) => a.rawPrice.compareTo(b.rawPrice));
      if (mounted) state = state.copyWith(products: products);
    } catch (e) {
      debugPrint('Billing not started: $e');
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (!proProductIds.contains(p.productID)) continue;
      switch (p.status) {
        case PurchaseStatus.pending:
          if (mounted) {
            state = state.copyWith(
              busy: true,
              message:
                  'Payment pending. Pro turns on when Google Play '
                  'confirms it.',
            );
          }
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          await _setPro(true);
          if (mounted) {
            state = state.copyWith(
              busy: false,
              message: 'Welcome to FinFlow Pro!',
            );
          }
        case PurchaseStatus.error:
          if (mounted) {
            state = state.copyWith(
              busy: false,
              message:
                  'The purchase didn\'t go through. Nothing was '
                  'charged.',
            );
          }
        case PurchaseStatus.canceled:
          if (mounted) state = state.copyWith(busy: false, clearMessage: true);
      }
      if (p.pendingCompletePurchase) {
        try {
          await _store.complete(p);
        } catch (e) {
          debugPrint('Billing acknowledge failed: $e');
        }
      }
    }
  }

  Future<void> buy(ProductDetails product) async {
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      final started = await _store.buy(product);
      if (!started && mounted) state = state.copyWith(busy: false);
    } catch (e) {
      debugPrint('Billing buy failed: $e');
      if (mounted) {
        state = state.copyWith(
          busy: false,
          message: 'Couldn\'t open Google Play. Try again.',
        );
      }
    }
  }

  /// "Restore purchases": asks Play again (after a reinstall or on a new
  /// phone signed in to the same Google account).
  Future<void> restore() async {
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      final active = await _store.activePurchases();
      if (active == null) {
        state = state.copyWith(
          busy: false,
          message: 'Couldn\'t reach Google Play. Check your connection.',
        );
        return;
      }
      final pro = hasActivePro(active);
      await _setPro(pro);
      if (mounted) {
        state = state.copyWith(
          busy: false,
          message: pro
              ? 'FinFlow Pro is active.'
              : 'No active FinFlow Pro subscription on this Google account.',
        );
      }
    } catch (e) {
      debugPrint('Billing restore failed: $e');
      if (mounted) state = state.copyWith(busy: false);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final storeApiProvider = Provider<StoreApi>((ref) => PlayStoreApi());

final billingProvider = StateNotifierProvider<BillingController, BillingState>(
  (ref) => BillingController(ref, ref.watch(storeApiProvider)),
);
