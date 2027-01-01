import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/content_filter.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'community_post_actions.dart';
import 'community_resources.dart';
import 'community_widgets.dart';

/// Opens the comments of [post] and loads them in place.
Future<void> showCommentsSheet(
  BuildContext context,
  CommunityFeedController feed,
  CommunityPost post,
) {
  HapticUtils.lightImpact();
  return showAppSheet<void>(
    context: context,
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
  static const int _maxLength = ContentModerationService.maxContentLength;

  late final _draftKey = commentDraft(widget.post);
  late final _controller = TextEditingController(
    text: widget.feed.singleton.communityDraft(_draftKey),
  );
  late final AppLifecycleListener _lifecycle;

  /// The name other members see on the comment.
  String? _displayName;

  /// True when the comments on screen are from an earlier load.
  bool _isSaved = false;

  /// Null while the first load runs, and after it failed.
  List<PostComment>? _comments;
  bool _loadFailed = false;
  bool _isSending = false;
  String? _error;

  /// Crisis support for the author of a comment. It stays in the sheet,
  /// because a SnackBar would show on the page the sheet covers.
  String? _support;
  bool _hasNoPhone = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _keepDraft);
    widget.feed.singleton.communityDisplayName().then((name) {
      if (mounted) setState(() => _displayName = name);
    });
    _load();
  }

  /// Unfinished text survives a closed sheet and a closed app. Text that is
  /// being sent is kept too, in case the answer never comes.
  void _keepDraft() => unawaited(
    widget.feed.singleton.saveCommunityDraft(_draftKey, _controller.text),
  );

  @override
  void dispose() {
    _keepDraft();
    // The feed cannot rebuild while this sheet is taken out of the tree.
    scheduleMicrotask(widget.feed.noteDrafts);
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadFailed) setState(() => _loadFailed = false);
    final loaded = await widget.feed.loadComments(widget.post);
    if (!mounted) return;
    setState(() {
      // A later load that fails leaves the comments on screen.
      _comments = loaded?.comments ?? _comments;
      _isSaved = loaded?.isSaved ?? _comments != null;
      _loadFailed = _comments == null;
    });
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

  Future<void> _block(PostComment comment) async {
    final blocked = await blockMember(
      context,
      widget.feed,
      id: comment.authorId,
      name: comment.authorName,
    );
    if (blocked) await _load();
  }

  Future<void> _send() async {
    final content = _controller.text.trim();
    if (content.isEmpty || content.length > _maxLength || _isSending) return;
    HapticUtils.lightImpact();
    setState(() {
      _isSending = true;
      _error = null;
    });
    final error = await widget.feed.addComment(widget.post, content);
    // The sheet can be closed by now, and the sent text is not a draft.
    if (error == null) {
      if (mounted) _controller.clear();
      await widget.feed.singleton.saveCommunityDraft(_draftKey, '');
      await _load();
    }
    final support = widget.feed.singleton.consumeLastCommunitySupportMessage();
    if (!mounted) return;
    error == null ? HapticUtils.success() : HapticUtils.error();
    // The keyboard would leave little room for the support message.
    if (support != null) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isSending = false;
      _error = error;
      _support = support ?? _support;
    });
  }

  Future<void> _callCrisisLine() async {
    final called = await callCrisisLine();
    if (mounted) setState(() => _hasNoPhone = !called);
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
          if (_displayName case final name? when !usesLargeText(context)) ...[
            MemberName(name, prefix: 'Commenting as'),
            const SizedBox(height: AppSpace.s2),
          ],
          TextField(
            controller: _controller,
            minLines: 1,
            // Leaves room for the comments above the keyboard.
            maxLines: usesLargeText(context) ? 2 : 3,
            textCapitalization: TextCapitalization.sentences,
            style: textTheme.bodyLarge,
            // Large text makes the whole sheet scroll. The button then comes
            // to rest above the keyboard together with the field.
            scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 104),
            // Pasted text over the limit stays whole, so nothing is lost
            // without a word.
            maxLength: _maxLength,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            buildCounter: _buildCounter,
            decoration: InputDecoration(
              // The label has one line, and large text cuts a longer one off.
              labelText: usesLargeText(context) ? 'Comment' : 'Write a comment',
            ),
          ),
          const SizedBox(height: 12),
          // Rebuilds the button alone while the person types.
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (context, value, _) => FilledButton(
              onPressed:
                  value.text.trim().isEmpty ||
                      value.text.trim().length > _maxLength ||
                      _isSending
                  ? null
                  : _send,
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

  /// The limit shows once it is near. A comment is rarely that long, and the
  /// sheet has little room above the keyboard.
  Widget? _buildCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) {
    final left = _maxLength - currentLength;
    if (left > 200) return null;
    return Semantics(
      liveRegion: left < 0,
      child: Text(
        left < 0
            ? 'Shorten the comment by ${counted(-left, 'character')}.'
            : '${counted(left, 'character')} left',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: left < 0 ? context.colors.error : null,
        ),
      ),
    );
  }

  /// Crisis support sits above the comments, where it scrolls and always has
  /// room at the largest text sizes.
  Widget _buildContent(BuildContext context) {
    final support = _support;
    // Large text has no room for this beside the field.
    final name = usesLargeText(context) ? _displayName : null;
    if (support == null && name == null) return _buildComments(context);
    return ListView(
      shrinkWrap: true,
      children: [
        if (support != null) ...[
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpace.card),
              decoration: BoxDecoration(
                color: context.colors.surfaceVariant,
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(support, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: AppSpace.s4),
                  ModernButton(
                    text: callCrisisLineLabel,
                    icon: AppIcons.call,
                    isOutlined: true,
                    onPressed: _callCrisisLine,
                  ),
                  if (_hasNoPhone) ...[
                    const SizedBox(height: AppSpace.s3),
                    Text(
                      noPhoneForCrisisLine,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
        ],
        if (name != null) ...[
          MemberName(name, prefix: 'Commenting as'),
          const SizedBox(height: AppSpace.s4),
        ],
        _buildComments(context),
      ],
    );
  }

  Widget _buildComments(BuildContext context) {
    final comments = _comments;
    if (_loadFailed) {
      final online = widget.feed.isOnline;
      return SingleChildScrollView(
        child: Semantics(
          liveRegion: true,
          child: EmptyState(
            title: online ? "Couldn't load comments" : "You're offline",
            body: online
                ? 'Try again in a few minutes.'
                : 'Connect to the internet to load comments.',
            actionLabel: 'Try again',
            isPrimary: false,
            onAction: _load,
          ),
        ),
      );
    }
    if (comments == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Loading comments'),
        ),
      );
    }
    final savedNote = Text(
      widget.feed.isOnline
          ? "Couldn't refresh the comments. Showing saved ones."
          : "You're offline. Showing saved comments.",
      style: Theme.of(context).textTheme.bodyMedium,
    );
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
      // What stands above scrolls together with the comments.
      primary: false,
      physics: _support == null && !usesLargeText(context)
          ? null
          : const NeverScrollableScrollPhysics(),
      itemCount: comments.length + (_isSaved ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 20),
      itemBuilder: (context, index) {
        if (_isSaved && index == 0) return savedNote;
        final comment = comments[index - (_isSaved ? 1 : 0)];
        return _CommentRow(
          comment: comment,
          feed: widget.feed,
          onDelete: () => _delete(comment),
          onBlock: () => _block(comment),
        );
      },
    );
  }
}

class _CommentRow extends StatelessWidget {
  final PostComment comment;
  final CommunityFeedController feed;
  final VoidCallback onDelete;
  final VoidCallback onBlock;

  const _CommentRow({
    required this.comment,
    required this.feed,
    required this.onDelete,
    required this.onBlock,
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
          icon: Icon(
            AppIcons.more,
            size: scaledIconSize(context, 24),
            color: context.colors.textSecondary,
          ),
          constraints: const BoxConstraints(minWidth: 220),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            if (feed.isOwnComment(comment))
              PopupMenuItem(
                padding: AppSpace.menuItem,
                value: onDelete,
                height: AppSpace.control,
                child: Text(
                  'Delete comment',
                  style: textTheme.bodyLarge?.copyWith(
                    color: context.colors.error,
                  ),
                ),
              )
            else ...[
              PopupMenuItem(
                padding: AppSpace.menuItem,
                value: () => reportComment(context, feed, comment),
                height: AppSpace.control,
                child: Text('Report comment', style: textTheme.bodyLarge),
              ),
              PopupMenuItem(
                padding: AppSpace.menuItem,
                value: onBlock,
                height: AppSpace.control,
                child: Text('Block member', style: textTheme.bodyLarge),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
