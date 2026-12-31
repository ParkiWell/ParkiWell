import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../motion_coach/motion_exercise_catalog.dart'
    show youTubeEmbeddedPlayerHeaders;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/webview_policy.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/edge_text_button.dart';
import '../widgets/empty_state.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/session_completion_bar.dart';
import '../widgets/status_card.dart';
import 'recovery_data.dart';

/// Opens [url] in the browser sheet of the app, or in a new tab on the web.
Future<void> openInAppBrowser(String url) => launchUrl(
  Uri.parse(url),
  mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.inAppBrowserView,
);

/// Opens [url] in YouTube. A null [url] means the catalog entry has no valid
/// video.
Future<void> openInYouTube(BuildContext context, String? url) async {
  final messenger = ScaffoldMessenger.of(context);
  if (url != null) {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
  }
  showAppMessageOn(messenger, "Couldn't open this video in YouTube.");
}

/// The address of the full video in the embedded player.
///
/// youtube-nocookie serves the same player without tracking cookies. Using
/// this app already discloses a diagnosis, so the viewing signal stays out of
/// ad profiles.
Uri sessionEmbedUri(String videoId) => Uri.https(
  'www.youtube-nocookie.com',
  '/embed/$videoId',
  {'playsinline': '1', 'controls': '1', 'rel': '0'},
);

/// Whether [error] means that the player itself did not load.
///
/// A failed image or script inside the embed does not. Neither does a load that
/// another one replaced, which iOS reports as NSURLErrorCancelled (-999).
bool isPlayerFailure(WebResourceError error) =>
    error.isForMainFrame == true && error.errorCode != -999;

/// Starts loading the full video of [videoId].
///
/// [onLoading] follows each page load, and [onFailed] reports that the player
/// itself did not load.
WebViewController createSessionPlayer(
  String videoId, {
  required ValueChanged<bool> onLoading,
  required VoidCallback onFailed,
}) => WebViewController()
  ..setJavaScriptMode(JavaScriptMode.unrestricted)
  ..setNavigationDelegate(
    NavigationDelegate(
      onNavigationRequest: decideEmbedNavigation,
      onPageStarted: (_) => onLoading(true),
      onPageFinished: (_) => onLoading(false),
      onWebResourceError: (error) {
        if (isPlayerFailure(error)) onFailed();
      },
    ),
  )
  // The player answers a request that has no Referer header with "Error 153",
  // so the headers are required.
  ..loadRequest(
    sessionEmbedUri(videoId),
    headers: youTubeEmbeddedPlayerHeaders,
  );

/// The frame of a session player: the video first, then what it is, the
/// completion action, and [extras].
///
/// The completion action scrolls with the page. A bar fixed under the video
/// would sit where a hand rests during playback.
class SessionPlayerPage extends StatelessWidget {
  final GuidedSession session;

  /// The player, or null when the video cannot play inside the app.
  final WebViewController? controller;
  final bool isLoading;

  /// Loads the video again after a failure. Null when that cannot help.
  final VoidCallback? onRetry;

  /// The YouTube address of the video, or null when it has none.
  final String? youtubeUrl;
  final Future<int> Function(DateTime completedAt) onLog;

  /// Offered once the session is in the history, when Motion Coach has an
  /// exercise that goes with it.
  final Widget? next;

  /// Goes on the player, for the guided tour and for scrolling back to it.
  final GlobalKey? playerKey;

  /// Sits between the video and the title.
  final Widget? belowPlayer;
  final List<Widget> extras;

  const SessionPlayerPage({
    super.key,
    required this.session,
    required this.controller,
    required this.isLoading,
    required this.youtubeUrl,
    required this.onLog,
    this.next,
    this.onRetry,
    this.playerKey,
    this.belowPlayer,
    this.extras = const [],
  });

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: '${session.kind.label} video',
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) => PageScroll(
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (controller case final controller?)
                _VideoFrame(
                  key: playerKey,
                  controller: controller,
                  isLoading: isLoading,
                )
              else
                _VideoElsewhere(youtubeUrl: youtubeUrl, onRetry: onRetry),
              ?belowPlayer,
              const SizedBox(height: AppSpace.s6),
              _SessionFacts(
                session: session,
                // The card in place of a missing player has this button.
                youtubeUrl: controller == null ? null : youtubeUrl,
              ),
              const SizedBox(height: AppSpace.s6),
              if (session.isTalk)
                WholeWordText(
                  "This is an educational video, so it doesn't count toward "
                  'your weekly goal.',
                  style: Theme.of(context).textTheme.bodyMedium,
                )
              else
                SessionCompletionBar(
                  title: session.title,
                  onLog: onLog,
                  timesRecorded: (day) =>
                      timesRecordedOn(Singleton(), session.videoId, day),
                  next: next,
                  // A video that did not load offers "Try again" first.
                  isMain: controller != null || kIsWeb,
                ),
              ...extras,
            ],
          ),
        ),
      ),
    );
  }
}

/// The title, the length, the focus, and the credit of a session.
class _SessionFacts extends StatelessWidget {
  final GuidedSession session;
  final String? youtubeUrl;

  const _SessionFacts({required this.session, required this.youtubeUrl});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: WholeWordText(session.title, style: textTheme.headlineMedium),
        ),
        if (session.minutes case final minutes?) ...[
          const SizedBox(height: AppSpace.s1),
          Text(minutesLabel(minutes), style: textTheme.bodyMedium),
        ],
        if (session.description.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s3),
          WholeWordText(session.description, style: textTheme.bodyLarge),
        ],
        if (session.source.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s3),
          SourceCredit(session.source),
        ],
        if (youtubeUrl case final url?)
          EdgeTextButton(
            text: 'Open in YouTube',
            icon: AppIcons.external,
            onPressed: () => openInYouTube(context, url),
          ),
      ],
    );
  }
}

class _VideoFrame extends StatelessWidget {
  final WebViewController controller;
  final bool isLoading;

  const _VideoFrame({
    super.key,
    required this.controller,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.card),
          boxShadow: surfaceShadow(context),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.card),
          // The web view reads its own play button to a screen reader. The name
          // says what that button belongs to.
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Video player',
            child: Stack(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: WebViewWidget(controller: controller),
                ),
                if (isLoading) const Positioned.fill(child: _LoadingCover()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Covers the player until the first page of the embed finishes loading.
class _LoadingCover extends StatelessWidget {
  const _LoadingCover();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      color: colors.surfaceVariant,
      child: Padding(
        padding: const EdgeInsets.all(12),
        // The frame has a fixed 16:9 height, so the content scales down at
        // large text and never overflows it.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.6,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Loading video…',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Takes the place of the player when the video cannot play on this page:
/// on the web, or after the embed failed to load.
class _VideoElsewhere extends StatelessWidget {
  final String? youtubeUrl;
  final VoidCallback? onRetry;

  const _VideoElsewhere({required this.youtubeUrl, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final url = youtubeUrl;
    final openYouTube = ModernButton(
      text: 'Open in YouTube',
      icon: AppIcons.external,
      isOutlined: true,
      onPressed: () => openInYouTube(context, url),
    );
    if (kIsWeb) {
      return StatusCard(
        title: 'Watch this session on YouTube',
        lines: const [
          "When you've finished, come back here to mark the session as "
              'complete.',
        ],
        actions: [openYouTube],
      );
    }
    if (url == null) {
      return const StatusCard(
        title: 'Video unavailable',
        lines: ["ParkiWell can't play this video."],
        tone: StatusTone.attention,
      );
    }
    return StatusCard(
      title: "Couldn't load the video",
      lines: const ['Check your connection and try again.'],
      tone: StatusTone.attention,
      isLive: true,
      actions: [
        if (onRetry case final onRetry?)
          ModernButton(
            text: 'Try again',
            icon: AppIcons.refresh,
            onPressed: onRetry,
          ),
        openYouTube,
        TextActionButton(
          text: 'Open in browser',
          onPressed: () => openInAppBrowser(url),
        ),
      ],
    );
  }
}

/// Shown when the session that was opened is no longer in the catalog.
class SessionUnavailablePage extends StatelessWidget {
  final PracticeKind kind;

  const SessionUnavailablePage({super.key, required this.kind});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: '${kind.label} video',
      body: Builder(
        builder: (context) => PageScroll(
          child: EmptyState(
            title: 'Session unavailable',
            body: 'This session is no longer in the library.',
            actionLabel: 'Choose another session',
            onAction: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
    );
  }
}
