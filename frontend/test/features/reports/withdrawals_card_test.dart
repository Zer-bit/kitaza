import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/app/route_paths.dart';
import 'package:kitaza_app/core/formatting/peso_formatter.dart';
import 'package:kitaza_app/data/models/owner_withdrawal.dart';
import 'package:kitaza_app/data/repositories/withdrawal_repository.dart';
import 'package:kitaza_app/features/reports/reports_screen.dart';
import 'package:kitaza_app/features/reports/widgets/withdrawals_card.dart';

import '../../support/app_harness.dart';
import '../../support/in_memory_database.dart';

/// Phase 12.3: Reports show the money the owner took out.
void main() {
  String peso(double amount) => PesoFormatter.format(amount);

  test('withdrawals add up by local day, newest first', () {
    OwnerWithdrawal at(DateTime when, double amount) =>
        OwnerWithdrawal(id: '$when', amount: amount, occurredAt: when.toUtc());

    final days = WithdrawalsCard.byDay([
      at(DateTime(2026, 3, 10, 18), 100),
      at(DateTime(2026, 3, 10, 9), 50),
      at(DateTime(2026, 3, 8, 12), 20),
    ]);

    expect(days, [
      (DateTime(2026, 3, 10), 150.0),
      (DateTime(2026, 3, 8), 20.0),
    ]);
  });

  testWidgets('Reports list them, even when nothing else happened', (
    tester,
  ) async {
    final phone = await TestPhone.open(
      tester,
      screens: {
        RoutePaths.reports: (BuildContext _) => const ReportsScreen(),
        RoutePaths.withdrawals: (BuildContext _) => const Text('withdrawals'),
      },
    );
    final withdrawals = WithdrawalRepository(
      db: phone.db,
      storeId: testStoreId,
    );
    await withdrawals.record(amount: 150, reason: 'Groceries');
    await withdrawals.record(amount: 50);
    await phone.goTo(tester, RoutePaths.reports);

    await tester.scrollUntilVisible(find.text('Money you took out'), 200);
    expect(find.text('${peso(200)} this period'), findsOneWidget);

    await phone.tapAfterScrolling(tester, find.text('See all'));
    expect(find.text('withdrawals'), findsOneWidget);
  });
}
