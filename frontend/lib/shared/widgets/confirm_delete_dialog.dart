import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';

/// The one box every delete asks through: sales, products, expenses and
/// withdrawals. ✕ in the corner closes it; the only button is a red one that
/// deletes. A second, neutral button beside it was too easy to read as the
/// one to press.
abstract final class ConfirmDeleteDialog {
  /// True only when the red button was pressed.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    required String deleteLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          titlePadding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.xl,
            AppSpacing.md,
            AppSpacing.sm,
            0,
          ),
          title: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(title),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                icon: const Icon(Icons.close_rounded),
                tooltip: MaterialLocalizations.of(dialogContext)
                    .closeButtonTooltip,
              ),
            ],
          ),
          content: Text(message),
          actionsPadding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            0,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.pop(dialogContext, true),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(deleteLabel),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                ),
              ),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }
}
