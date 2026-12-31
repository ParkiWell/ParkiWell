import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/community/community_resources.dart';
import 'package:parkiwell/settings/appearance_page.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/adaptive_layout.dart';
import 'package:parkiwell/widgets/app_feedback.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/floating_tabs_view.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/sheet_frame.dart';

import 'real_font.dart';
import 'whole_words.dart';

const _small = Size(320, 640);

void main() {
  // These tests are about how words fit.
  setUpAll(loadAppFont);

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    double textScale = 1,
    Size size = _small,
    double keyboard = 0,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: AppTextScaler(MediaQuery.textScalerOf(context)),
          ),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Fails when a line of [text] ends inside a word.
  void expectWholeWords(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
    var start = 0;
    for (final word in text.split(' ')) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + word.length),
      );
      expect(
        boxes.map((box) => box.top).toSet(),
        hasLength(1),
        reason: '"$word" is on one line',
      );
      start += word.length + 1;
    }
  }

  testWidgets('a compound name breaks only between its parts', (tester) async {
    for (final name in [
      'Carbidopa-Levodopa',
      'Carbidopa/levodopa/entacapone',
      'Extended-release rotigotine',
    ]) {
      for (final (scale, bold) in [
        (1.0, false),
        (1.5, false),
        (2.0, false),
        (3.12, false),
        (3.12, true),
      ]) {
        await pump(
          tester,
          Builder(
            builder: (context) => Theme(
              data: AppTheme.lightTheme(bold: bold),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 240,
                    child: WholeWordText(
                      name,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: bold ? FontWeight.w800 : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          textScale: scale,
        );
        final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
        for (final part in RegExp(r'[^\s\-/]+[\-/]?').allMatches(name)) {
          final lines = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: part.start, extentOffset: part.end),
          );
          expect(
            lines.map((box) => box.top).toSet(),
            hasLength(1),
            reason: '"${part[0]}" at $scale, bold $bold',
          );
        }
      }
    }
  });

  testWidgets('a hyphen or a slash lets a compound name stay larger', (
    tester,
  ) async {
    late BuildContext page;
    await pump(
      tester,
      Builder(
        builder: (context) {
          page = context;
          return const SizedBox();
        },
      ),
      textScale: 3.12,
    );
    double sizeOf(String text) => wholeWordScaler(
      page,
      texts: [text],
      style: Theme.of(page).textTheme.titleLarge,
      width: 240,
    ).scale(20);
    expect(sizeOf('Carbidopa-Levodopa'), closeTo(sizeOf('Carbidopa-'), 0.01));
    expect(
      sizeOf('Carbidopa-Levodopa'),
      greaterThan(sizeOf('CarbidopaLevodopa') * 1.4),
    );
    expect(
      sizeOf('Carbidopa/levodopa/entacapone'),
      closeTo(sizeOf('entacapone'), 0.01),
    );
  });

  testWidgets('a no-break space keeps a time in one piece', (tester) async {
    for (final space in ['\u00A0', '\u202F']) {
      final text = 'Taken at 12:30${space}PM';
      await pump(
        tester,
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 248,
              child: WholeWordText(text, style: const TextStyle(fontSize: 27)),
            ),
          ),
        ),
        textScale: 3.12,
      );
      final time = tester
          .renderObject<RenderParagraph>(find.text(text))
          .getBoxesForSelection(
            TextSelection(baseOffset: 9, extentOffset: text.length),
          );
      expect(time.map((box) => box.top).toSet(), hasLength(1));
    }
  });

  for (final (name, page) in <(String, Widget)>[
    ('the appearance page', const AppearancePage()),
    (
      'the community resources',
      const Scaffold(body: SingleChildScrollView(child: CommunityResources())),
    ),
  ]) {
    testWidgets('no word of $name breaks', (tester) async {
      await pump(tester, page, textScale: 3.12, size: const Size(320, 4000));
      expect(splitWords(tester), isEmpty);
    });
  }

  testWidgets('a phone number stays on one line', (tester) async {
    const number = '1-800-473-4636';
    for (final scale in [1.0, 1.5, 2.0, 2.6, 3.12]) {
      for (final width in [320.0, 402.0]) {
        await pump(
          tester,
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: CommunityResources(),
            ),
          ),
          textScale: scale,
          size: Size(width, 6000),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.textContaining(number),
        );
        final start = paragraph.text.toPlainText().indexOf(number);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + number.length),
        );
        expect(
          boxes.map((box) => box.top.round()).toSet(),
          hasLength(1),
          reason: 'at $scale, $width points wide',
        );
        if (scale > 3) {
          // The smallest phone has room for the number alone, and the usual one
          // for the word "Call" before it.
          expect(paragraph.textScaler.scale(10), greaterThan(15));
          expect(paragraph.text.toPlainText().contains('Call'), width > 400);
        }
      }
    }
  });

  group('AdaptiveRow', () {
    const name = 'Carbidopa/levodopa extended-release';
    Widget row(double width, {String text = name, String action = 'Undo'}) =>
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: AdaptiveRow(
                trailing: OutlinedButton(onPressed: () {}, child: Text(action)),
                child: Text(text, style: const TextStyle(fontSize: 18)),
              ),
            ),
          ),
        );
    bool stacked(WidgetTester tester, String text) =>
        tester.getTopLeft(find.byType(OutlinedButton)).dy >=
        tester.getBottomLeft(find.text(text)).dy;

    testWidgets('stacks a long medication name on a narrow row', (
      tester,
    ) async {
      await pump(tester, row(190));
      expect(stacked(tester, name), isTrue);
      expectWholeWords(tester, name);
      expect(tester.getSize(find.text(name)).width, lessThanOrEqualTo(190));
    });

    testWidgets('keeps a short name beside its action', (tester) async {
      await pump(tester, row(280, text: 'Levodopa'));
      expect(stacked(tester, 'Levodopa'), isFalse);
      expect(
        tester.getTopRight(find.byType(OutlinedButton)).dx,
        closeTo(280, 0.5),
      );
      expect(
        tester.getCenter(find.byType(OutlinedButton)).dy,
        closeTo(tester.getCenter(find.text('Levodopa')).dy, 0.5),
      );
    });

    testWidgets('uses the room of a wide row at the same text size', (
      tester,
    ) async {
      await pump(tester, row(600), size: const Size(800, 600));
      expect(stacked(tester, name), isFalse);
    });

    testWidgets('stacks when the action takes most of the width', (
      tester,
    ) async {
      await pump(
        tester,
        row(280, text: 'Not set', action: 'Choose priorities'),
      );
      expect(stacked(tester, 'Not set'), isTrue);
    });

    testWidgets('stacks at large text and stays tappable', (tester) async {
      await pump(tester, row(280, text: 'Levodopa'), textScale: 2);
      expect(stacked(tester, 'Levodopa'), isTrue);
      expect(find.byType(OutlinedButton).hitTestable(), findsOneWidget);
    });
  });

  testWidgets('a long row value moves below the title', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: GroupedRow(
          title: 'Account',
          value: 'alexandra.montgomery@example.com',
          onTap: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.textContaining('alexandra')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Account')).dy),
    );
  });

  group('page title', () {
    Widget page(String title) => AppPage(
      title: title,
      body: Builder(
        builder: (context) => ListView(
          padding: pagePadding(context),
          children: const [Text('First line')],
        ),
      ),
    );

    testWidgets('grows, wraps between words, and pushes the page down', (
      tester,
    ) async {
      const title = 'Medication reminders';
      await pump(tester, page(title));
      final normal = tester.getRect(find.text(title));
      expect(normal.center.dx, closeTo(160, 1), reason: 'centered');

      await pump(tester, page(title), textScale: 3.1);
      final large = tester.getRect(find.text(title));
      final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
      expect(
        paragraph.textScaler.scale(18),
        greaterThan(30),
        reason: 'the title is not shrunk to the height of the bar',
      );
      expectWholeWords(tester, title);
      expect(large.left, greaterThanOrEqualTo(0));
      expect(large.right, lessThanOrEqualTo(320));
      expect(
        large.left,
        greaterThanOrEqualTo(tester.getRect(find.byTooltip('Back')).right),
        reason: 'a title of two lines stands beside the button',
      );
      expect(
        tester.getTopLeft(find.text('First line')).dy,
        greaterThanOrEqualTo(large.bottom + kTopBarGap),
        reason: 'content starts below the title',
      );
    });
  });

  group('SegmentedTabs', () {
    Widget tabs(List<String> labels, ValueChanged<int> onChanged) => Scaffold(
      body: Column(
        children: [
          SegmentedTabs(labels: labels, index: 0, onChanged: onChanged),
        ],
      ),
    );

    testWidgets('keeps its height at the default size', (tester) async {
      await pump(tester, tabs(const ['Plan', 'History'], (_) {}));
      expect(
        tester.getSize(find.byType(SegmentedTabs)).height,
        kSegmentedTabsHeight,
      );
    });

    testWidgets('shows whole labels at the largest text', (tester) async {
      for (final labels in [
        ['Every day', 'Specific days'],
        ['Posts', 'Resources'],
        ['7 days', '30 days', '90 days'],
      ]) {
        int? chosen;
        await pump(
          tester,
          tabs(labels, (index) => chosen = index),
          textScale: 3.1,
        );
        expect(tester.takeException(), isNull);
        final control = tester.getRect(find.byType(SegmentedTabs));
        for (final label in labels) {
          final text = tester.getRect(find.text(label));
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(label),
          );
          expect(paragraph.textScaler.scale(17), greaterThan(27));
          expectWholeWords(tester, label);
          expect(control.contains(text.topLeft), isTrue, reason: label);
          expect(
            control.contains(text.bottomRight - const Offset(1, 1)),
            isTrue,
            reason: label,
          );
        }
        await tester.tap(find.text(labels.last));
        expect(chosen, labels.length - 1);
      }
    });

    testWidgets('content of a floating view starts below a taller control', (
      tester,
    ) async {
      Widget view() => Scaffold(
        body: FloatingTabsView(
          title: 'Community',
          labels: const ['Posts', 'Resources'],
          index: 0,
          onChanged: (_) {},
          child: const PageScroll.slivers(
            slivers: [
              FloatingTabsInset(),
              SliverToBoxAdapter(child: Text('First post')),
            ],
          ),
        ),
      );
      for (final scale in [1.0, 3.1]) {
        await pump(tester, view(), textScale: scale);
        expect(
          tester.getTopLeft(find.text('First post')).dy,
          tester.getRect(find.byType(SegmentedTabs)).bottom + 16,
          reason: 'at ${scale}x',
        );
      }
    });
  });

  group('SheetFrame', () {
    testWidgets('keeps the typed field in view with large text and keyboard', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      late BuildContext context;
      Widget home() => Scaffold(
        resizeToAvoidBottomInset: false,
        body: Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox.expand();
          },
        ),
      );
      const size = Size(375, 667);
      await pump(tester, home(), textScale: 3.1, size: size);
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => SheetFrame(
            title: 'Edit profile',
            action: Column(
              children: [
                ModernButton(text: 'Save changes', onPressed: () {}),
                TextActionButton(text: 'Cancel', onPressed: () {}),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 160),
                  TextField(controller: controller),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField));
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 291);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.testTextInput.enterText('Janet');
      await tester.pumpAndSettle();
      expect(controller.text, 'Janet', reason: 'the field keeps its focus');
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThanOrEqualTo(667 - 291));
      for (final edge in [Alignment.topCenter, Alignment.bottomCenter]) {
        expect(
          find.byType(TextField).hitTestable(at: edge * 0.9),
          findsOneWidget,
          reason: 'the whole field is in view',
        );
      }

      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
    });
  });

  testWidgets('a button keeps its size and says that it is busy', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Widget button({required bool isLoading}) => Scaffold(
      body: Center(
        child: ModernButton(
          text: 'Back up my records now',
          isLoading: isLoading,
          onPressed: () {},
        ),
      ),
    );
    await pump(tester, button(isLoading: false), textScale: 2);
    final idle = tester.getSize(find.byType(ModernButton));
    expect(idle.height, greaterThan(AppSpace.control));

    await tester.pumpWidget(const SizedBox());
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme(), home: button(isLoading: true)),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(ModernButton)), idle);
    final node = tester.getSemantics(find.byType(ModernButton));
    expect(node.label, 'Back up my records now');
    expect(node.value, 'In progress');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    handle.dispose();
  });

  testWidgets('Undo moves below the message at large text', (tester) async {
    late BuildContext context;
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox.expand();
          },
        ),
      ),
      textScale: 2.4,
    );
    const message = 'Levodopa marked as taken at 8:05\u00A0AM.';
    showAppMessage(context, message, onUndo: () {});
    await tester.pumpAndSettle();
    expectWholeWords(tester, message);
    expect(
      tester.getTopLeft(find.text('Undo')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text(message)).dy),
    );
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Undo'), findsOneWidget, reason: 'there is time to reach');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a screen reader hears one item for each row', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      Scaffold(
        body: GroupedSection(
          children: [
            const GroupedRow(title: '3 doses', subtitle: 'This week'),
            const GroupedRow(title: '4 symptoms'),
            GroupedRow(
              title: 'Default reminder time',
              value: '8:00\u00A0AM',
              onTap: () {},
            ),
            GroupedRow(
              title: 'Home screen',
              trailing: TextButton(onPressed: () {}, child: const Text('Edit')),
            ),
          ],
        ),
      ),
      size: const Size(400, 800),
    );
    expect(find.semantics.byLabel('3 doses\nThis week'), findsOne);
    expect(find.semantics.byLabel('4 symptoms'), findsOne);
    expect(
      tester.getSemantics(find.text('Default reminder time')),
      matchesSemantics(
        label: 'Default reminder time\n8:00\u00A0AM',
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    expect(find.semantics.byLabel('Edit'), findsOne);
    handle.dispose();
  });
}
