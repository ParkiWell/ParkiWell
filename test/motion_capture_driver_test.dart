import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_capture_driver.dart';

/// A camera that stops without an error.
void main() {
  late int silences;
  late MotionFrameWatch watch;
  setUp(() {
    silences = 0;
    watch = MotionFrameWatch(() => silences += 1);
  });
  tearDown(() => watch.stop());

  Future<void> seconds(WidgetTester tester, int count) async {
    for (int second = 0; second < count; second += 1) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('reports once when frames stop arriving', (tester) async {
    watch.start();
    for (int second = 0; second < 10; second += 1) {
      watch.onFrame();
      await seconds(tester, 1);
    }
    expect(silences, 0);
    await seconds(tester, 5);
    expect(silences, 1);
    await seconds(tester, 20);
    expect(silences, 1);
  });

  testWidgets('waits while something else covers the app', (tester) async {
    watch.start();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await seconds(tester, 30);
    expect(silences, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await seconds(tester, 5);
    expect(silences, 1);
  });

  testWidgets('says nothing after it stops', (tester) async {
    watch.start();
    await seconds(tester, 2);
    watch.stop();
    await seconds(tester, 30);
    expect(silences, 0);
  });
}
