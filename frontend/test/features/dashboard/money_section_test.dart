import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/core/formatting/peso_formatter.dart';
import 'package:kitaza_app/data/local/dao/product_dao.dart';
import 'package:kitaza_app/data/models/business_health.dart';
import 'package:kitaza_app/data/models/dashboard_summary.dart';
import 'package:kitaza_app/data/models/expense_category.dart';
import 'package:kitaza_app/data/models/product.dart';
import 'package:kitaza_app/data/models/report_period.dart';
import 'package:kitaza_app/data/repositories/expense_repository.dart';
import 'package:kitaza_app/data/repositories/sale_repository.dart';
import 'package:kitaza_app/data/repositories/withdrawal_repository.dart';
import 'package:kitaza_app/features/dashboard/dashboard_screen.dart';
import 'package:kitaza_app/features/dashboard/widgets/money_summary.dart';
import 'package:kitaza_app/features/settings/settings_screen.dart';
import 'package:kitaza_app/l10n/generated/app_localizations.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';

/// Phase 11.2: a money section an owner who is not comfortable with maths can
/// read. One big "You earned", the two figures it comes from, and one
/// sentence that explains it.
void main() {
  final screens = {
    RoutePaths.dashboard: (BuildContext _) => const DashboardScreen(),
    RoutePaths.settings: (BuildContext _) => const SettingsScreen(),
  };
  String peso(double amount) => PesoFormatter.format(amount);

  Future<Product> addProduct(TestPhone phone, String name, double cost) async {
    final product = Product(
      id: 'product-$name',
      name: name,
      costPrice: cost,
      sellingPrice: 13,
      stockQuantity: 500,
      reorderLevel: 0,
      updatedAt: DateTime.now().toUtc(),
    );
    await ProductDao(phone.db).upsert(testStoreId, product);
    return product;
  }

  Future<int?> savedShare(TestPhone phone) async =>
      (await phone.db.query('stores')).single['typed_sale_cost_percent']
          as int?;

  testWidgets('the worked example reads ₱200 earned, with no maths shown', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    final rice = await addProduct(phone, 'Rice', 10);
    await SaleRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(cart: [CartLine.fromProduct(rice, quantity: 100)]);
    final expenses = ExpenseRepository(db: phone.db, storeId: testStoreId);
    await expenses.record(category: ExpenseCategory.inventory, amount: 1000);
    await expenses.record(category: ExpenseCategory.rent, amount: 100);
    await WithdrawalRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(amount: 150);

    await phone.goTo(tester, RoutePaths.dashboard);

    expect(find.text('You earned'), findsOneWidget);
    expect(find.text(peso(200)), findsOneWidget);
    expect(find.text('Cash kept'), findsNothing);
    expect(find.textContaining('% of sales'), findsNothing);
    expect(find.textContaining('Cost of goods'), findsNothing);

    await phone.tapAfterScrolling(tester, find.text('How is this counted?'));
    expect(
      find.text(
        'You sold ${peso(1300)}. Those items cost you ${peso(1000)}. '
        'You spent ${peso(100)} on other things. So you earned ${peso(200)}.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('took out for yourself'), findsOneWidget);
  });

  testWidgets('a loss is written as a loss, not as a minus sign', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await ExpenseRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(category: ExpenseCategory.rent, amount: 100);

    await phone.goTo(tester, RoutePaths.dashboard);

    expect(find.text('You lost'), findsOneWidget);
    expect(find.text(peso(100)), findsWidgets);
    expect(find.textContaining('-₱'), findsNothing);
    expect(find.textContaining('−₱'), findsNothing);
  });

  testWidgets('a keypad sale asks once; Yes keeps the guess', (tester) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await SaleRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(cart: [CartLine.quick(100)]);

    await phone.goTo(tester, RoutePaths.dashboard);
    final question = find.textContaining('We guessed ₱80 of every ₱100');
    expect(question, findsOneWidget);
    expect(find.text(peso(20)), findsOneWidget, reason: '100 − 80');

    await phone.tapAfterScrolling(tester, find.text('Yes'));
    await phone.settle(tester);

    expect(await savedShare(phone), 80);
    expect(question, findsNothing);
  });

  testWidgets('Change sets a new share and re-counts past sales', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await SaleRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(cart: [CartLine.quick(100)]);
    await phone.goTo(tester, RoutePaths.dashboard);

    await phone.tapAfterScrolling(tester, find.text('Change'));
    await tester.enterText(find.byType(TextFormField), '101');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a number from 0 to 100'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '50');
    await tester.tap(find.text('Save'));
    await phone.settle(tester);

    expect(await savedShare(phone), 50);
    expect(find.text(peso(50)), findsWidgets, reason: '100 − 50');
    expect(find.textContaining('We guessed'), findsNothing);
  });

  testWidgets('the owner can change the share later in Settings', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await phone.goTo(tester, RoutePaths.settings);

    expect(find.text('₱80 of every ₱100 (our guess)'), findsOneWidget);
    await phone.tapAfterScrolling(tester, find.text('Puhunan of keypad sales'));
    await tester.enterText(find.byType(TextFormField), '70');
    await tester.tap(find.text('Save'));
    await phone.settle(tester);

    expect(await savedShare(phone), 70);
    expect(find.text('₱70 of every ₱100'), findsOneWidget);
  });

  testWidgets('items sold with no puhunan are asked for by name', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    final egg = await addProduct(phone, 'Egg', 0);
    await SaleRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(cart: [CartLine.fromProduct(egg, quantity: 4)]);

    await phone.goTo(tester, RoutePaths.dashboard);
    await phone.tapAfterScrolling(
      tester,
      find.text('Add the puhunan to 1 item so we can count what you earned'),
    );

    expect(find.text('Items with no puhunan'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('Egg')),
      findsOneWidget,
    );
  });

  testWidgets('what was taken out, and what is left, sit under You earned', (
    tester,
  ) async {
    // Phase 12.3: "You earned" stays profit; the subtraction the owner looks
    // for is shown right under it.
    final phone = await TestPhone.open(
      tester,
      screens: {
        ...screens,
        RoutePaths.withdrawals: (BuildContext _) => const Text('withdrawals'),
      },
    );
    final rice = await addProduct(phone, 'Rice', 10);
    await SaleRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(cart: [CartLine.fromProduct(rice, quantity: 100)]);
    await ExpenseRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(category: ExpenseCategory.rent, amount: 100);
    await WithdrawalRepository(
      db: phone.db,
      storeId: testStoreId,
    ).record(amount: 150);
    await phone.goTo(tester, RoutePaths.dashboard);

    expect(find.text('You earned'), findsOneWidget);
    expect(find.text(peso(200)), findsOneWidget, reason: 'still profit');
    expect(find.text('You took out'), findsOneWidget);
    expect(find.text(peso(150)), findsWidgets);
    expect(find.text('Left in the business'), findsOneWidget);
    expect(find.text(peso(50)), findsOneWidget);

    await phone.tapAfterScrolling(tester, find.text('How is this counted?'));
    expect(
      find.text(
        'You took out ${peso(150)}, so ${peso(50)} is left in the business.',
      ),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.text('How is this counted?').last)).pop();
    await phone.settle(tester);

    await phone.tapAfterScrolling(tester, find.text('You took out'));
    expect(find.text('withdrawals'), findsOneWidget);
  });

  testWidgets('the owner can reach withdrawals on a day with nothing else', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await phone.goTo(tester, RoutePaths.dashboard);

    await tester.scrollUntilVisible(find.text('Owner withdrawals'), 200);
    expect(find.text('Owner withdrawals'), findsOneWidget);
  });

  group('the "How is this counted?" sentence', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    DashboardSummary summary({double typed = 0}) => DashboardSummary(
      period: ReportPeriod.today,
      salesTotal: 1300,
      saleCount: 5,
      costOfGoods: 1000,
      expensesTotal: 100,
      withdrawalsTotal: 0,
      previousNetProfit: 0,
      lowStockCount: 0,
      health: BusinessHealth.unknown,
      typedSalesTotal: typed,
    );

    test('says what taking money out left, or how far past it went', () {
      DashboardSummary takenOut(double amount) => DashboardSummary(
        period: ReportPeriod.today,
        salesTotal: 1300,
        saleCount: 5,
        costOfGoods: 1000,
        expensesTotal: 100,
        withdrawalsTotal: amount,
        previousNetProfit: 0,
        lowStockCount: 0,
        health: BusinessHealth.unknown,
      );

      expect(HowCountedSheet.takenOutSentence(l10n, takenOut(0)), isNull);
      expect(
        HowCountedSheet.takenOutSentence(l10n, takenOut(150)),
        'You took out ${peso(150)}, so ${peso(50)} is left in the business.',
      );
      expect(
        HowCountedSheet.takenOutSentence(l10n, takenOut(300)),
        'You took out ${peso(300)}, which is ${peso(100)} more than you earned.',
      );
      expect(takenOut(300).netProfit, 200, reason: 'profit is untouched');
    });

    test('says "about" only when keypad sales make it an estimate', () {
      expect(
        HowCountedSheet.sentence(l10n, summary()),
        isNot(contains('about')),
      );
      expect(
        HowCountedSheet.sentence(l10n, summary(typed: 500)),
        'You sold ${peso(1300)}. Those items cost you about ${peso(1000)}. '
        'You spent ${peso(100)} on other things. '
        'So you earned about ${peso(200)}.',
      );
    });
  });
}
