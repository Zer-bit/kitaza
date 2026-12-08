import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/data/local/dao/sync_queue_dao.dart';
import 'package:kitaza_app/data/models/access_grant.dart';
import 'package:kitaza_app/data/models/activity_event.dart';
import 'package:kitaza_app/data/models/expense_category.dart';
import 'package:kitaza_app/data/repositories/expense_repository.dart';
import 'package:kitaza_app/data/repositories/withdrawal_repository.dart';
import 'package:kitaza_app/features/authentication/auth_controller.dart';
import 'package:kitaza_app/features/expenses/expense_history_screen.dart';
import 'package:kitaza_app/features/expenses/record_expense_screen.dart';
import 'package:kitaza_app/features/withdrawals/withdrawal_screen.dart';
import 'package:kitaza_app/l10n/activity_text.dart';
import 'package:kitaza_app/l10n/generated/app_localizations.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';
import '../../support/team_fakes.dart';

/// A saved expense or withdrawal can be found, changed and deleted with
/// buttons, without knowing that a row can be swiped.
void main() {
  final screens = {
    RoutePaths.expenseHistory: (BuildContext _) => const ExpenseHistoryScreen(),
    RoutePaths.recordExpense: (BuildContext context) => RecordExpenseScreen(
      expenseId: GoRouterState.of(context).uri.queryParameters['id'],
    ),
    RoutePaths.withdrawals: (BuildContext _) => const WithdrawalScreen(),
  };

  final recordedAt = DateTime.now().toUtc().subtract(const Duration(hours: 2));

  Future<String> seedRent(TestPhone phone) async {
    final expense = await ExpenseRepository(db: phone.db, storeId: testStoreId)
        .record(
          category: ExpenseCategory.rent,
          amount: 100,
          description: 'Stall rent',
          occurredAt: recordedAt,
        );
    return expense.id;
  }

  testWidgets('the owner changes an expense, keeping its id and date', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    final id = await seedRent(phone);
    await phone.goTo(tester, RoutePaths.expenseHistory);

    await tester.tap(find.text('Stall rent'));
    await phone.settle(tester);
    await tester.tap(find.text('Edit'));
    await phone.settle(tester);

    expect(find.text('Change expense'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '100'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '100'), '1000');
    await tester.pumpAndSettle();
    await phone.tapAfterScrolling(tester, find.text('Save expense'));
    await phone.settle(tester);

    final repository = ExpenseRepository(db: phone.db, storeId: testStoreId);
    final saved = await repository.find(id);
    expect(saved?.amount, 1000);
    expect(saved?.category, ExpenseCategory.rent);
    expect(saved?.occurredAt, recordedAt);
    expect(await repository.history(), hasLength(1));

    final queued = (await SyncQueueDao(
      phone.db,
    ).pending()).where((change) => change.entityId == id).last;
    expect(queued.payload['amount'], 1000);
  });

  testWidgets('an old Stock expense keeps its category when edited', (
    tester,
  ) async {
    // Stock is no longer offered for new expenses (Phase 11.1), but a record
    // typed in before keeps it, labelled so the owner knows it is not counted.
    final phone = await TestPhone.open(tester, screens: screens);
    final old = await ExpenseRepository(db: phone.db, storeId: testStoreId)
        .record(
          category: ExpenseCategory.inventory,
          amount: 1000,
          description: 'Rice sack',
          occurredAt: recordedAt,
        );
    await phone.goTo(tester, '${RoutePaths.recordExpense}?id=${old.id}');

    expect(find.text('Stock (not counted in profit)'), findsOneWidget);
    await phone.tapAfterScrolling(tester, find.text('Save expense'));

    final saved = await ExpenseRepository(
      db: phone.db,
      storeId: testStoreId,
    ).find(old.id);
    expect(saved?.category, ExpenseCategory.inventory);
  });

  testWidgets('deleting from the buttons asks first; ✕ keeps it', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await seedRent(phone);
    await phone.goTo(tester, RoutePaths.expenseHistory);

    await tester.tap(find.text('Stall rent'));
    await phone.settle(tester);
    await tester.tap(find.text('Delete'));
    await phone.settle(tester);
    expect(find.text('Delete this?'), findsOneWidget);
    expect(find.text('Keep it'), findsNothing, reason: '✕ replaced it');

    await tester.tap(find.byIcon(Icons.close_rounded));
    await phone.settle(tester);
    final repository = ExpenseRepository(db: phone.db, storeId: testStoreId);
    expect(await repository.history(), hasLength(1));

    await tester.tap(find.text('Stall rent'));
    await phone.settle(tester);
    await tester.tap(find.text('Delete'));
    await phone.settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await phone.settle(tester);
    expect(await repository.history(), isEmpty);
  });

  testWidgets('a swipe asks through the same box before deleting', (
    tester,
  ) async {
    final phone = await TestPhone.open(tester, screens: screens);
    await seedRent(phone);
    await phone.goTo(tester, RoutePaths.expenseHistory);
    final repository = ExpenseRepository(db: phone.db, storeId: testStoreId);

    await tester.drag(find.text('Stall rent'), const Offset(-500, 0));
    await phone.settle(tester);
    expect(find.text('Delete this?'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await phone.settle(tester);
    expect(await repository.history(), hasLength(1), reason: '✕ keeps it');
    expect(find.text('Stall rent'), findsOneWidget);

    await tester.drag(find.text('Stall rent'), const Offset(-500, 0));
    await phone.settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await phone.settle(tester);
    expect(await repository.history(), isEmpty);
  });

  testWidgets('a helper who may delete is not offered Edit', (tester) async {
    final helper = staffMember({
      Permission.viewProfit,
      Permission.recordExpenses,
      Permission.deleteRecords,
    });
    final phone = await TestPhone.open(
      tester,
      screens: screens,
      overrides: (_, _) => [currentSessionProvider.overrideWithValue(helper)],
    );
    await seedRent(phone);
    await phone.goTo(tester, RoutePaths.expenseHistory);

    await tester.tap(find.text('Stall rent'));
    await phone.settle(tester);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('the owner changes money taken out', (tester) async {
    final phone = await TestPhone.open(tester, screens: screens);
    final repository = WithdrawalRepository(db: phone.db, storeId: testStoreId);
    final original = await repository.record(
      amount: 150,
      reason: 'School fees',
      occurredAt: recordedAt,
    );
    await phone.goTo(tester, RoutePaths.withdrawals);

    await tester.tap(find.text('School fees'));
    await phone.settle(tester);
    await tester.tap(find.text('Edit'));
    await phone.settle(tester);

    expect(find.text('Change money taken out'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '150'), '500');
    await tester.tap(find.text('Save'));
    await phone.settle(tester);

    final history = await repository.history();
    expect(history, hasLength(1));
    expect(history.single.id, original.id);
    expect(history.single.amount, 500);
    expect(history.single.occurredAt, recordedAt);
  });

  group('the activity log says what changed', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    ActivityEvent event(String action, Map<String, Object?> details) =>
        ActivityEvent(
          id: 1,
          action: ActivityAction.parse(action),
          actorName: 'Ana',
          isStaff: true,
          deviceName: 'Counter phone',
          details: details,
          occurredAt: DateTime(2026, 12, 2),
        );

    test('an expense', () {
      expect(
        l10n.activitySentence(
          event('expense_changed', {
            'amount': 1000,
            'previous_amount': 100,
            'category': 'rent',
          }),
        ),
        'Ana changed an expense for Rent from ₱100.00 to ₱1,000.00',
      );
    });

    test('a withdrawal', () {
      expect(
        l10n.activitySentence(
          event('withdrawal_changed', {'amount': 500, 'previous_amount': 150}),
        ),
        'Ana changed money taken out from ₱150.00 to ₱500.00',
      );
    });
  });
}
