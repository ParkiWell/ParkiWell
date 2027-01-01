import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/accessibility_scope.dart';

import 'phone.dart';

void main() {
  testWidgets('Bold Text makes each weight one step heavier', (tester) async {
    late BuildContext page;
    final home = Builder(
      builder: (context) {
        page = context;
        return const SizedBox();
      },
    );
    for (final (dark, contrast) in [
      (false, false),
      (false, true),
      (true, false),
      (true, true),
    ]) {
      await pumpOnPhone(tester, home, dark: dark, highContrast: contrast);
      await tester.pumpAndSettle();
      final before = Theme.of(page);

      await pumpOnPhone(
        tester,
        home,
        dark: dark,
        highContrast: contrast,
        boldText: true,
      );
      await tester.pumpAndSettle();
      final after = Theme.of(page);

      for (final (thin, thick) in [
        (before.textTheme.bodyLarge, after.textTheme.bodyLarge),
        (before.textTheme.titleMedium, after.textTheme.titleMedium),
        (before.textTheme.labelLarge, after.textTheme.labelLarge),
      ]) {
        expect(thick!.fontWeight!.value, greaterThan(thin!.fontWeight!.value));
      }
      expect(
        after.textTheme.titleMedium!.fontWeight!.value,
        greaterThan(after.textTheme.bodyLarge!.fontWeight!.value),
        reason: 'a title still stands out from the text',
      );
      // A Text sets everything to one weight when it sees this flag.
      expect(MediaQuery.boldTextOf(page), isFalse);
      expect(after.brightness, before.brightness);
      expect(
        after.extension<AppColors>()?.border,
        before.extension<AppColors>()?.border,
      );
    }
  });

  group('Reduce Transparency', () {
    const channel = MethodChannel('parkiwell/accessibility');
    late bool solid;
    Widget reader() => AccessibilityScope(
      child: Builder(
        builder: (context) {
          solid = usesSolidSurfaces(context);
          return const SizedBox();
        },
      ),
    );

    testWidgets('is read at the start and followed when it changes', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'reduceTransparency');
          return true;
        });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(reader());
      await tester.pump();
      await tester.pump();
      expect(solid, isTrue);

      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          const MethodCall('reduceTransparency', false),
        ),
        (_) {},
      );
      await tester.pump();
      expect(solid, isFalse);
    });

    testWidgets('is off where the phone has no such setting', (tester) async {
      await tester.pumpWidget(reader());
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(solid, isFalse);
    });

    testWidgets('does not turn off the solid surfaces of high contrast', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(reader());
      await tester.pump();
      expect(solid, isTrue);
    });
  });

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

  test('body text grows in full up to twice its size, titles grow less', () {
    for (final factor in [1.35, 1.64, 1.94, 2.0]) {
      final scaler = AppTextScaler(TextScaler.linear(factor));
      expect(scaler.scale(17), closeTo(17 * factor, 0.01));
      expect(scaler.scale(13), closeTo(13 * factor, 0.01));
    }
    const largest = AppTextScaler(TextScaler.linear(3.12));
    expect(largest.scale(17), inInclusiveRange(34, 38));
    expect(largest.scale(30), inInclusiveRange(42, 48));
    for (final factor in [1.2, 1.64, 2.0, 2.35, 3.12]) {
      final scaler = AppTextScaler(TextScaler.linear(factor));
      // A larger style never ends up smaller than the one below it.
      var last = 0.0;
      for (var size = 11.0; size <= 60; size += 0.5) {
        expect(scaler.scale(size), greaterThan(last), reason: 'at $size');
        last = scaler.scale(size);
      }
    }
    // A larger setting never makes text smaller.
    for (final size in [14.5, 17.0, 20.0, 30.0]) {
      var last = 0.0;
      for (var factor = 1.0; factor <= 3.2; factor += 0.05) {
        final grown = AppTextScaler(TextScaler.linear(factor)).scale(size);
        expect(grown, greaterThan(last), reason: '$size at $factor');
        last = grown;
      }
    }
  });

  test('smaller text settings and the default stay as they are', () {
    expect(const AppTextScaler(TextScaler.linear(0.8)).scale(30), 24);
    expect(const AppTextScaler(TextScaler.noScaling).scale(30), 30);
  });
}
