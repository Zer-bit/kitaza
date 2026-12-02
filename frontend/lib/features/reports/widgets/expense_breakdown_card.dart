import 'package:flutter/material.dart';

import '../../../core/formatting/peso_formatter.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../data/models/report_models.dart';
import '../../../l10n/l10n.dart';

class ExpenseBreakdownCard extends StatelessWidget {
  const ExpenseBreakdownCard({super.key, required this.slices});

  final List<ExpenseSlice> slices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.reportExpenseBreakdown,
              style: theme.textTheme.titleMedium,
            ),
            AppSpacing.gapMd,
            for (final slice in slices)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.expenseCategory(slice.category),
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    SizedBox(
                      width: 96,
                      child: Text(
                        PesoFormatter.plain(slice.totalAmount),
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.right,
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
