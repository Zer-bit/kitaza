import 'package:flutter/material.dart';

import '../../../core/formatting/peso_formatter.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/dashboard_summary.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/stat_card.dart';

/// The money section: what the owner earned, big, then the two figures it
/// comes from, and one link that explains it in a sentence. No percentages
/// and no figure that is not part of the one above it.
class MoneySummary extends StatelessWidget {
  const MoneySummary({
    super.key,
    required this.summary,
    required this.seesProfit,
    this.onWithdrawalsTap,
  });

  final DashboardSummary summary;

  /// Opens Withdrawals; null for someone who may not record them.
  final VoidCallback? onWithdrawalsTap;

  /// Without it, only takings are shown: the other figures are worked out
  /// from costs this phone was never sent.
  final bool seesProfit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sales = StatCard(
      label: l10n.dashboardSales,
      amount: summary.salesTotal,
      icon: Icons.trending_up_rounded,
      caption: l10n.dashboardSaleCount(summary.saleCount),
    );
    if (!seesProfit) return sales;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EarnedCard(profit: summary.netProfit),
        if (summary.withdrawalsTotal > 0) ...[
          AppSpacing.gapSm,
          _TakenOutCard(summary: summary, onTap: onWithdrawalsTap),
        ],
        AppSpacing.gapMd,
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: sales),
              AppSpacing.gapMd,
              Expanded(
                child: StatCard(
                  label: l10n.dashboardExpenses,
                  amount: summary.expensesTotal,
                  icon: Icons.trending_down_rounded,
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => HowCountedSheet.show(context, summary),
            icon: const Icon(Icons.help_outline_rounded),
            label: Text(l10n.dashboardHowCounted),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          ),
        ),
      ],
    );
  }
}

/// "You earned ₱200" in green, or "You lost ₱50" in red. A loss is written
/// as a loss rather than as a minus sign, which owners misread.
class _EarnedCard extends StatelessWidget {
  const _EarnedCard({required this.profit});

  final double profit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final lost = profit < 0;
    final color = lost
        ? (isLight ? AppPalette.alert : AppPalette.alertDark)
        : (isLight ? AppPalette.good : AppPalette.goodDark);
    final label = lost
        ? context.l10n.dashboardYouLost
        : context.l10n.dashboardYouEarned;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  lost ? Icons.south_east_rounded : Icons.savings_outlined,
                  size: 20,
                  color: color,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(label, style: theme.textTheme.titleMedium),
              ],
            ),
            AppSpacing.gapSm,
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                PesoFormatter.format(profit.abs()),
                style: AppTypography.money(color, 40),
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "You took out ₱150 · Left in the business ₱50": the subtraction owners
/// expect, kept beside "You earned" rather than inside it, so profit stays
/// a measure of the store and not of what the household needed that week.
class _TakenOutCard extends StatelessWidget {
  const _TakenOutCard({required this.summary, this.onTap});

  final DashboardSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    // Wraps the amount under its label when large text leaves no room
    // beside it.
    Widget line(String label, Widget amount) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      children: [
        Text(label, style: theme.textTheme.bodyLarge),
        amount,
      ],
    );

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.cardAll,
        child: Padding(
          padding: AppSpacing.cardPadding,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    line(
                      l10n.dashboardTookOut,
                      Text(
                        PesoFormatter.format(summary.withdrawalsTotal),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    AppSpacing.gapXs,
                    line(
                      l10n.dashboardLeftInBusiness,
                      MoneyText(
                        summary.leftInBusiness,
                        size: 18,
                        colorBySign: true,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: AppSpacing.sm),
                const Icon(Icons.chevron_right_rounded),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One sentence built from the owner's own numbers, the way we would explain
/// it to them in person. Says "about" when keypad sales make the puhunan an
/// estimate.
abstract final class HowCountedSheet {
  static Future<void> show(BuildContext context, DashboardSummary summary) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: _HowCounted(summary: summary),
        ),
      ),
    );
  }

  /// The sentence itself, kept apart so it can be tested word for word.
  static String sentence(AppLocalizations l10n, DashboardSummary summary) {
    final estimate = summary.costOfGoodsIsEstimate;
    final profit = summary.netProfit;
    final cost = PesoFormatter.format(summary.costOfGoods);
    final result = PesoFormatter.format(profit.abs());

    return [
      l10n.countSold(PesoFormatter.format(summary.salesTotal)),
      estimate ? l10n.countCostAbout(cost) : l10n.countCost(cost),
      l10n.countSpent(PesoFormatter.format(summary.expensesTotal)),
      switch ((profit < 0, estimate)) {
        (false, false) => l10n.countEarned(result),
        (false, true) => l10n.countEarnedAbout(result),
        (true, false) => l10n.countLost(result),
        (true, true) => l10n.countLostAbout(result),
      },
    ].join(' ');
  }

  /// What taking money out left, in the owner's numbers; null when nothing
  /// was taken out.
  static String? takenOutSentence(
    AppLocalizations l10n,
    DashboardSummary summary,
  ) {
    if (summary.withdrawalsTotal <= 0) return null;
    final taken = PesoFormatter.format(summary.withdrawalsTotal);
    final left = summary.leftInBusiness;
    return left >= 0
        ? l10n.countLeft(taken, PesoFormatter.format(left))
        : l10n.countTookMore(taken, PesoFormatter.format(-left));
  }
}

class _HowCounted extends StatelessWidget {
  const _HowCounted({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final missing = summary.uncostedProductIds.length;

    final takenOut = HowCountedSheet.takenOutSentence(l10n, summary);
    final notes = [
      ?takenOut,
      if (summary.costOfGoodsIsEstimate)
        l10n.countKeypadNote(summary.typedSaleCostPercent),
      if (missing > 0) l10n.countMissingCostNote(missing),
      l10n.countStockNote,
      if (summary.withdrawalsTotal > 0)
        l10n.countWithdrawalNote(
          PesoFormatter.format(summary.withdrawalsTotal),
        ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.dashboardHowCounted, style: theme.textTheme.titleLarge),
        AppSpacing.gapMd,
        Text(
          HowCountedSheet.sentence(l10n, summary),
          style: theme.textTheme.bodyLarge,
        ),
        for (final note in notes) ...[
          AppSpacing.gapMd,
          Text(note, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}
