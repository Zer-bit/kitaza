import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../l10n/l10n.dart';
import 'confirm_delete_dialog.dart';

/// A list row the user can swipe away to delete. It asks through the same
/// box as every Delete button, then hides itself at once: Flutter needs a
/// swiped-away row out of the list before the list reloads from the
/// database, and a rebuild in between used to fail.
///
/// Give the row that holds it a key from the record's id, so a hidden row's
/// state cannot pass to the record that takes its place in the list.
class SwipeToDelete extends StatefulWidget {
  const SwipeToDelete({
    super.key,
    required this.id,
    required this.onDelete,
    required this.child,
    this.enabled = true,
  });

  /// The record's id, which keys the swipe.
  final String id;

  /// Deletes the record; runs once the user has said yes.
  final Future<void> Function() onDelete;

  /// False for someone who may not delete: the row does not move.
  final bool enabled;

  final Widget child;

  @override
  State<SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<SwipeToDelete> {
  bool _deleted = false;

  @override
  Widget build(BuildContext context) {
    if (_deleted) return const SizedBox.shrink();
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;

    return Dismissible(
      key: ValueKey(widget.id),
      direction: widget.enabled
          ? DismissDirection.endToStart
          : DismissDirection.none,
      // One slip of the thumb used to delete a record without a word.
      confirmDismiss: (_) => ConfirmDeleteDialog.show(
        context,
        title: l10n.recordDeleteTitle,
        message: l10n.recordDeleteMessage,
        deleteLabel: l10n.recordDelete,
      ),
      onDismissed: (_) {
        setState(() => _deleted = true);
        widget.onDelete();
      },
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: AppSpacing.lg),
        color: colors.errorContainer,
        child: Icon(
          Icons.delete_outline_rounded,
          color: colors.onErrorContainer,
        ),
      ),
      child: widget.child,
    );
  }
}
