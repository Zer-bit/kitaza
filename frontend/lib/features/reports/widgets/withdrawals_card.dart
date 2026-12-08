import 'package:flutter/material.dart';

import '../../../core/formatting/peso_formatter.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../data/models/owner_withdrawal.dart';
import '../../../l10n/l10n.dart';

/// Money the owner took out in the period: the total, then one bar per day
/// it happened, longest bar for the biggest day. Drawn with plain boxes like
/// the rest of Reports; a chart package would be weight for a few rows.
class WithdrawalsCard extends StatelessWidget {
  const WithdrawalsCard({super.key, required this.withdrawals, this.onSeeAll});

  /// Newest first.
  final List<OwnerWithdrawal> withdrawals;

  /// Opens Withdrawals; null for someone who may not record them.
  final VoidCallback? onSeeAll;

  /// The most days shown; a month of daily withdrawals would push the rest
  /// of Reports off the screen, and "See all" lists every one.
  static const int maxDays = 7;

  /// Totals by local day, newest first.
  static List<(DateTime, double)> byDay(List<OwnerWithdrawal> withdrawals) {
    final totals = <DateTime, double>{};
    for (final withdrawal in withdrawals) {
      final local = withdrawal.occurredAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      totals[day] = (totals[day] ?? 0) + withdrawal.amount;
    }
    final days = totals.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final day in days) (day, totals[day]!)];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final days = byDay(withdrawals);
    final shown = days.take(maxDays).toList();
    final total = withdrawals.fold<double>(0, (sum, w) => sum + w.amount);
    final biggest = shown.fold<double>(
      0,
      (most, day) => day.$2 > most ? day.$2 : most,
    );

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l10n.reportWithdrawalsTitle,
                  style: theme.textTheme.titleMedium,
                ),
                if (onSeeAll != null)
                  TextButton(
                    onPressed: onSeeAll,
                    child: Text(l10n.reportWithdrawalsSeeAll),
                  ),
              ],
            ),
            Text(
              l10n.reportWithdrawalsTotal(PesoFormatter.format(total)),
              style: theme.textTheme.bodyMedium,
            ),
            AppSpacing.gapMd,
            for (final (day, amount) in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.dayWithDate(day),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          PesoFormatter.format(amount),
                          style: theme.textTheme.titleSmall,
                        ),
                      ],
                    ),
                    AppSpacing.gapXs,
                    // The bar is decoration for the figure beside it, so a
                    // screen reader reads the row and skips the bar.
                    ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: AppRadius.pillAll,
                        child: LinearProgressIndicator(
                          value: biggest == 0 ? 0 : amount / biggest,
                          minHeight: 8,
                          color: theme.colorScheme.tertiary,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
