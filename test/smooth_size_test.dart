import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/smooth_size.dart';

void main() {
  Widget host(double height, {required bool still}) => MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Align(
      alignment: Alignment.topCenter,
      child: SmoothSize(child: SizedBox(width: 50, height: height)),
    ),
  );
  double heightOf(WidgetTester tester) =>
      tester.getSize(find.byType(SmoothSize)).height;

  testWidgets('grows over time', (tester) async {
    await tester.pumpWidget(host(10, still: false));
    await tester.pumpWidget(host(90, still: false));
    await tester.pump(const Duration(milliseconds: 60));
    expect(heightOf(tester), inExclusiveRange(10, 90));
    await tester.pumpAndSettle();
    expect(heightOf(tester), 90);
  });

  testWidgets('applies the new size at once with Reduce Motion', (
    tester,
  ) async {
    await tester.pumpWidget(host(10, still: true));
    await tester.pumpWidget(host(90, still: true));
    expect(tester.takeException(), isNull);
    expect(heightOf(tester), 90);
  });
}
