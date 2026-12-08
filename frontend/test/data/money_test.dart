import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/data/analysis/typed_sale_cost.dart';
import 'package:kitaza_app/data/local/dao/costing_dao.dart';
import 'package:kitaza_app/data/local/dao/dashboard_dao.dart';
import 'package:kitaza_app/data/local/dao/product_dao.dart';
import 'package:kitaza_app/data/local/dao/report_dao.dart';
import 'package:kitaza_app/data/local/dao/withdrawal_dao.dart';
import 'package:kitaza_app/data/models/expense_category.dart';
import 'package:kitaza_app/data/models/product.dart';
import 'package:kitaza_app/data/models/report_period.dart';
import 'package:kitaza_app/data/repositories/dashboard_repository.dart';
import 'package:kitaza_app/data/repositories/expense_repository.dart';
import 'package:kitaza_app/data/repositories/report_repository.dart';
import 'package:kitaza_app/data/repositories/sale_repository.dart';
import 'package:kitaza_app/data/repositories/withdrawal_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/in_memory_database.dart';

/// Phase 11, the phone's half: what an owner reads as "You earned". Mirrors
/// the server's `tests/money_test.rs`; the two must give the same figures.
void main() {
  late Database db;
  late SaleRepository sales;
  late ExpenseRepository expenses;
  late WithdrawalRepository withdrawals;
  late ProductDao products;
  late DashboardRepository dashboard;
  late ReportRepository reports;

  setUp(() async {
    db = await openTestDatabase();
    sales = SaleRepository(db: db, storeId: testStoreId);
    expenses = ExpenseRepository(db: db, storeId: testStoreId);
    withdrawals = WithdrawalRepository(db: db, storeId: testStoreId);
    products = ProductDao(db);
    dashboard = DashboardRepository(
      dashboard: DashboardDao(db),
      costing: CostingDao(db),
      products: products,
      storeId: testStoreId,
    );
    reports = ReportRepository(
      reports: ReportDao(db),
      costing: CostingDao(db),
      withdrawals: WithdrawalDao(db),
      storeId: testStoreId,
    );
  });

  tearDown(() => db.close());

  Future<Product> addProduct(
    String name, {
    double cost = 0,
    double price = 10,
  }) async {
    final product = Product(
      id: 'product-$name',
      name: name,
      costPrice: cost,
      sellingPrice: price,
      stockQuantity: 500,
      reorderLevel: 0,
      updatedAt: DateTime.now().toUtc(),
    );
    await products.upsert(testStoreId, product);
    return product;
  }

  Future<void> answerTypedShare(int percent) => db.update(
    'stores',
    {'typed_sale_cost_percent': percent},
    where: 'id = ?',
    whereArgs: [testStoreId],
  );

  test('stock bought is counted when it sells, not twice', () async {
    final rice = await addProduct('Rice', cost: 10, price: 13);
    await sales.record(cart: [CartLine.fromProduct(rice, quantity: 100)]);
    await expenses.record(category: ExpenseCategory.inventory, amount: 1000);
    await expenses.record(category: ExpenseCategory.rent, amount: 100);
    await withdrawals.record(amount: 150);

    final summary = await dashboard.summarise(ReportPeriod.today);

    expect(summary.salesTotal, 1300);
    expect(summary.costOfGoods, 1000);
    expect(summary.expensesTotal, 100, reason: 'stock is not an expense');
    expect(summary.netProfit, 200);
    expect(summary.withdrawalsTotal, 150, reason: 'shown, never subtracted');
    expect(summary.costOfGoodsIsEstimate, isFalse);

    final report = await reports.compile(ReportPeriod.today);
    expect(report.trend.last.netProfit, 200, reason: 'Reports agree');
    expect(report.expenseBreakdown.map((slice) => slice.category), [
      ExpenseCategory.rent,
    ]);
  });

  test('a keypad sale counts the store share as puhunan', () async {
    await sales.record(cart: [CartLine.quick(100)]);

    var summary = await dashboard.summarise(ReportPeriod.today);
    expect(summary.costOfGoods, 80, reason: 'nothing to suggest from: ₱80');
    expect(summary.netProfit, 20);
    expect(summary.typedSalesTotal, 100);
    expect(summary.typedShareAnswered, isFalse);
    expect(summary.costOfGoodsIsEstimate, isTrue);

    await answerTypedShare(50);
    summary = await dashboard.summarise(ReportPeriod.today);
    expect(summary.costOfGoods, 50, reason: 'a changed answer re-counts');
    expect(summary.typedSaleCostPercent, 50);
    expect(summary.typedShareAnswered, isTrue);

    final report = await reports.compile(ReportPeriod.today);
    expect(report.trend.last.netProfit, 50);
  });

  test('the suggestion comes from the store own products', () async {
    await addProduct('Soap', cost: 30, price: 50);
    await sales.record(cart: [CartLine.quick(100)]);

    final summary = await dashboard.summarise(ReportPeriod.today);
    expect(summary.typedSaleCostPercent, 60);
    expect(summary.costOfGoods, 60);
  });

  test('a cost price added later covers an earlier sale', () async {
    final egg = await addProduct('Egg', price: 9);
    expect(egg.costPrice, 0);
    await sales.record(cart: [CartLine.fromProduct(egg, quantity: 4)]);

    var summary = await dashboard.summarise(ReportPeriod.today);
    expect(summary.costOfGoods, 0);
    expect(summary.uncostedProductIds, [egg.id], reason: 'the owner is told');

    await addProduct('Egg', cost: 7, price: 9);
    summary = await dashboard.summarise(ReportPeriod.today);
    expect(summary.costOfGoods, 28);
    expect(summary.uncostedProductIds, isEmpty);

    final report = await reports.compile(ReportPeriod.today);
    expect(report.topProducts.single.profit, 36 - 28);
  });

  group('suggesting the keypad share', () {
    test('no costed product suggests the default', () {
      expect(TypedSaleCost.suggest([]), 80);
      expect(TypedSaleCost.suggest([(cost: 0, price: 20)]), 80);
    });

    test('the middle product decides, to the nearest five', () {
      expect(
        TypedSaleCost.suggest([
          (cost: 15, price: 20),
          (cost: 68, price: 75),
          (cost: 9, price: 12),
        ]),
        75,
      );
      expect(
        TypedSaleCost.suggest([(cost: 7, price: 10), (cost: 84, price: 100)]),
        75,
      );
    });

    test('a strange price list stays within bounds', () {
      expect(TypedSaleCost.suggest([(cost: 1, price: 100)]), 5);
      expect(TypedSaleCost.suggest([(cost: 100, price: 100)]), 95);
    });
  });
}
