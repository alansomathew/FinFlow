import 'dart:async';

import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/database/database_provider.dart';
import 'package:finflow/src/features/auth/data/auth_repository.dart';
import 'package:finflow/src/services/billing_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'repository_test_helpers.dart';

PurchaseDetails _purchase(
  String product,
  PurchaseStatus status, {
  bool pending = false,
}) =>
    PurchaseDetails(
        purchaseID: 'p-$product',
        productID: product,
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: '',
          source: 'google_play',
        ),
        transactionDate: '0',
        status: status,
      )
      ..pendingCompletePurchase = pending;

class FakeStore implements StoreApi {
  final controller = StreamController<List<PurchaseDetails>>.broadcast();
  bool available = true;
  List<PurchaseDetails>? active = const [];
  final completed = <String>[];
  final bought = <String>[];

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<List<ProductDetails>> products(Set<String> ids) async => [
    ProductDetails(
      id: proYearlyId,
      title: 'Yearly',
      description: '',
      price: '₹999.00',
      rawPrice: 999,
      currencyCode: 'INR',
    ),
    ProductDetails(
      id: proMonthlyId,
      title: 'Monthly',
      description: '',
      price: '₹149.00',
      rawPrice: 149,
      currencyCode: 'INR',
    ),
  ];

  @override
  Future<bool> buy(ProductDetails product) async {
    bought.add(product.id);
    return true;
  }

  @override
  Future<void> complete(PurchaseDetails purchase) async =>
      completed.add(purchase.productID);

  @override
  Future<List<PurchaseDetails>?> activePurchases() async => active;
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late FakeStore store;

  setUp(() {
    db = makeTestDatabase();
    store = FakeStore();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authProvider.overrideWith((ref) => AuthNotifier.test(testGuest)),
        billingProvider.overrideWith(
          (ref) => BillingController(ref, store, keepManualPro: false),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<bool> isPro() async => (await db.watchLocalSettings().first).isPro;

  test('an active subscription turns Pro on and is acknowledged', () async {
    store.active = [
      _purchase(proYearlyId, PurchaseStatus.restored, pending: true),
    ];
    await container.read(billingProvider.notifier).start();
    expect(await isPro(), isTrue);
    expect(store.completed, [proYearlyId]);
    // Cheapest first.
    expect(
      container.read(billingProvider).products.map((p) => p.id),
      [proMonthlyId, proYearlyId],
    );
  });

  test('no active subscription turns Pro off (cancelled and expired)', () async {
    await db.setPro(true);
    store.active = const [];
    await container.read(billingProvider.notifier).start();
    expect(await isPro(), isFalse);
  });

  test('offline keeps the last known state', () async {
    await db.setPro(true);
    store.active = null;
    await container.read(billingProvider.notifier).start();
    expect(await isPro(), isTrue);
  });

  test('a purchase from the store turns Pro on', () async {
    await container.read(billingProvider.notifier).start();
    store.controller.add([
      _purchase(proMonthlyId, PurchaseStatus.purchased, pending: true),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await isPro(), isTrue);
    expect(store.completed, [proMonthlyId]);
    expect(container.read(billingProvider).message, contains('Welcome'));
  });

  test('other products are ignored', () {
    expect(hasActivePro([_purchase('coins', PurchaseStatus.purchased)]), isFalse);
    expect(hasActivePro([_purchase(proMonthlyId, PurchaseStatus.pending)]), isFalse);
  });
}
