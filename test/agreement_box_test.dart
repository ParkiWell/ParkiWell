import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_consent.dart';
import 'package:parkiwell/screens/onboarding_flow.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

/// Someone continues without an agreement that is needed.
void main() {
  const error = 'Check the box to continue.';

  setUpAll(() async {
    await loadAppFont();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Singleton();
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LegalAcceptance.shared.clear();
  });

  /// The labels of what the screen reader was sent to.
  List<String> watchFocus(WidgetTester tester) {
    final visited = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = SystemChannels.accessibility;
    messenger.setMockDecodedMessageHandler<dynamic>(channel, (message) async {
      final event = message as Map;
      if (event['type'] != 'focus') return;
      final node = find.semantics.byPredicate(
        (node) => node.id == event['nodeId'],
      );
      visited.add(node.evaluate().single.label);
    });
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(channel, null),
    );
    return visited;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Goes to [button], which can put the boxes out of view, and presses it.
  Future<void> press(WidgetTester tester, String button) async {
    if (find.text(button).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(button),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(find.text(button));
    await tester.pump();
    tester.semantics.tap(find.semantics.byLabel(button));
    await settle(tester);
  }

  Future<void> openSetup(WidgetTester tester, double scale) async {
    await pumpOnPhone(
      tester,
      OnboardingFlowScreen(onComplete: () {}),
      size: smallPhone,
      textScale: scale,
    );
    await tester.pump(const Duration(seconds: 3));
    for (final step in ['Get started', 'Skip for now']) {
      await press(tester, step);
    }
  }

  Future<void> openConsent(WidgetTester tester, double scale) async {
    late BuildContext page;
    await pumpOnPhone(
      tester,
      Builder(
        builder: (context) {
          page = context;
          return const Scaffold();
        },
      ),
      size: smallPhone,
      textScale: scale,
    );
    unawaited(ensureMotionCoachConsent(page));
    await settle(tester);
  }

  final pages =
      <
        (
          String name,
          String button,
          Future<void> Function(WidgetTester tester, double scale) open,
        )
      >[
        ('setup', 'Finish setup', openSetup),
        (
          'the account page',
          'Agree and continue',
          (tester, scale) => pumpOnPhone(
            tester,
            Scaffold(
              body: SingleChildScrollView(
                child: AccountConsentForm(onAgreed: () {}),
              ),
            ),
            size: smallPhone,
            textScale: scale,
          ),
        ),
        (
          'the page for new Terms',
          'Agree and continue',
          (tester, scale) => pumpOnPhone(
            tester,
            LegalUpdateScreen(onComplete: () {}),
            size: smallPhone,
            textScale: scale,
          ),
        ),
        ('Motion Coach', 'Agree and continue', openConsent),
      ];

  for (final (name, button, open) in pages) {
    for (final scale in [1.0, largestText]) {
      testWidgets('$name goes to the missing agreement, at $scale', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final visited = watchFocus(tester);
        await open(tester, scale);

        for (var attempt = 1; attempt <= 2; attempt++) {
          await press(tester, button);
          expect(visited, hasLength(attempt), reason: 'each press goes there');
          expect(visited.last, startsWith(error));
          expect(
            find.text(error).first.hitTestable(),
            findsOneWidget,
            reason: 'the error is in view',
          );
          expect(
            find.byIcon(AppIcons.box).first.hitTestable(),
            findsOneWidget,
            reason: 'the box is in view',
          );
        }
        handle.dispose();
      });
    }
  }

  testWidgets('the first missing agreement comes first, and then the next', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final visited = watchFocus(tester);
    var agreed = 0;
    await pumpOnPhone(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: AccountConsentForm(onAgreed: () => agreed++),
        ),
      ),
      size: smallPhone,
    );
    await press(tester, 'Agree and continue');
    expect(visited.single, contains('I consent to ParkiWell'));

    tester.semantics.tap(find.semantics.byLabel(visited.single));
    await settle(tester);
    expect(
      find.semantics.byLabel(RegExp('^I consent to ParkiWell')),
      findsOne,
      reason: 'a checked box shows no error',
    );
    await press(tester, 'Agree and continue');
    expect(visited, hasLength(2));
    expect(visited.last, endsWith(TermsAgreement.text));
    expect(agreed, 0);

    tester.semantics.tap(find.semantics.byLabel(visited.last));
    await settle(tester);
    await press(tester, 'Agree and continue');
    expect(agreed, 1);
    expect(visited, hasLength(2));
    handle.dispose();
  });
}
