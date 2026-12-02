import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/l10n/generated/app_localizations.dart';

/// Phase 11.2 and 11.3: the words an owner reads about money, in both
/// languages. No percentages to interpret, and a guide that points at the
/// labels the screen really shows.
void main() {
  for (final code in ['en', 'fil']) {
    final l10n = lookupAppLocalizations(Locale(code));

    test('$code health reasons speak in pesos, not percentages', () {
      for (final reason in [
        l10n.healthReasonHealthyMargin(25),
        l10n.healthReasonThinMargin(6),
        l10n.healthReasonVeryThinMargin(2),
      ]) {
        expect(reason, isNot(contains('%')));
        expect(reason, contains('₱100'));
      }
    });

    test('$code guide no longer says stock is an expense', () {
      expect(
        l10n.guideMoneyGoingOutStep2Body,
        contains(l10n.productStock),
        reason: 'it names the field where stock is really changed',
      );
      expect(
        l10n.guideMoneyGoingOutStep2Body,
        contains(l10n.commonSettings),
        reason: 'and says where the keypad share is set',
      );
    });

    test('$code guide names the labels the screen shows', () {
      final body = l10n.guideReadingYourNumbersStep2Body;
      expect(body, contains(l10n.dashboardHowCounted));
      expect(body, contains(l10n.dashboardYouEarned));
    });
  }
}
