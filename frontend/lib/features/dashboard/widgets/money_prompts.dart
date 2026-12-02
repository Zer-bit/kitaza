import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/route_paths.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../data/models/dashboard_summary.dart';
import '../../../data/models/product.dart';
import '../../../data/repositories/product_repository.dart';
import '../../../l10n/l10n.dart';
import '../../settings/widgets/typed_share_card.dart';

/// Items sold this period with no cost price count their whole price as
/// earned. Rather than hide that, the dashboard asks for the missing
/// puhunan, and opens exactly those items.
class MissingCostCard extends StatelessWidget {
  const MissingCostCard({super.key, required this.productIds});

  final List<String> productIds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        onTap: () => _MissingCostSheet.show(context, productIds),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.tertiaryContainer,
          child: Icon(
            Icons.edit_note_rounded,
            color: theme.colorScheme.onTertiaryContainer,
          ),
        ),
        title: Text(context.l10n.dashboardMissingCost(productIds.length)),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

abstract final class _MissingCostSheet {
  static Future<void> show(BuildContext context, List<String> productIds) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _MissingCostList(productIds: productIds),
    );
  }
}

class _MissingCostList extends ConsumerWidget {
  const _MissingCostList({required this.productIds});

  final List<String> productIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final repository = ref.watch(productRepositoryProvider);

    return SafeArea(
      child: FutureBuilder<List<Product?>>(
        future: Future.wait(productIds.map(repository.find)),
        builder: (context, snapshot) {
          final products = [...?snapshot.data?.nonNulls];
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Text(
                  l10n.dashboardMissingCostTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Text(l10n.dashboardMissingCostHint),
              ),
              if (snapshot.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(child: CircularProgressIndicator()),
                ),
              for (final product in products)
                ListTile(
                  title: Text(product.name),
                  trailing: const Icon(Icons.edit_rounded),
                  onTap: () {
                    Navigator.pop(context);
                    context.push(
                      '${RoutePaths.productEditor}?id=${product.id}',
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Asked once, the first time keypad sales are in the figures and the owner
/// has not said how much of them is puhunan. Answering, either way, is what
/// makes it go away.
class TypedShareQuestionCard extends ConsumerWidget {
  const TypedShareQuestionCard({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final percent = summary.typedSaleCostPercent;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.dialpad_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    l10n.dashboardTypedShareQuestion(percent),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
            AppSpacing.gapMd,
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      TypedShareEditor.change(context, ref, percent),
                  child: Text(l10n.dashboardTypedShareChange),
                ),
                FilledButton(
                  onPressed: () => TypedShareEditor.save(context, ref, percent),
                  child: Text(l10n.dashboardTypedShareYes),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
