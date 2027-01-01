import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/legal/legal_document.dart';
import 'package:parkiwell/legal/legal_document_screen.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final acceptance = LegalAcceptance.shared;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await acceptance.load();
  });

  Future<void> pump(WidgetTester tester, Widget child, {double scale = 1}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpace.gutter),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );

  group('documents', () {
    for (final type in LegalDocumentType.values) {
      final source = File(type.asset).readAsStringSync();

      test('${type.title} is complete', () {
        expect(source, startsWith('# ${type.title}\n'));
        expect(
          source,
          contains('Effective and last updated: December 31, 2026.'),
        );
        expect(source, contains(legalContactEmail));
        expect(source, isNot(contains('Jesse')));
        // Text that still waits for a fact must not ship.
        expect(source, isNot(matches(RegExp(r'\[[A-Z ]+\]|TODO|TBD'))));
      });

      test('${type.title} has balanced bold text and working links', () {
        for (final block in parseLegalDocument(source)) {
          expect(block.text, isNot(contains('**')));
          expect(block.text, isNot(contains('](')));
          for (final link in block.links) {
            expect(
              link.document != null || link.target.startsWith('https://'),
              isTrue,
              reason: link.target,
            );
          }
        }
        expect('**'.allMatches(source).length.isEven, isTrue);
      });
    }

    test('every policy names the control that ends online storage', () {
      for (final type in LegalDocumentType.values) {
        if (type == LegalDocumentType.termsOfService) continue;
        final source = File(type.asset).readAsStringSync();
        expect(
          source,
          contains(
            'choose "$withdrawHealthConsentLabel". This deletes your account, '
            'your online records, and your posts and comments.',
          ),
          reason: type.title,
        );
      }
    });

    test('the version matches the date of the documents', () {
      expect(LegalAcceptance.version, '2026-12-31');
    });

    test('a line becomes a block with its links and bold parts', () {
      final blocks = parseLegalDocument(
        '# Title\n\n## 1. One\n\n- **Bold** and [Privacy](PRIVACY_POLICY.md)\n',
      );
      expect(blocks.map((b) => b.kind), [
        LegalBlockKind.heading,
        LegalBlockKind.item,
      ]);
      expect(blocks.last.text, 'Bold and Privacy');
      expect(blocks.last.spans.first, (text: 'Bold', isBold: true));
      expect(
        blocks.last.links.single.document,
        LegalDocumentType.privacyPolicy,
      );
    });

    test('the Privacy Policy names the control that withdraws the consent', () {
      final policy = File(
        LegalDocumentType.privacyPolicy.asset,
      ).readAsStringSync();
      final withdrawal = policy
          .split('\n')
          .singleWhere(
            (line) => line.startsWith(
              '**Withdrawing consent to health data in your account.**',
            ),
          );
      expect(withdrawal, contains('choose "$withdrawHealthConsentLabel"'));
      expect(withdrawal, contains('This deletes your account'));
      expect(policy, isNot(contains('"Stop storing health data online"')));
    });

    testWidgets('a document opens at a section', (tester) async {
      Future<double> topOf(String heading, {String? section}) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: LegalDocumentScreen(
              type: LegalDocumentType.termsOfService,
              section: section,
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump();
        return tester.getTopLeft(find.text(heading)).dy;
      }

      const rules = '11. Community rules';
      expect(await topOf(rules, section: 'Community rules'), lessThan(200));
      expect(find.text(rules).hitTestable(), findsOneWidget);
      // The start of the document is still above it.
      expect(find.text('1. Agreement to these Terms'), findsOneWidget);
      expect(await topOf('1. Agreement to these Terms'), lessThan(300));
    });

    testWidgets('a document opens as a page', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const LegalDocumentScreen(
            type: LegalDocumentType.nevadaHealthData,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(
        find.text('Nevada Consumer Health Data Privacy Policy'),
        findsOneWidget,
      );
      expect(find.text('1. Who this policy covers'), findsOneWidget);
    });
  });

  group('acceptance', () {
    test('agreement to the Terms is not consent to health data', () async {
      await acceptance.acceptTerms();
      expect(acceptance.hasAcceptedTerms, isTrue);
      expect(acceptance.hasHealthConsent, isFalse);
    });

    test('the answers and their times survive a restart', () async {
      await acceptance.acceptTerms();
      await acceptance.consentToHealthData();
      final record = acceptance.toRecord();
      await acceptance.load();
      expect(acceptance.toRecord(), record);
      expect(record, hasLength(4));
    });

    test('a withdrawn consent leaves the other answers', () async {
      await acceptance.acceptTerms();
      await acceptance.give(LegalConsent.motionCoach);
      await acceptance.withdraw(LegalConsent.motionCoach);
      await acceptance.load();
      expect(acceptance.has(LegalConsent.motionCoach), isFalse);
      expect(acceptance.hasAcceptedTerms, isTrue);
      expect(
        acceptance.toRecord(),
        contains('motion_coach_consent_withdrawn_at'),
      );
    });

    test('the latest answer wins when two devices disagree', () async {
      final given = DateTime.utc(2026, 12, 28, 9);
      await acceptance.give(LegalConsent.aiSummary, at: given);
      await acceptance.give(LegalConsent.terms, at: given);
      await acceptance.merge({
        'ai_summary_consent_withdrawn_at': '2026-12-28T10:00:00Z',
        'terms_version': '2026-07-18',
        'terms_accepted_at': '2026-07-18T10:00:00Z',
        'motion_coach_consent_version': LegalAcceptance.version,
        'motion_coach_consent_at': '2026-12-28T08:00:00Z',
      });
      expect(acceptance.has(LegalConsent.aiSummary), isFalse);
      expect(acceptance.has(LegalConsent.motionCoach), isTrue);
      expect(acceptance.hasAcceptedTerms, isTrue);

      // The older yes of the other device does not bring it back.
      await acceptance.merge({
        'ai_summary_consent_version': LegalAcceptance.version,
        'ai_summary_consent_at': given.toIso8601String(),
      });
      expect(acceptance.has(LegalConsent.aiSummary), isFalse);
    });

    // An app that was not updated can only have an earlier consent.
    test('the AI summary function asks for the version of the app', () {
      final handler = File(
        'supabase/functions/motion_summary/handler.ts',
      ).readAsStringSync();
      expect(
        handler,
        contains('consentVersion = "${LegalAcceptance.version}"'),
      );
    });

    test('an older version or a damaged record asks again', () async {
      for (final stored in [
        '{"terms_version":"2026-07-18","health_consent_version":"2026-07-18"}',
        'not json',
        '[]',
      ]) {
        SharedPreferences.setMockInitialValues({
          LegalAcceptance.storageKey: stored,
        });
        await acceptance.load();
        expect(acceptance.hasAcceptedTerms, isFalse, reason: stored);
        expect(acceptance.hasHealthConsent, isFalse, reason: stored);
      }
    });

    test('clear forgets every answer', () async {
      await acceptance.acceptTerms();
      await acceptance.consentToHealthData();
      await acceptance.clear();
      await acceptance.load();
      expect(acceptance.toRecord(), isEmpty);
    });
  });

  group('the account consent form', () {
    testWidgets('needs both boxes, and none is checked at first', (
      tester,
    ) async {
      var agreed = 0;
      await pump(tester, AccountConsentForm(onAgreed: () => agreed += 1));
      Future<void> submit() async {
        await tester.ensureVisible(find.text('Agree and continue'));
        await tester.tap(find.text('Agree and continue'));
        await tester.pump(const Duration(milliseconds: 400));
      }

      await submit();
      expect(find.text('Check the box to continue.'), findsNWidgets(2));

      await tester.ensureVisible(find.textContaining('I consent'));
      await tester.tap(find.textContaining('I consent'));
      await submit();
      expect(find.text('Check the box to continue.'), findsOneWidget);
      expect(agreed, 0);
      expect(acceptance.hasHealthConsent, isFalse);

      await tester.ensureVisible(find.text(TermsAgreement.text));
      await tester.tap(find.text(TermsAgreement.text));
      await submit();
      expect(agreed, 1);
      // The caller stores the answers with the sign-in they belong to.
      expect(acceptance.toRecord(), isEmpty);
    });

    testWidgets('asks only for what is missing', (tester) async {
      await acceptance.acceptTerms();
      await pump(tester, AccountConsentForm(onAgreed: () {}));
      expect(find.text(TermsAgreement.text), findsNothing);
      expect(find.textContaining('I consent'), findsOneWidget);
    });

    testWidgets('fits the largest text', (tester) async {
      await pump(tester, AccountConsentForm(onAgreed: () {}), scale: 3.1);
      expect(tester.takeException(), isNull);
    });
  });
}
