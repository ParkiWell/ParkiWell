import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/widgets/accessibility_scope.dart';

void main() {
  testWidgets('follows Reduce Motion on iOS and its changes', (tester) async {
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    late bool still;
    await tester.pumpWidget(
      AccessibilityScope(
        child: Builder(
          builder: (context) {
            still = MediaQuery.disableAnimationsOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(still, isFalse);

    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      reduceMotion: true,
    );
    await tester.pump();
    expect(still, isTrue);

    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pump();
    expect(still, isFalse);

    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pump();
    expect(still, isTrue);
  });

  test('body text grows in full and large titles grow less', () {
    const scaler = AppTextScaler(TextScaler.linear(3.1));
    expect(scaler.scale(17), closeTo(52.7, 0.1));
    expect(scaler.scale(13), closeTo(40.3, 0.1));
    expect(scaler.scale(30), inInclusiveRange(52, 62));
    // A larger style never ends up smaller than the one below it.
    var last = 0.0;
    for (var size = 11.0; size <= 60; size += 1) {
      expect(scaler.scale(size), greaterThan(last), reason: 'at $size');
      last = scaler.scale(size);
    }
  });

  test('smaller text settings and the default stay as they are', () {
    expect(const AppTextScaler(TextScaler.linear(0.8)).scale(30), 24);
    expect(const AppTextScaler(TextScaler.noScaling).scale(30), 30);
  });
}
