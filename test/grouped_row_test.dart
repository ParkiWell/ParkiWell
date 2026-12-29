import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';

import 'real_font.dart';

void main() {
  setUpAll(loadAppFont);

  Future<void> pumpRow(WidgetTester tester, double textScale) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            children: [
              GroupedRow(
                title: 'Your progress',
                subtitle: '13 sessions so far',
                value: 'Last score 100',
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('shows the value beside the title', (tester) async {
    await pumpRow(tester, 1);
    expect(
      tester.getTopLeft(find.text('Last score 100')).dx,
      greaterThan(tester.getTopRight(find.text('Your progress')).dx),
    );
  });

  testWidgets('gives the title the full width at large text', (tester) async {
    for (final scale in <double>[1.5, 2, 3.1]) {
      await pumpRow(tester, scale);
      expect(tester.takeException(), isNull, reason: 'at ${scale}x');
      expect(
        tester.getTopLeft(find.text('Last score 100')).dy,
        greaterThan(tester.getBottomLeft(find.text('Your progress')).dy),
      );
      expect(
        tester.getSize(find.text('Your progress')).width,
        greaterThan(150),
      );
    }
  });
}
