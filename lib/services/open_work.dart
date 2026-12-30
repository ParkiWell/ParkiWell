import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Knows whether the person is in the middle of something, so that the app
/// does not change or close a page by itself at that moment.
///
/// | Counts as open work | How it is known |
/// |---|---|
/// | A sheet or a dialog | [observer] sees every route |
/// | A page that asks before it closes | The same, through its `PopScope` |
/// | A form or a camera session, also without changes | [OpenWorkPage] |
class OpenWork extends ChangeNotifier {
  OpenWork._();

  static final OpenWork shared = OpenWork._();

  /// How long after a touch nothing may move. A tremor can turn one tap into
  /// two, and the second one must meet the same button.
  static const Duration settleTime = Duration(milliseconds: 1200);

  final Set<Route<dynamic>> _routes = Set.identity();
  final Set<Object> _pages = Set.identity();
  final Set<int> _pointers = {};
  final Stopwatch _sinceTouch = Stopwatch();
  bool _watchesTouch = false;

  bool get isOpen =>
      _pages.isNotEmpty ||
      _routes.any(
        (route) =>
            route.isActive &&
            (route is PopupRoute ||
                route.popDisposition == RoutePopDisposition.doNotPop),
      );

  /// True while a finger is on the screen and shortly after.
  bool get isTouched =>
      _pointers.isNotEmpty ||
      (_sinceTouch.isRunning && _sinceTouch.elapsed < settleTime);

  /// Reports the routes of one navigator. Each navigator needs its own.
  NavigatorObserver observer() => _OpenRoutes(this);

  /// Starts to follow the fingers on the screen.
  void watchTouch() {
    if (_watchesTouch) return;
    _watchesTouch = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerDownEvent) {
        _pointers.add(event.pointer);
      } else if (event is PointerUpEvent || event is PointerCancelEvent) {
        _pointers.remove(event.pointer);
        _sinceTouch
          ..reset()
          ..start();
      }
    });
  }

  void _add(Route<dynamic> route) => _routes.add(route);

  void _remove(Route<dynamic>? route) {
    if (_routes.remove(route)) notifyListeners();
  }

  void _closePage(Object page) {
    if (_pages.remove(page)) notifyListeners();
  }
}

class _OpenRoutes extends NavigatorObserver {
  _OpenRoutes(this._work);

  final OpenWork _work;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _work._add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _work._remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _work._remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) _work._add(newRoute);
    _work._remove(oldRoute);
  }
}

/// Marks a page as open work for as long as it exists. Add it to the state of
/// a form or a camera session.
mixin OpenWorkPage<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    OpenWork.shared._pages.add(this);
  }

  @override
  void dispose() {
    OpenWork.shared._closePage(this);
    super.dispose();
  }
}
