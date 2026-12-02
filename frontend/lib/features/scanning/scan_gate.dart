/// Decides whether a barcode the camera sees is a new scan.
///
/// The camera reports the same barcode several times a second for as long as
/// it is in view, and focusing can keep it there for seconds. A code counts
/// again only once it has been out of view for [goneFor]: the cashier moves
/// the item away and back, the way a checkout scanner works. Each code is
/// tracked on its own, so two items in the frame together do not take turns
/// being added.
class ScanGate {
  ScanGate({
    DateTime Function()? clock,
    this.goneFor = const Duration(milliseconds: 800),
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration goneFor;

  final Map<String, DateTime> _lastSeen = {};

  /// Records that [codes] are in view and returns the ones that just came
  /// into it, in the order given.
  List<String> admit(Iterable<String> codes) {
    final now = _clock();
    _forgetGone(now);

    final admitted = <String>[];
    for (final code in codes) {
      if (!_lastSeen.containsKey(code) && !admitted.contains(code)) {
        admitted.add(code);
      }
      _lastSeen[code] = now;
    }
    return admitted;
  }

  /// Keeps codes already in view from timing out while a scan is being
  /// handled, without admitting anything new.
  void stillInView(Iterable<String> codes) {
    final now = _clock();
    for (final code in codes) {
      if (_lastSeen.containsKey(code)) _lastSeen[code] = now;
    }
  }

  void _forgetGone(DateTime now) =>
      _lastSeen.removeWhere((_, seen) => now.difference(seen) >= goneFor);
}
