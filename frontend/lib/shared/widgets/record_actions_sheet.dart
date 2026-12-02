import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../l10n/l10n.dart';
import 'money_text.dart';

/// What tapping a saved expense or withdrawal opens: the record, and plain
/// Edit and Delete buttons. Swiping still deletes, but most owners never
/// discover a swipe, so the buttons are the way that is always there.
abstract final class RecordActionsSheet {
  /// Pass null for an action the person may not take; with neither, nothing
  /// opens. Delete asks first.
  static Future<void> show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required double amount,
    VoidCallback? onEdit,
    Future<void> Function()? onDelete,
  }) async {
    if (onEdit == null && onDelete == null) return;

    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(sheetContext).textTheme.titleLarge),
              Text(
                subtitle,
                style: Theme.of(sheetContext).textTheme.bodyMedium,
              ),
              AppSpacing.gapMd,
              MoneyText(amount, size: 28),
              AppSpacing.gapXl,
              if (onEdit != null)
                FilledButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, _Choice.edit),
                  icon: const Icon(Icons.edit_rounded),
                  label: Text(sheetContext.l10n.recordEdit),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                ),
              if (onEdit != null && onDelete != null) AppSpacing.gapMd,
              if (onDelete != null)
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, _Choice.delete),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(sheetContext.l10n.recordDelete),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    foregroundColor: Theme.of(sheetContext).colorScheme.error,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (!context.mounted) return;
    switch (choice) {
      case _Choice.edit:
        onEdit!();
      case _Choice.delete:
        if (await _confirmDelete(context)) await onDelete!();
      case null:
        break;
    }
  }

  static Future<bool> _confirmDelete(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.recordDeleteTitle),
        content: Text(l10n.recordDeleteMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.recordDeleteKeep),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.recordDelete),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

enum _Choice { edit, delete }
