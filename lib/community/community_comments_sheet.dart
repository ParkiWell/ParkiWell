import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/sheet_frame.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'community_post_actions.dart';
import 'community_widgets.dart';

/// Opens the comments of [post] and loads them in place.
Future<void> showCommentsSheet(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) {
  HapticUtils.lightImpact();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CommentsSheet(feed: feed, post: post),
  );
}

class _CommentsSheet extends StatefulWidget {
  final CommunityFeedController feed;
  final CommunityPost post;

  const _CommentsSheet({required this.feed, required this.post});

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _controller = TextEditingController();

  /// Null while the first load runs.
  List<PostComment>? _comments;
  bool _isSending = false;
  String? _error;

  /// Crisis support for the author of the last comment. It stays in the
  /// sheet, because a SnackBar would show on the page the sheet covers.
  String? _support;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final comments = await widget.feed.loadComments(widget.post);
    if (mounted) setState(() => _comments = comments);
  }

  Future<void> _send() async {
    final content = _controller.text.trim();
    if (content.isEmpty || _isSending) return;
    HapticUtils.lightImpact();
    setState(() {
      _isSending = true;
      _error = null;
    });
    final error = await widget.feed.addComment(widget.post, content);
    if (error == null) await _load();
    final support = widget.feed.singleton.consumeLastCommunitySupportMessage();
    if (!mounted) return;
    error == null ? HapticUtils.success() : HapticUtils.error();
    setState(() {
      _isSending = false;
      _error = error;
      _support = support;
      if (error == null) _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return SheetFrame(
      title: 'Comments',
      action: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_support case final support?) ...[
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.surfaceVariant,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                child: Text(support, style: textTheme.bodyLarge),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_error case final error?) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _controller,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            style: textTheme.bodyLarge,
            decoration: const InputDecoration(hintText: 'Add a comment'),
          ),
          const SizedBox(height: 12),
          // Rebuilds the button alone while the person types.
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (context, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty || _isSending ? null : _send,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSpace.control),
              ),
              child: _isSending
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Text('Send comment'),
            ),
          ),
        ],
      ),
      child: _buildComments(context),
    );
  }

  Widget _buildComments(BuildContext context) {
    final comments = _comments;
    if (comments == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Loading comments'),
        ),
      );
    }
    if (comments.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Text(
          'No comments yet. A kind word goes a long way.',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: comments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 20),
      itemBuilder: (context, index) =>
          _CommentRow(comment: comments[index], feed: widget.feed),
    );
  }
}

class _CommentRow extends StatelessWidget {
  final PostComment comment;
  final CommunityFeedController feed;

  const _CommentRow({required this.comment, required this.feed});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final showMark = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showMark) ...[
          AuthorMark(
            authorId: comment.authorId,
            imagePath: comment.authorImage,
            ownImagePath: feed.singleton.image,
            size: 32,
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(comment.authorName, style: textTheme.titleMedium),
              Text(
                formatPostTime(comment.createdAt),
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Text(comment.content, style: textTheme.bodyLarge),
            ],
          ),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: 'Comment options',
          icon: Icon(AppIcons.more, color: context.colors.textTertiary),
          constraints: const BoxConstraints(minWidth: 220),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: () => reportComment(context, feed, comment),
              height: AppSpace.control,
              child: Text('Report comment', style: textTheme.bodyLarge),
            ),
          ],
        ),
      ],
    );
  }
}
