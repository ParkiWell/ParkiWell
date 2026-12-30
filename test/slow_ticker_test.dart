import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/slow_ticker.dart';

void main() {
  testWidgets('calls about 30 times a second and asks for no frame', (
    tester,
  ) async {
    final calls = <Duration>[];
    final ticker = SlowTicker(calls.add);
    addTearDown(ticker.dispose);
    await tester.pumpWidget(const SizedBox());

    ticker.run(true);
    await tester.pump(const Duration(seconds: 1));
    expect(calls.length, inInclusiveRange(29, 31));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('keeps its time while stopped, and starts again at zero', (
    tester,
  ) async {
    final calls = <Duration>[];
    final ticker = SlowTicker(calls.add);
    addTearDown(ticker.dispose);

    ticker.run(true);
    await tester.pump(const Duration(milliseconds: 330));
    final stoppedAt = calls.last;
    expect(stoppedAt, const Duration(milliseconds: 330));

    ticker.run(false);
    expect(ticker.isRunning, isFalse);
    final count = calls.length;
    await tester.pump(const Duration(seconds: 5));
    expect(calls, hasLength(count));

    ticker.run(true);
    await tester.pump(SlowTicker.interval);
    expect(calls.last, stoppedAt + SlowTicker.interval);

    ticker.restart();
    expect(ticker.isRunning, isTrue);
    await tester.pump(SlowTicker.interval);
    expect(calls.last, SlowTicker.interval);
  });
}
