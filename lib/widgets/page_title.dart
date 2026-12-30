import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'adaptive_layout.dart';
import 'app_page.dart' show kTopFadeExtent;

/// Hands a [PageTitle] the place where it tells the bar that it is out of view.
class PageTitleScope extends InheritedWidget {
  const PageTitleScope({super.key, required this.isAway, required super.child});

  /// True once the large title of the page has scrolled under the bar.
  final ValueNotifier<bool> isAway;

  @override
  bool updateShouldNotify(PageTitleScope oldWidget) =>
      oldWidget.isAway != isAway;
}

/// The large title at the start of a page.
///
/// An `AppPage` with `hasPageTitle` leaves its bar empty while this title is in
/// view, and names the page in the bar after it scrolled away. Only the title in
/// the bar is built again then, and only when that changes.
class PageTitle extends StatefulWidget {
  const PageTitle(this.text, {super.key, this.style});

  final String text;

  /// The default is the style of a detail page.
  final TextStyle? style;

  @override
  State<PageTitle> createState() => _PageTitleState();
}

class _PageTitleState extends State<PageTitle> {
  ScrollPosition? _position;
  ValueNotifier<bool>? _isAway;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isAway = context
        .dependOnInheritedWidgetOfExactType<PageTitleScope>()
        ?.isAway;
    final position = Scrollable.maybeOf(context)?.position;
    if (identical(position, _position)) return;
    _position?.removeListener(_onScroll);
    _position = position?..addListener(_onScroll);
    // A list builds this again after a jump back to the start.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  // A list builds only what is near the screen, so this can be gone while the
  // page is still scrolled down. The bar then keeps what it shows.
  @override
  void dispose() {
    _position?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final position = _position;
    if (box is! RenderBox || !box.hasSize || position == null) return;
    // The place on screen would be the one of the frame before.
    final start = RenderAbstractViewport.maybeOf(
      box,
    )?.getOffsetToReveal(box, 0);
    if (start == null) return;
    final end = start.offset + box.size.height - kTopFadeExtent;
    _isAway?.value = position.pixels >= end;
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? Theme.of(context).textTheme.headlineMedium;
    return Semantics(
      header: true,
      // The name of a medication can be one long word, which reaches the edge of
      // a small phone at ordinary text sizes too.
      child: LayoutBuilder(
        builder: (context, box) => Text(
          widget.text,
          style: style,
          textScaler: wholeWordScaler(
            context,
            texts: [widget.text],
            style: style,
            width: box.maxWidth,
          ),
        ),
      ),
    );
  }
}
