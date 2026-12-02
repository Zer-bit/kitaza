import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_spacing.dart';
import '../../data/models/expense.dart';
import '../../data/models/expense_category.dart';
import '../../data/repositories/data_revision.dart';
import '../../data/repositories/expense_repository.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/amount_field.dart';
import '../../shared/widgets/feedback_messenger.dart';
import '../../shared/widgets/page_body.dart';
import '../../shared/widgets/section_header.dart';
import 'widgets/category_picker.dart';

/// Records a new expense, or changes a saved one when [expenseId] is given.
class RecordExpenseScreen extends ConsumerStatefulWidget {
  const RecordExpenseScreen({super.key, this.expenseId});

  final String? expenseId;

  @override
  ConsumerState<RecordExpenseScreen> createState() =>
      _RecordExpenseScreenState();
}

class _RecordExpenseScreenState extends ConsumerState<RecordExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  ExpenseCategory _category = ExpenseCategory.other;
  bool _saving = false;

  /// The expense being changed, once loaded. Its date is kept on save: an
  /// edit corrects the record, it does not move it to today.
  Expense? _editing;
  bool get _isEdit => widget.expenseId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) _load();
  }

  Future<void> _load() async {
    final expense = await ref
        .read(expenseRepositoryProvider)
        .find(widget.expenseId!);
    if (!mounted) return;
    if (expense == null) {
      context.pop();
      return;
    }
    setState(() {
      _editing = expense;
      _category = expense.category;
      _amount.text = AmountField.editable(expense.amount);
      _description.text = expense.description ?? '';
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);

    try {
      await ref
          .read(expenseRepositoryProvider)
          .record(
            id: _editing?.id,
            category: _category,
            amount: double.parse(_amount.text),
            description: _description.text,
            occurredAt: _editing?.occurredAt,
          );

      ref.read(dataRevisionProvider.notifier).localWrite();

      if (!mounted) return;
      FeedbackMessenger.success(
        context,
        _isEdit ? context.l10n.expenseUpdated : context.l10n.expenseRecorded,
      );
      context.pop();
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      FeedbackMessenger.error(context, context.l10n.expenseSaveFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEdit ? context.l10n.expenseEditTitle : context.l10n.expenseTitle,
        ),
      ),
      body: SafeArea(
        child: _isEdit && _editing == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: PageBody(
                  maxWidth: 560,
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AmountField(controller: _amount, autofocus: !_isEdit),
                        AppSpacing.gapXl,
                        SectionHeader(title: context.l10n.expenseWhatFor),
                        CategoryPicker(
                          selected: _category,
                          onChanged: (category) =>
                              setState(() => _category = category),
                        ),
                        AppSpacing.gapXl,
                        TextFormField(
                          controller: _description,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: context.l10n.commonNoteOptional,
                            hintText: context.l10n.expenseNoteHint,
                          ),
                        ),
                        AppSpacing.gapXl,
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(60),
                          ),
                          child: _saving
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(context.l10n.expenseSave),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
