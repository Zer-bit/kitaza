import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/data/models/access_grant.dart';
import 'package:kitaza_app/data/models/product.dart';
import 'package:kitaza_app/data/repositories/product_repository.dart';
import 'package:kitaza_app/features/authentication/auth_controller.dart';
import 'package:kitaza_app/features/products/product_editor_screen.dart';
import 'package:kitaza_app/features/products/widgets/product_tile.dart';
import 'package:kitaza_app/features/sales/record_sale_screen.dart';
import 'package:kitaza_app/features/sales/sale_cart_controller.dart';
import 'package:kitaza_app/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';
import '../../support/localized.dart';
import '../../support/team_fakes.dart';

/// Phase 11.4: a counted item cannot be sold past what is on the shelf at
/// the counter; an item nobody counts is never blocked and never "low".
void main() {
  Product item({
    String name = 'Coke',
    double stock = 2,
    bool counted = true,
    double reorder = 0,
  }) => Product(
    id: 'product-$name',
    name: name,
    costPrice: 10,
    sellingPrice: 15,
    stockQuantity: stock,
    reorderLevel: reorder,
    trackStock: counted,
    updatedAt: DateTime.utc(2026),
  );

  group('the cart', () {
    late ProviderContainer container;
    late SaleCart cart;

    setUp(() {
      container = ProviderContainer();
      // Keeps the auto-disposed cart alive for the whole test.
      container.listen(saleCartProvider, (_, _) {});
      cart = container.read(saleCartProvider.notifier);
    });
    tearDown(() => container.dispose());

    test('a counted item stops at what is on the shelf', () {
      final coke = item(stock: 2);
      expect(cart.addProduct(coke), isNull);
      expect(cart.addProduct(coke), isNull);
      expect(cart.addProduct(coke), 2, reason: 'the third is refused');
      expect(cart.quantityOf(coke.id), 2);
    });

    test('an item nobody counts is never blocked', () {
      final ice = item(name: 'Ice', stock: 0, counted: false);
      for (var i = 0; i < 5; i++) {
        expect(cart.addProduct(ice), isNull);
      }
      expect(cart.quantityOf(ice.id), 5);
    });

    test('a line can always go down, and up only to the shelf', () {
      final coke = item(stock: 3);
      cart.addProduct(coke);
      expect(cart.changeQuantity(coke.id, 3), isNull);
      expect(cart.changeQuantity(coke.id, 4), 3);
      expect(cart.changeQuantity(coke.id, 1), isNull);
      expect(cart.quantityOf(coke.id), 1);
    });

    test('a count below zero sells nothing more until it is recounted', () {
      final coke = item(stock: -1);
      expect(coke.needsRecount, isTrue);
      expect(cart.addProduct(coke), 0);
    });

    test('added stock lets the line go higher', () {
      cart.addProduct(item(stock: 1));
      expect(cart.changeQuantity('product-Coke', 2), 1);
      cart.refreshStock(item(stock: 10));
      expect(cart.changeQuantity('product-Coke', 2), isNull);
    });
  });

  group('saving a product', () {
    late Database db;
    late ProductRepository products;
    setUp(() async {
      db = await openTestDatabase();
      products = ProductRepository(db: db, storeId: testStoreId);
    });
    tearDown(() => db.close());

    Future<Product> save(String name, double stock, {bool? counted}) =>
        products.save(
          name: name,
          costPrice: 1,
          sellingPrice: 2,
          stockQuantity: stock,
          reorderLevel: 0,
          trackStock: counted,
        );

    test('a new item is counted only if it starts with stock', () async {
      expect((await save('Soap', 12)).trackStock, isTrue);
      expect((await save('Ice', 0)).trackStock, isFalse);
    });

    test('an edit that does not say keeps the choice', () async {
      final load = await save('Load', 10, counted: false);
      final edited = await products.save(
        id: load.id,
        name: 'Load ₱50',
        costPrice: 1,
        sellingPrice: 2,
        stockQuantity: 10,
        reorderLevel: 0,
      );
      expect(edited.trackStock, isFalse);
      expect(edited.toPushJson()['track_stock'], isFalse);
    });

    test('only counted items are ever low', () async {
      await products.save(
        name: 'Rice',
        costPrice: 1,
        sellingPrice: 2,
        stockQuantity: 1,
        reorderLevel: 3,
        trackStock: true,
      );
      await products.save(
        name: 'Ice',
        costPrice: 1,
        sellingPrice: 2,
        stockQuantity: 1,
        reorderLevel: 3,
        trackStock: false,
      );
      expect((await products.lowStock()).map((p) => p.name), ['Rice']);
      expect(await products.lowStockCount(), 1);
    });
  });

  group('at the counter', () {
    final screens = {
      RoutePaths.recordSale: (BuildContext _) => const RecordSaleScreen(),
      RoutePaths.productEditor: (BuildContext context) => ProductEditorScreen(
        productId: GoRouterState.of(context).uri.queryParameters['id'],
      ),
    };

    /// The picker stays open between picks, the way a cashier adds several.
    Future<void> pickCokeTwice(WidgetTester tester, TestPhone phone) async {
      await tester.tap(find.text('Product'));
      await phone.settle(tester);
      await tester.tap(find.text('Coke').last);
      await phone.settle(tester);
      await tester.tap(find.text('Coke').last);
      await phone.settle(tester);
    }

    testWidgets('the owner is offered to add stock for the last one', (
      tester,
    ) async {
      final phone = await TestPhone.open(tester, screens: screens);
      await ProductRepository(db: phone.db, storeId: testStoreId).save(
        name: 'Coke',
        costPrice: 10,
        sellingPrice: 15,
        stockQuantity: 1,
        reorderLevel: 0,
      );
      await phone.goTo(tester, RoutePaths.recordSale);

      await pickCokeTwice(tester, phone);

      expect(find.text('Coke: only 1 left'), findsOneWidget);
      await tester.tap(find.text('Add stock'));
      await phone.settle(tester);
      expect(find.text('Keep count of stock'), findsOneWidget);
    });

    testWidgets('a helper is told to ask the owner', (tester) async {
      final phone = await TestPhone.open(
        tester,
        screens: screens,
        overrides: (_, _) => [
          currentSessionProvider.overrideWithValue(
            staffMember({Permission.viewProfit}),
          ),
        ],
      );
      await ProductRepository(db: phone.db, storeId: testStoreId).save(
        name: 'Coke',
        costPrice: 10,
        sellingPrice: 15,
        stockQuantity: 1,
        reorderLevel: 0,
      );
      await phone.goTo(tester, RoutePaths.recordSale);

      await pickCokeTwice(tester, phone);

      expect(
        find.textContaining('Ask the owner to add stock.'),
        findsOneWidget,
      );
      expect(find.text('Add stock'), findsNothing);
    });
  });

  testWidgets('a new item follows the stock typed in until switched', (
    tester,
  ) async {
    final phone = await TestPhone.open(
      tester,
      screens: {RoutePaths.productEditor: (_) => const ProductEditorScreen()},
    );
    await phone.goTo(tester, RoutePaths.productEditor);

    SwitchListTile toggle() => tester.widget(
      find.widgetWithText(SwitchListTile, 'Keep count of stock'),
    );
    expect(toggle().value, isFalse, reason: 'no stock typed yet');

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Stock on hand'),
      '5',
    );
    await tester.pump();
    expect(toggle().value, isTrue);
  });

  testWidgets('the product list says which items are not counted', (
    tester,
  ) async {
    await tester.pumpWidget(
      localized(
        Material(
          child: Column(
            children: [
              ProductTile(product: item(name: 'Ice', counted: false)),
              ProductTile(product: item(stock: -1)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('en'));

    expect(find.text(l10n.productNotCounted), findsOneWidget);
    expect(find.text(l10n.productRecount), findsOneWidget);
  });
}
