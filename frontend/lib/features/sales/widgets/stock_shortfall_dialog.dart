import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/route_paths.dart';
import '../../../core/formatting/quantity_formatter.dart';
import '../../../data/models/access_grant.dart';
import '../../../data/repositories/product_repository.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/auth_controller.dart';
import '../sale_cart_controller.dart';

/// What the counter says when a counted item has run out: how many there
/// are, and a way straight to adding stock for someone who may. A helper who
/// may not edit products is told to ask the owner instead.
abstract final class StockShortfallDialog {
  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    required String productId,
    required String productName,
    required double available,
  }) async {
    final l10n = context.l10n;
    final canRestock = ref.read(canProvider(Permission.manageProducts));
    final title = available <= 0
        ? l10n.saleStockNone(productName)
        : l10n.saleStockOnly(productName, QuantityFormatter.exact(available));

    final addStock = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(
          canRestock
              ? '${l10n.saleStockAddFirst}\n\n${l10n.saleStockCountedHint}'
              : '${l10n.saleStockAskOwner}\n\n${l10n.saleStockCountedHint}',
        ),
        actions: canRestock
            ? [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(l10n.saleStockNotNow),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(l10n.saleStockAdd),
                ),
              ]
            : [
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(l10n.saleStockOk),
                ),
              ],
      ),
    );
    if (addStock != true || !context.mounted) return;

    // The sale stays as it is while the owner sets the count, and the cart
    // learns the new count on the way back.
    await context.push('${RoutePaths.productEditor}?id=$productId');
    final product = await ref.read(productRepositoryProvider).find(productId);
    if (product != null) {
      ref.read(saleCartProvider.notifier).refreshStock(product);
    }
  }
}
