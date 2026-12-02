import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/data/local/dao/product_dao.dart';
import 'package:kitaza_app/data/repositories/product_repository.dart';
import 'package:kitaza_app/features/products/product_editor_screen.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';

/// A product with no name cannot be picked at the counter or read on a
/// receipt, so the editor must refuse to save one.
void main() {
  final screens = {
    RoutePaths.productEditor: (BuildContext context) => ProductEditorScreen(
      productId: GoRouterState.of(context).uri.queryParameters['id'],
    ),
  };

  for (final name in ['', '   ']) {
    testWidgets('a product named "$name" is not saved', (tester) async {
      final phone = await TestPhone.open(tester, screens: screens);
      await phone.goTo(tester, RoutePaths.productEditor);

      await tester.enterText(find.byType(TextFormField).first, name);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Selling price'),
        '9',
      );
      await tester.ensureVisible(find.text('Save product'));
      await tester.tap(find.text('Save product'));
      await phone.settle(tester);

      expect(await ProductDao(phone.db).count(testStoreId), 0);
    });
  }

  group('the repository refuses a blank name from any screen', () {
    for (final name in ['', '   ']) {
      testWidgets('"$name"', (tester) async {
        final phone = await TestPhone.open(tester, screens: screens);
        final products = ProductRepository(db: phone.db, storeId: testStoreId);

        await expectLater(
          products.save(
            name: name,
            costPrice: 0,
            sellingPrice: 9,
            stockQuantity: 0,
            reorderLevel: 0,
          ),
          throwsArgumentError,
        );
        expect(await ProductDao(phone.db).count(testStoreId), 0);
      });
    }

    testWidgets('a real name is kept, trimmed', (tester) async {
      final phone = await TestPhone.open(tester, screens: screens);
      final saved = await ProductRepository(db: phone.db, storeId: testStoreId)
          .save(
            name: '  Skyflakes  ',
            costPrice: 7,
            sellingPrice: 9,
            stockQuantity: 0,
            reorderLevel: 0,
          );
      expect(saved.name, 'Skyflakes');
    });
  });
}
