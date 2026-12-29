import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart' show buttonTextScaler;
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

  Future<void> _delete(PostComment comment) async {
    final deleted = await deleteComment(
      context,
      widget.feed,
      widget.post,
      comment,
    );
    if (deleted) await _load();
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
    // The keyboard would leave little room for the support message.
    if (support != null) FocusManager.instance.primaryFocus?.unfocus();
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
            // Leaves room for the comments above the keyboard.
            maxLines: usesLargeText(context) ? 2 : 4,
            textCapitalization: TextCapitalization.sentences,
            style: textTheme.bodyLarge,
            decoration: InputDecoration(
              labelText: usesLargeText(context) ? 'Comment' : 'Add a comment',
            ),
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
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        semanticsLabel: 'Posting comment',
                      ),
                    )
                  : Text('Post comment', textScaler: buttonTextScaler(context)),
            ),
          ),
        ],
      ),
      child: _buildContent(context),
    );
  }

  /// Crisis support sits above the comments, where it scrolls and always has
  /// room at the largest text sizes.
  Widget _buildContent(BuildContext context) {
    final support = _support;
    if (support == null) return _buildComments(context);
    return ListView(
      shrinkWrap: true,
      children: [
        Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.all(AppSpace.card),
            decoration: BoxDecoration(
              color: context.colors.surfaceVariant,
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
            child: Text(support, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ),
        const SizedBox(height: AppSpace.s6),
        _buildComments(context),
      ],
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
          'No comments yet',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      // The support message above scrolls together with the comments.
      primary: false,
      physics: _support == null ? null : const NeverScrollableScrollPhysics(),
      itemCount: comments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 20),
      itemBuilder: (context, index) => _CommentRow(
        comment: comments[index],
        feed: widget.feed,
        onDelete: () => _delete(comments[index]),
      ),
    );
  }
}

class _CommentRow extends StatelessWidget {
  final PostComment comment;
  final CommunityFeedController feed;
  final VoidCallback onDelete;

  const _CommentRow({
    required this.comment,
    required this.feed,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final showMark = !usesLargeText(context);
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
          const SizedBox(width: AppSpace.s3),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MemberName(comment.authorName),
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
          icon: Icon(AppIcons.more, color: context.colors.textSecondary),
          constraints: const BoxConstraints(minWidth: 220),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            if (feed.isOwnComment(comment))
              PopupMenuItem(
                value: onDelete,
                height: AppSpace.control,
                child: Text(
                  'Delete comment',
                  style: textTheme.bodyLarge?.copyWith(
                    color: context.colors.error,
                  ),
                ),
              )
            else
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
