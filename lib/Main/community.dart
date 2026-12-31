import 'dart:async';

import 'package:flutter/material.dart';

import '../community/community_feed_controller.dart';
import '../community/community_feed_view.dart';
import '../community/community_guest_view.dart';
import '../community/community_resources.dart';
import '../singleton.dart';
import '../widgets/app_page.dart';
import '../widgets/floating_tabs_view.dart';

/// The Community tab: the feed, which needs an account, and the resources, which
/// need none.
class CommunityScreen extends StatefulWidget {
  /// Replaces the shared instance in a test.
  @visibleForTesting
  final Singleton? singleton;

  const CommunityScreen({super.key, this.singleton});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with WidgetsBindingObserver {
  static const int _feedView = 0;
  static const int _resourcesView = 1;

  late final _feed = CommunityFeedController(singleton: widget.singleton);
  late bool _isMember;
  late int _view = _firstView;
  bool _isShowing = false;

  /// A guest starts with what works without an account. Someone whose session
  /// ended finds the way to sign in where their feed was.
  int get _firstView =>
      !_isMember && _feed.singleton.isGuest ? _resourcesView : _feedView;

  @override
  void initState() {
    super.initState();
    _isMember = _feed.isMember;
    _feed.addListener(_onFeedChange);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _feed.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The shell keeps this tab alive and stops its tickers while another tab
    // shows, so the ticker state tells when the person comes back.
    final isShowing = TickerMode.valuesOf(context).enabled;
    if (isShowing && !_isShowing) _refreshIfStale();
    _isShowing = isShowing;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isShowing) _refreshIfStale();
  }

  /// Starts after the current frame, because the feed notifies its listeners
  /// at once and they may still be building.
  void _refreshIfStale() => scheduleMicrotask(() {
    if (mounted) unawaited(_feed.refreshIfStale());
  });

  /// The feed view listens for its own changes. This screen rebuilds only
  /// when the person signs in or out.
  void _onFeedChange() {
    if (!mounted || _feed.isMember == _isMember) return;
    setState(() {
      _isMember = _feed.isMember;
      _view = _firstView;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The transparent Material draws ink above the page canvas.
    return Material(
      type: MaterialType.transparency,
      child: FloatingTabsView(
        title: 'Community',
        labels: communityTabs,
        semanticLabel: 'Community view',
        index: _view,
        onChanged: (view) => setState(() => _view = view),
        child: switch (_view) {
          _feedView when _isMember => CommunityFeedView(
            key: const ValueKey('community-feed'),
            feed: _feed,
          ),
          _feedView => _page(
            'community-join',
            CommunityGuestView(singleton: _feed.singleton),
          ),
          _ => _page('community-resources', const CommunityResources()),
        },
      ),
    );
  }

  Widget _page(String key, Widget content) => PageScroll.slivers(
    key: PageStorageKey(key),
    physics: const BouncingScrollPhysics(),
    slivers: [
      const FloatingTabsInset(),
      SliverPadding(
        padding: pagePadding(context).copyWith(top: 0),
        sliver: WholePageSliver(child: content),
      ),
    ],
  );
}
