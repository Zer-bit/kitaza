import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/data/local/dao/sync_queue_dao.dart';
import 'package:kitaza_app/data/repositories/product_repository.dart';
import 'package:kitaza_app/data/repositories/sale_repository.dart';
import 'package:kitaza_app/features/products/product_editor_screen.dart';
import 'package:kitaza_app/features/products/product_list_screen.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';

/// Phase 12.4: an owner can delete a product; past sales keep its name.
void main() {
  testWidgets('Delete on the product page asks, then removes it', (
    tester,
  ) async {
    final phone = await TestPhone.open(
      tester,
      screens: {
        RoutePaths.products: (BuildContext _) => const ProductListScreen(),
        RoutePaths.productEditor: (BuildContext context) => ProductEditorScreen(
          productId: GoRouterState.of(context).uri.queryParameters['id'],
        ),
      },
    );
    final coke = await ProductRepository(db: phone.db, storeId: testStoreId)
        .save(
          name: 'Coke 1.5L',
          costPrice: 60,
          sellingPrice: 75,
          stockQuantity: 5,
          reorderLevel: 0,
          barcode: '4801981116072',
        );
    await SaleRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(cart: [CartLine.fromProduct(coke)]);
    await phone.goTo(tester, RoutePaths.products);

    await tester.tap(find.text('Coke 1.5L'));
    await phone.settle(tester);
    await phone.tapAfterScrolling(tester, find.text('Delete product'));
    expect(find.text('Delete Coke 1.5L?'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await phone.settle(tester);
    expect((await phone.db.query('products')).single['deleted_at'], isNull);

    await phone.tapAfterScrolling(tester, find.text('Delete product'));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await phone.settle(tester);

    expect(find.text('Product deleted.'), findsOneWidget);
    expect(find.text('Coke 1.5L'), findsNothing, reason: 'gone from the list');

    final row = (await phone.db.query('products')).single;
    expect(row['deleted_at'], isNotNull);
    expect(row['barcode'], isNull, reason: 'the code can be used again');
    expect(
      (await phone.db.query('sale_items')).single['product_name'],
      'Coke 1.5L',
      reason: 'past sales keep the name',
    );
    final queued = await SyncQueueDao(phone.db).pending();
    expect(
      queued.where((change) => change.entityId == coke.id).single.payload,
      {'entity': 'product', 'id': coke.id},
      reason: 'it syncs as a deletion',
    );
  });
}
