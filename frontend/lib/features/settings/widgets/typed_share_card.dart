import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/dao/costing_dao.dart';
import '../../../data/repositories/data_revision.dart';
import '../../../data/repositories/store_scope.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/widgets/feedback_messenger.dart';
import '../../authentication/auth_controller.dart';

/// The share of every keypad sale counted as puhunan, as Kitaza uses it:
/// the owner's answer, or the suggestion until they give one.
final typedShareProvider =
    FutureProvider.autoDispose<({int percent, bool answered})>((ref) {
      ref.watch(dataRevisionProvider);
      ref.watch(currentSessionProvider);
      return CostingDao(ref.watch(databaseProvider))
          .typedSaleCostPercent(ref.watch(activeStoreIdProvider));
    });

/// Settings → Counting your money. Owner only, offline and cloud alike.
class TypedShareCard extends ConsumerWidget {
  const TypedShareCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final share = ref.watch(typedShareProvider).value;

    return Card(
      child: ListTile(
        leading: const Icon(Icons.dialpad_rounded),
        title: Text(l10n.typedShareTitle),
        subtitle: share == null
            ? null
            : Text(
                share.answered
                    ? l10n.typedShareValue(share.percent)
                    : l10n.typedShareGuess(share.percent),
              ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: share == null
            ? null
            : () => TypedShareEditor.change(context, ref, share.percent),
      ),
    );
  }
}

/// Asking and saving the share, shared by Settings and the dashboard card.
abstract final class TypedShareEditor {
  /// Opens the question with [current] filled in, and saves the answer.
  static Future<void> change(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final answer = await showDialog<int>(
      context: context,
      builder: (_) => _TypedShareDialog(initial: current),
    );
    if (answer == null || !context.mounted) return;
    await save(context, ref, answer);
  }

  /// Saves [percent] as the owner's answer. Every figure that uses it is
  /// re-read, past keypad sales included: it is applied when the numbers are
  /// read, never stored on a sale.
  static Future<void> save(
    BuildContext context,
    WidgetRef ref,
    int percent,
  ) async {
    final l10n = context.l10n;
    try {
      await ref.read(authControllerProvider.notifier).setTypedSaleCost(percent);
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        FeedbackMessenger.success(context, l10n.typedShareSaved(percent));
      }
    } on Object catch (error) {
      if (context.mounted) {
        FeedbackMessenger.error(context, l10n.failure(error));
      }
    }
  }
}

class _TypedShareDialog extends StatefulWidget {
  const _TypedShareDialog({required this.initial});

  final int initial;

  @override
  State<_TypedShareDialog> createState() => _TypedShareDialogState();
}

class _TypedShareDialogState extends State<_TypedShareDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _value = TextEditingController(text: '${widget.initial}');

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, int.parse(_value.text));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.typedShareTitle),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.typedShareQuestion),
            const SizedBox(height: 16),
            TextFormField(
              controller: _value,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              decoration: InputDecoration(
                prefixText: '₱ ',
                suffixText: l10n.typedShareSuffix,
              ),
              validator: (text) {
                final value = int.tryParse(text ?? '');
                return value == null || value < 0 || value > 100
                    ? l10n.typedShareInvalid
                    : null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l10n.commonSave)),
      ],
    );
  }
}
