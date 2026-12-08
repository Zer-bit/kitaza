import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/route_paths.dart';
import '../../core/formatting/peso_formatter.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/access_grant.dart';
import '../../data/models/report_period.dart';
import '../../data/models/sale.dart';
import '../../data/models/sale_day.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/async_content.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/money_text.dart';
import '../../shared/widgets/page_body.dart';
import '../authentication/auth_controller.dart';
import '../dashboard/dashboard_controller.dart';
import '../dashboard/widgets/period_selector.dart';
import 'sale_history_controller.dart';
import 'widgets/sale_card.dart';

/// Today lists its sales one by one. A week or a month is read day by day:
/// one card per day, each opening that day's page.
class SaleHistoryScreen extends ConsumerWidget {
  const SaleHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(selectedPeriodProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.navSales)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(RoutePaths.recordSale),
        icon: const Icon(Icons.add_rounded),
        label: Text(context.l10n.actionAddSale),
      ),
      body: Column(
        children: [
          PageBody(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: PeriodSelector(
              selected: period,
              onChanged: (period) =>
                  ref.read(selectedPeriodProvider.notifier).select(period),
            ),
          ),
          Expanded(
            child: period == ReportPeriod.today
                ? const _TodaysSales()
                : const _SaleDays(),
          ),
        ],
      ),
    );
  }
}

class _TodaysSales extends ConsumerWidget {
  const _TodaysSales();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncContent<List<Sale>>(
      value: ref.watch(saleHistoryProvider),
      onRetry: () => ref.invalidate(saleHistoryProvider),
      builder: (items) =>
          items.isEmpty ? const _NoSales() : SaleList(sales: items),
    );
  }
}

class _SaleDays extends ConsumerWidget {
  const _SaleDays();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncContent<List<SaleDay>>(
      value: ref.watch(saleDaysProvider),
      onRetry: () => ref.invalidate(saleDaysProvider),
      builder: (days) {
        if (days.isEmpty) return const _NoSales();
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: days.length,
          separatorBuilder: (_, _) => AppSpacing.gapSm,
          itemBuilder: (context, index) => PageBody(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: SaleDayCard(day: days[index]),
          ),
        );
      },
    );
  }
}

/// Sales as cards, used by Today and by a day's page.
class SaleList extends StatelessWidget {
  const SaleList({super.key, required this.sales, this.header});

  final List<Sale> sales;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: sales.length + (header == null ? 0 : 1),
      separatorBuilder: (_, _) => AppSpacing.gapSm,
      itemBuilder: (context, index) {
        if (header != null && index == 0) return header!;
        final sale = sales[index - (header == null ? 0 : 1)];
        return PageBody(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: SaleCard(sale: sale),
        );
      },
    );
  }
}

class _NoSales extends StatelessWidget {
  const _NoSales();

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.point_of_sale_rounded,
      title: context.l10n.saleHistoryEmptyTitle,
      message: context.l10n.saleHistoryEmptyMessage,
      actionLabel: context.l10n.saleHistoryEmptyAction,
      onAction: () => context.push(RoutePaths.recordSale),
    );
  }
}

class SaleDayCard extends ConsumerWidget {
  const SaleDayCard({super.key, required this.day});

  final SaleDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final seesProfit = ref.watch(canProvider(Permission.viewProfit));

    return Semantics(
      button: true,
      hint: l10n.saleDayOpenHint,
      child: Card(
        child: InkWell(
          onTap: () => context.push(RoutePaths.saleDayFor(day.day)),
          borderRadius: AppRadius.cardAll,
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.dayWithDate(day.day),
                        style: theme.textTheme.titleMedium,
                      ),
                      AppSpacing.gapXs,
                      Text(
                        l10n.dashboardSaleCount(day.saleCount),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(day.salesTotal, size: 18),
                    if (seesProfit)
                      Text(
                        l10n.saleProfitAmount(PesoFormatter.format(day.profit)),
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
                const SizedBox(width: AppSpacing.sm),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
