import 'package:flutter_test/flutter_test.dart';
import 'package:kitaza_app/features/scanning/scan_gate.dart';

/// The camera reports a barcode about every quarter second while it is in
/// view. These tests replay that with a clock the test moves by hand.
void main() {
  late DateTime now;
  late ScanGate gate;

  setUp(() {
    now = DateTime(2026, 12, 2, 9);
    gate = ScanGate(clock: () => now);
  });

  /// The camera seeing [codes] every 250 ms for [duration], returning how
  /// many items were added.
  int holdInView(List<String> codes, Duration duration) {
    var added = 0;
    final end = now.add(duration);
    while (!now.isAfter(end)) {
      added += gate.admit(codes).length;
      now = now.add(const Duration(milliseconds: 250));
    }
    return added;
  }

  void lookAway(Duration duration) => now = now.add(duration);

  test('a barcode held in view for ten seconds is one item', () {
    expect(holdInView(['4801981116072'], const Duration(seconds: 10)), 1);
  });

  test('moving the item away and back adds it again', () {
    expect(holdInView(['coke'], const Duration(seconds: 1)), 1);
    lookAway(const Duration(seconds: 1));
    expect(holdInView(['coke'], const Duration(seconds: 1)), 1);
  });

  test('a moment out of focus is not a second scan', () {
    expect(holdInView(['coke'], const Duration(seconds: 1)), 1);
    lookAway(const Duration(milliseconds: 500));
    expect(holdInView(['coke'], const Duration(seconds: 1)), 0);
  });

  test('two different items one after the other are both added', () {
    expect(gate.admit(['coke']), ['coke']);
    now = now.add(const Duration(milliseconds: 250));
    expect(gate.admit(['skyflakes']), ['skyflakes']);
  });

  test('two items in the frame together are added once each', () {
    var added = 0;
    for (var i = 0; i < 20; i++) {
      // The camera often reports only one of the two in a given frame.
      added += gate.admit([i.isEven ? 'coke' : 'skyflakes']).length;
      now = now.add(const Duration(milliseconds: 250));
    }
    expect(added, 2);
  });

  test('a code kept in view while a scan is handled does not come back', () {
    expect(gate.admit(['coke']), ['coke']);
    for (var i = 0; i < 8; i++) {
      now = now.add(const Duration(milliseconds: 250));
      gate.stillInView(['coke']);
    }
    now = now.add(const Duration(milliseconds: 250));
    expect(gate.admit(['coke']), isEmpty);
  });

  test('a new code seen while a scan is handled is not swallowed', () {
    gate.stillInView(['skyflakes']);
    expect(gate.admit(['skyflakes']), ['skyflakes']);
  });
}
