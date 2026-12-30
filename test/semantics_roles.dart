import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Everything on the screen that reacts to a tap and does not tell a screen
/// reader what it is, or what it is called. Call `ensureSemantics` first.
List<String> tapsWithoutRole(WidgetTester tester) {
  final found = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    // The space around a sheet closes it, and the way out has a name already.
    final isBarrier = data.hasAction(SemanticsAction.dismiss);
    if (data.hasAction(SemanticsAction.tap) && !isBarrier && !flags.isHidden) {
      final hasRole =
          flags.isButton ||
          flags.isLink ||
          flags.isTextField ||
          flags.isSlider ||
          flags.isChecked != CheckedState.none ||
          flags.isToggled != Tristate.none ||
          flags.isSelected != Tristate.none;
      final hasName =
          data.label.trim().isNotEmpty ||
          data.tooltip.trim().isNotEmpty ||
          flags.isTextField;
      if (!hasRole) found.add('no role: "${data.label}" ${node.rect}');
      if (!hasName) found.add('no name: ${data.hint} ${node.rect}');
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester
        .renderObject(find.byType(WidgetsApp))
        .owner!
        .semanticsOwner!
        .rootSemanticsNode!,
  );
  return found;
}

/// The labels on the screen in the order in which a screen reader goes through
/// them. Call `ensureSemantics` first.
List<String> readingOrder(WidgetTester tester) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    final label = node.getSemanticsData().label;
    if (label.isNotEmpty && !node.isMergedIntoParent) labels.add(label);
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(
    tester
        .renderObject(find.byType(WidgetsApp))
        .owner!
        .semanticsOwner!
        .rootSemanticsNode!,
  );
  return labels;
}
