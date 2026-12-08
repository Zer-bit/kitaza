import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/shared/widgets/confirm_delete_dialog.dart';

import '../support/localized.dart';

/// Phase 12.1: one delete box everywhere. ✕ closes it, the only button is
/// red and deletes.
void main() {
  Future<bool?> ask(WidgetTester tester, Future<void> Function() act) async {
    bool? answer;
    await tester.pumpWidget(
      localized(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => answer = await ConfirmDeleteDialog.show(
                context,
                title: 'Delete this sale?',
                message: 'The amount is removed from your totals.',
                deleteLabel: 'Delete',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await act();
    await tester.pumpAndSettle();
    return answer;
  }

  testWidgets('✕ closes it without deleting, and there is no Keep it', (
    tester,
  ) async {
    final answer = await ask(tester, () async {
      expect(find.text('Keep it'), findsNothing);
      expect(find.byType(TextButton), findsOneWidget, reason: 'only "open"');
      await tester.tap(find.byIcon(Icons.close_rounded));
    });
    expect(answer, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the one button is red and deletes', (tester) async {
    final answer = await ask(tester, () async {
      final button = find.widgetWithText(FilledButton, 'Delete');
      final context = tester.element(button);
      final style = tester.widget<FilledButton>(button).style!;
      expect(
        style.backgroundColor!.resolve({}),
        Theme.of(context).colorScheme.error,
      );
      await tester.tap(button);
    });
    expect(answer, isTrue);
  });
}
