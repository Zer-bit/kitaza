import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatting/day_formatter.dart';
import '../../../core/formatting/peso_formatter.dart';
import '../../../core/formatting/quantity_formatter.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../data/models/access_grant.dart';
import '../../../data/models/sale.dart';
import '../../../data/repositories/data_revision.dart';
import '../../../data/repositories/sale_repository.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/widgets/confirm_delete_dialog.dart';
import '../../../shared/widgets/feedback_messenger.dart';
import '../../../shared/widgets/money_text.dart';
import '../../authentication/auth_controller.dart';
import '../../receipts/receipt_sheet.dart';

/// One sale with everything in it: when, how it was paid, each item, the
/// total and (for someone allowed) the profit. Tapping opens the receipt;
/// Delete is a plain button for someone who may delete, not a long-press.
class SaleCard extends ConsumerWidget {
  const SaleCard({super.key, required this.sale});

  final Sale sale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final seesProfit = ref.watch(canProvider(Permission.viewProfit));
    final mayDelete = ref.watch(canProvider(Permission.deleteRecords));

    return Card(
      child: InkWell(
        onTap: () => ReceiptSheet.show(context, sale),
        borderRadius: AppRadius.cardAll,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          saleSummary(sale, l10n),
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          l10n.commonSeparator(
                            DayFormatter.timeOfDay(sale.occurredAt),
                            l10n.paymentMethod(sale.paymentMethod),
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // Flexible so large text wraps the profit line instead of
                  // pushing past the card's edge.
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        MoneyText(sale.totalAmount, size: 17),
                        if (seesProfit)
                          Text(
                            l10n.saleProfitAmount(
                              PesoFormatter.format(sale.profitAmount),
                            ),
                            style: theme.textTheme.bodySmall,
                            textAlign: TextAlign.end,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (sale.lines.isNotEmpty) ...[
                AppSpacing.gapSm,
                for (final line in sale.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    // Name and quantity stack, total beside them: three
                    // things on one line overflowed at large text sizes.
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.displayProductName(line.productName),
                                style: theme.textTheme.bodyMedium,
                              ),
                              Text(
                                l10n.saleLineQuantityPrice(
                                  QuantityFormatter.exact(line.quantity),
                                  PesoFormatter.format(line.unitPrice),
                                ),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Text(
                          PesoFormatter.format(line.lineTotal),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
              ],
              if (mayDelete)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => _delete(context, ref),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: Text(l10n.recordDelete),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: l10n.saleVoidTitle,
      message: l10n.saleVoidMessage,
      deleteLabel: l10n.saleVoidConfirm,
    );
    if (!confirmed || !context.mounted) return;

    await ref.read(saleRepositoryProvider).voidSale(sale.id);
    ref.read(dataRevisionProvider.notifier).localWrite();

    if (context.mounted) FeedbackMessenger.success(context, l10n.saleVoided);
  }
}

/// A sale in a few words: the product when there is one line, otherwise a
/// count.
String saleSummary(Sale sale, AppLocalizations l10n) =>
    switch (sale.lines.length) {
      0 => l10n.saleGeneric,
      1 => l10n.displayProductName(sale.lines.first.productName),
      final count => l10n.saleItemCount(count),
    };
