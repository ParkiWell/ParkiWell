import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/session_completion_bar.dart';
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
  messenger.showSnackBar(
    const SnackBar(content: Text('YouTube could not open this video.')),
  );
}

/// The frame of a session player: the video first, then what it is, then
/// [extras], with the completion action in the dock.
class SessionPlayerPage extends StatelessWidget {
  final GuidedSession session;

  /// The player, or null when the video cannot play inside the app.
  final WebViewController? controller;
  final bool isLoading;

  /// The YouTube address of the video, or null when it has none.
  final String? youtubeUrl;
  final Future<int> Function(DateTime completedAt) onLog;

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
    this.playerKey,
    this.belowPlayer,
    this.extras = const [],
  });

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: '${session.kind.label} session',
      actions: [
        GlassIconButton(
          icon: AppIcons.external,
          tooltip: 'Open in YouTube',
          onPressed: () => openInYouTube(context, youtubeUrl),
        ),
      ],
      dock: SessionCompletionBar(title: session.title, onLog: onLog),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) => SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: pagePadding(context),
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
                _VideoElsewhere(youtubeUrl: youtubeUrl),
              ?belowPlayer,
              const SizedBox(height: 28),
              _SessionFacts(session: session),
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

  const _SessionFacts({required this.session});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            session.title,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.6),
            style: textTheme.headlineMedium,
          ),
        ),
        if (session.minutes case final minutes?) ...[
          const SizedBox(height: 6),
          Text(
            '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
            style: textTheme.titleLarge?.copyWith(
              color: session.kind.colorOf(colors),
            ),
          ),
        ],
        if (session.description.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(session.description, style: textTheme.bodyLarge),
        ],
        const SizedBox(height: 10),
        Text(
          'Pause or repeat any part. There is no rush.',
          style: textTheme.bodyLarge,
        ),
        if (session.source.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(session.source, style: textTheme.bodySmall),
        ],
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
                  'Loading the video',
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

  const _VideoElsewhere({required this.youtubeUrl});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final url = youtubeUrl;
    return GlassSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            kIsWeb ? 'This video plays on YouTube' : 'The video did not load',
            style: textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            kIsWeb
                ? 'Come back here when you finish to add it to your history.'
                : 'Check your connection, or play it another way.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          if (!kIsWeb && url != null) ...[
            ModernButton(
              text: 'Play in the browser',
              icon: AppIcons.play,
              isOutlined: true,
              onPressed: () => openInAppBrowser(url),
            ),
            const SizedBox(height: 12),
          ],
          ModernButton(
            text: 'Open in YouTube',
            icon: AppIcons.external,
            isOutlined: true,
            onPressed: () => openInYouTube(context, url),
          ),
        ],
      ),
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
      title: '${kind.label} session',
      dock: ModernButton(
        text: 'Choose another session',
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.gutter),
          child: Text(
            'This session is not available.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ),
    );
  }
}
