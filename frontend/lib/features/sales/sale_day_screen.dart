import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting/peso_formatter.dart';
import '../../core/formatting/quantity_formatter.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/access_grant.dart';
import '../../data/models/sale.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/async_content.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/money_text.dart';
import '../../shared/widgets/page_body.dart';
import '../authentication/auth_controller.dart';
import 'sale_history_controller.dart';
import 'sale_history_screen.dart';

/// Everything sold on one day: the day's totals, then every sale with its
/// items. Opened from a day card on the Sales screen.
class SaleDayScreen extends ConsumerWidget {
  const SaleDayScreen({super.key, required this.day});

  /// Midnight, local time.
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.dayWithDate(day))),
      body: AsyncContent<List<Sale>>(
        value: ref.watch(saleDayProvider(day)),
        onRetry: () => ref.invalidate(saleDayProvider(day)),
        builder: (sales) => sales.isEmpty
            ? EmptyState(
                icon: Icons.point_of_sale_rounded,
                title: l10n.saleDayEmpty,
                message: '',
              )
            : SaleList(
                sales: sales,
                header: PageBody(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.sm,
                  ),
                  child: _DayTotals(sales: sales),
                ),
              ),
      ),
    );
  }
}

class _DayTotals extends ConsumerWidget {
  const _DayTotals({required this.sales});

  final List<Sale> sales;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final seesProfit = ref.watch(canProvider(Permission.viewProfit));

    final total = sales.fold<double>(0, (sum, sale) => sum + sale.totalAmount);
    final profit = sales.fold<double>(
      0,
      (sum, sale) => sum + sale.profitAmount,
    );
    final items = sales.fold<double>(
      0,
      (sum, sale) =>
          sum + sale.lines.fold<double>(0, (sum, line) => sum + line.quantity),
    );

    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.dashboardSales, style: theme.textTheme.labelLarge),
            MoneyText(total, size: 28),
            AppSpacing.gapXs,
            Text(
              l10n.commonSeparator(
                l10n.dashboardSaleCount(sales.length),
                l10n.saleDayItemsSold(QuantityFormatter.exact(items)),
              ),
              style: theme.textTheme.bodyMedium,
            ),
            if (seesProfit)
              Text(
                l10n.saleProfitAmount(PesoFormatter.format(profit)),
                style: theme.textTheme.bodyMedium,
              ),
          ],
        ),
      ),
    );
  }
}
