import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';

import 'phone.dart';

void main() {
  var bodyBuilds = 0;

  Widget page({bool asList = false}) {
    const title = PageTitle('Levodopa');
    Widget row(int index) => SizedBox(height: 60, child: Text('Row $index'));
    return AppPage(
      title: 'Levodopa',
      hasPageTitle: true,
      body: Builder(
        builder: (context) {
          bodyBuilds++;
          return asList
              ? PageScroll.builder(
                  itemCount: 80,
                  itemBuilder: (_, index) => index == 0 ? title : row(index),
                )
              : PageScroll(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, for (var i = 1; i < 40; i++) row(i)],
                  ),
                );
        },
      ),
    );
  }

  final inBar = find.descendant(
    of: find.byType(AppTopBar),
    matching: find.text('Levodopa'),
  );

  /// Whether the bar shows its title, or 0 when it has none.
  double shown(WidgetTester tester) => inBar.evaluate().isEmpty
      ? 0
      : tester
            .widget<AnimatedOpacity>(
              find.ancestor(of: inBar, matching: find.byType(AnimatedOpacity)),
            )
            .opacity;

  ScrollPosition position(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  for (final asList in [false, true]) {
    testWidgets('the bar names the page after its title scrolled away, '
        '${asList ? 'in a list' : 'in one piece'}', (tester) async {
      await pumpOnPhone(tester, page(asList: asList));
      expect(shown(tester), 0);
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Levodopa'), findsOneWidget);

      bodyBuilds = 0;
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -30));
      await tester.pumpAndSettle();
      expect(shown(tester), 0, reason: 'a part of the title is in view');

      // Far enough for the list to drop the title.
      position(tester).jumpTo(1500);
      await tester.pumpAndSettle();
      expect(shown(tester), 1);

      position(tester).jumpTo(0);
      await tester.pumpAndSettle();
      expect(shown(tester), 0);
      expect(bodyBuilds, 0, reason: 'scrolling builds only the bar title');
      handle.dispose();
    });
  }

  testWidgets('large text never gives the bar title a line of its own', (
    tester,
  ) async {
    await pumpOnPhone(
      tester,
      page(),
      size: const Size(320, 568),
      textScale: 3.12,
    );
    final height = tester.getSize(find.byType(AppTopBar)).height;
    expect(height, lessThan(kAppTopBarHeight * 2));
    position(tester).jumpTo(900);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AppTopBar)).height, height);
  });

  testWidgets('a page without its own title keeps the one in the bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: AppPage(
          title: 'Appearance',
          body: PageScroll(child: const Text('Light or dark')),
        ),
      ),
    );
    expect(find.text('Appearance').hitTestable(), findsOneWidget);
  });
}
