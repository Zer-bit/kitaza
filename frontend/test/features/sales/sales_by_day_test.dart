import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/core/formatting/day_formatter.dart';
import 'package:kitaza_app/core/formatting/peso_formatter.dart';
import 'package:kitaza_app/data/local/dao/product_dao.dart';
import 'package:kitaza_app/data/models/product.dart';
import 'package:kitaza_app/data/repositories/sale_repository.dart';
import 'package:kitaza_app/features/sales/sale_day_screen.dart';
import 'package:kitaza_app/features/sales/sale_history_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';

/// Phase 12.2: a week or a month reads day by day; Today lists its sales.
void main() {
  String peso(double amount) => PesoFormatter.format(amount);

  Product ballpen() => Product(
    id: 'ballpen',
    name: 'Ballpen',
    costPrice: 5,
    sellingPrice: 10,
    stockQuantity: 100,
    reorderLevel: 0,
    updatedAt: DateTime.utc(2026),
  );

  group('the day summary', () {
    late Database db;
    late SaleRepository sales;
    setUp(() async {
      db = await openTestDatabase();
      sales = SaleRepository(db: db, storeId: testStoreId);
      await ProductDao(db).upsert(testStoreId, ballpen());
    });
    tearDown(() => db.close());

    test('groups by local day, newest first, with profit as counted', () async {
      final monday = DateTime(2026, 3, 9, 8, 30);
      final tuesday = DateTime(2026, 3, 10, 13, 0);
      await sales.record(
        cart: [CartLine.fromProduct(ballpen(), quantity: 9)],
        occurredAt: monday.toUtc(),
      );
      await sales.record(
        cart: [CartLine.fromProduct(ballpen())],
        occurredAt: monday.add(const Duration(hours: 3)).toUtc(),
      );
      // A keypad sale: puhunan at the store's share, suggested from its one
      // product (₱5 of ₱10), so ₱50 of ₱100.
      await sales.record(
        cart: [CartLine.quick(100)],
        occurredAt: tuesday.toUtc(),
      );

      final days = await sales.days(
        from: DateTime(2026, 3, 1),
        to: DateTime(2026, 4, 1),
      );

      expect(days.map((d) => d.day), [
        DateTime(2026, 3, 10),
        DateTime(2026, 3, 9),
      ]);
      expect(days.first.saleCount, 1);
      expect(days.first.profit, 50, reason: 'not the whole ₱100');
      expect(days.last.saleCount, 2);
      expect(days.last.salesTotal, 100);
      expect(days.last.profit, 50);

      final monday9 = await sales.onDay(DateTime(2026, 3, 9));
      expect(monday9, hasLength(2));
      expect(monday9.first.lines.single.quantity, 1, reason: 'newest first');
    });
  });

  group('on screen', () {
    final screens = {
      RoutePaths.saleHistory: (BuildContext _) => const SaleHistoryScreen(),
      '${RoutePaths.saleDay}/:date': (BuildContext context) => SaleDayScreen(
        day: DateTime.parse(GoRouterState.of(context).pathParameters['date']!),
      ),
    };

    Future<TestPhone> withTwoSales(WidgetTester tester) async {
      final phone = await TestPhone.open(tester, screens: screens);
      final repository = SaleRepository(db: phone.db, storeId: testStoreId);
      await ProductDao(phone.db).upsert(testStoreId, ballpen());
      await repository.record(
        cart: [CartLine.fromProduct(ballpen(), quantity: 9)],
      );
      await repository.record(cart: [CartLine.quick(25)]);
      await phone.goTo(tester, RoutePaths.saleHistory);
      return phone;
    }

    testWidgets('Today lists its sales straight away, with their items', (
      tester,
    ) async {
      await withTwoSales(tester);

      expect(find.text('Ballpen'), findsWidgets);
      expect(find.text('9 × ${peso(10)}'), findsOneWidget);
      expect(find.text('Delete'), findsNWidgets(2), reason: 'owner may');
    });

    testWidgets('This month shows a card per day that opens the day', (
      tester,
    ) async {
      final phone = await withTwoSales(tester);
      await tester.tap(find.text('This month'));
      await phone.settle(tester);

      final today = DateTime.now();
      final title = 'Today · ${DayFormatter.dayMonth(today)}';
      expect(find.text(title), findsOneWidget);
      expect(find.text('2 sales'), findsOneWidget);
      expect(find.text(peso(115)), findsOneWidget);
      expect(find.text('9 × ${peso(10)}'), findsNothing, reason: 'on the day');

      await tester.tap(find.text(title));
      await phone.settle(tester);

      expect(find.text(title), findsOneWidget, reason: 'the page title');
      expect(find.text('2 sales · 10 items sold'), findsOneWidget);
      expect(find.text('9 × ${peso(10)}'), findsOneWidget);
    });

    testWidgets('deleting asks through the ✕ box, then removes the sale', (
      tester,
    ) async {
      final phone = await withTwoSales(tester);

      await tester.tap(find.text('Delete').first);
      await phone.settle(tester);
      expect(find.text('Delete this sale?'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await phone.settle(tester);
      expect(
        await phone.db.query('sales', where: 'deleted_at IS NULL'),
        hasLength(2),
      );

      await tester.tap(find.text('Delete').first);
      await phone.settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await phone.settle(tester);

      expect(find.text('Sale deleted.'), findsOneWidget);
      expect(
        await phone.db.query('sales', where: 'deleted_at IS NULL'),
        hasLength(1),
      );
    });
  });
}
