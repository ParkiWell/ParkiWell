import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../Manage/confirm_delete.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'post_composer_screen.dart';

/// Asks before an action. Cancel sits below the answer that acts.
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async =>
    await showChoiceDialog<bool>(
      context,
      title: title,
      message: message,
      primary: DialogChoice(confirmLabel, true),
    ) ??
    false;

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
  feed.noteDrafts();
  // The support message of a post in crisis language is already showing, and
  // this confirmation must not take its place.
  if (saved == true) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(editing == null ? 'Post published' : 'Post updated'),
      ),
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
  if (error != null) showAppMessageOn(messenger, error);
}

Future<void> sharePost(BuildContext context, CommunityPost post) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await SharePlus.instance.share(
      ShareParams(text: '${post.content}\n\nShared from ParkiWell Community'),
    );
  } on Object {
    showAppMessageOn(messenger, "Couldn't share this post. Try again.");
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
        'Your report is recorded for review. A post reported by three members '
        'is hidden automatically. To stop seeing this member, choose Block '
        'member in the same menu.',
    confirmLabel: 'Send report',
  );
  if (!confirmed) return;
  final error = await feed.reportPost(post);
  showAppMessageOn(messenger, error ?? 'Report sent');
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
        'Your report is recorded for review. A comment reported by three '
        'members is hidden automatically. To stop seeing this member, choose '
        'Block member in the same menu.',
    confirmLabel: 'Send report',
  );
  if (!confirmed) return;
  final error = await feed.reportComment(comment);
  showAppMessageOn(messenger, error ?? 'Report sent');
}

/// Returns true when the member is blocked.
Future<bool> blockMember(
  BuildContext context,
  CommunityFeedController feed, {
  required String id,
  required String name,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await _confirm(
    context,
    title: 'Block $name?',
    message:
        'You will no longer see posts or comments from this member. You can '
        'unblock them in Profile, under Community privacy.',
    confirmLabel: 'Block member',
  );
  if (!confirmed) return false;
  await feed.block(id, name);
  showAppMessageOn(messenger, '$name blocked', onUndo: () => feed.unblock(id));
  return true;
}

/// Returns true when the comment is gone.
Future<bool> deleteComment(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
  PostComment comment,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await confirmDelete(
    context,
    title: 'Delete this comment?',
    message:
        'The comment will be permanently deleted for everyone. This cannot be '
        'undone.',
    keepLabel: 'Keep comment',
    deleteLabel: 'Delete comment',
  );
  if (!confirmed) return false;
  final error = await feed.deleteComment(post, comment);
  error == null ? HapticUtils.mediumImpact() : HapticUtils.error();
  showAppMessageOn(messenger, error ?? 'Comment deleted');
  return error == null;
}

Future<void> deletePost(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await confirmDelete(
    context,
    title: 'Delete this post?',
    message:
        'The post will be permanently deleted for everyone. This cannot be '
        'undone.',
    keepLabel: 'Keep post',
    deleteLabel: 'Delete post',
  );
  if (!confirmed) return;
  final error = await feed.delete(post);
  error == null ? HapticUtils.mediumImpact() : HapticUtils.error();
  showAppMessageOn(messenger, error ?? 'Post deleted');
}
