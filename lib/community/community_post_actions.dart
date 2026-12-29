import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../utils/haptic_utils.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'post_composer_screen.dart';

void _tell(ScaffoldMessengerState messenger, String message) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final scheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}

/// Opens the composer for a new post, or for [editing].
Future<void> openPostComposer(
  BuildContext context,
  CommunityFeedController feed, {
  CommunityPost? editing,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => PostComposerScreen(feed: feed, editing: editing),
    ),
  );
  // The support message of a post in crisis language is already showing, and
  // this confirmation must not take its place.
  if (saved == true) {
    messenger.showSnackBar(
      SnackBar(content: Text(editing == null ? 'Post shared' : 'Post updated')),
    );
  }
}

Future<void> toggleLike(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) async {
  HapticUtils.lightImpact();
  final messenger = ScaffoldMessenger.of(context);
  final error = await feed.toggleLike(post);
  if (error != null) _tell(messenger, error);
}

Future<void> sharePost(BuildContext context, CommunityPost post) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await SharePlus.instance.share(
      ShareParams(text: '${post.content}\n\nShared from ParkiWell Community'),
    );
  } on Object {
    _tell(messenger, 'This post could not be shared.');
  }
}

Future<void> reportPost(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await _confirm(
    context,
    title: 'Report this post?',
    message:
        'The report goes to the ParkiWell team. Posts reported by several '
        'members are hidden automatically pending review.',
    confirmLabel: 'Report',
  );
  if (!confirmed) return;
  final error = await feed.reportPost(post);
  _tell(
    messenger,
    error ?? 'Thanks for the report. Our team will review this post.',
  );
}

Future<void> reportComment(
  BuildContext context,
  CommunityFeedController feed,
  PostComment comment,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await _confirm(
    context,
    title: 'Report this comment?',
    message:
        'The report goes to the ParkiWell team. Comments reported by several '
        'members are hidden automatically pending review.',
    confirmLabel: 'Report',
  );
  if (!confirmed) return;
  final error = await feed.reportComment(comment);
  _tell(
    messenger,
    error ?? 'Thanks for the report. Our team will review this comment.',
  );
}

Future<void> blockAuthor(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await _confirm(
    context,
    title: 'Block ${post.authorName}?',
    message:
        'Their posts and comments disappear for you. You can unblock them '
        'later under Search and filter.',
    confirmLabel: 'Block',
  );
  if (!confirmed) return;
  await feed.block(post);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        duration: const Duration(seconds: 8),
        content: Text('${post.authorName} is blocked.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => feed.unblock(post.authorId),
        ),
      ),
    );
}

Future<void> deletePost(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await _confirm(
    context,
    title: 'Delete this post?',
    message: 'The post is removed for everyone. This cannot be undone.',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (!confirmed) return;
  final error = await feed.delete(post);
  error == null ? HapticUtils.mediumImpact() : HapticUtils.error();
  _tell(messenger, error ?? 'Post deleted');
}
