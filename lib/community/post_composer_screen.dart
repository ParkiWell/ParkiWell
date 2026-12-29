import 'package:flutter/material.dart';

import '../services/content_filter.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'community_widgets.dart';

/// Writes a new post, or changes [editing]. Pops true after a save.
class PostComposerScreen extends StatefulWidget {
  final CommunityFeedController feed;
  final CommunityPost? editing;

  const PostComposerScreen({super.key, required this.feed, this.editing});

  @override
  State<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends State<PostComposerScreen> {
  static const int _maxLength = ContentModerationService.composeMaxLength;

  late final _controller = TextEditingController(text: widget.editing?.content);
  late String _topic = widget.editing?.topic ?? defaultTopic;
  bool _isSaving = false;
  String? _error;

  /// The name other members see on the post.
  String? _displayName;

  bool get _isNew => widget.editing == null;

  bool get _hasUnsavedText =>
      _controller.text.trim() != (widget.editing?.content ?? '').trim();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChange);
    widget.feed.singleton.communityDisplayName().then((name) {
      if (mounted) setState(() => _displayName = name);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTextChange() => setState(() => _error = null);

  Future<void> _save() async {
    final content = _controller.text.trim();
    if (content.isEmpty || content.length > _maxLength || _isSaving) return;
    HapticUtils.lightImpact();
    setState(() {
      _isSaving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final error = await widget.feed.publish(
      content: content,
      topic: _topic,
      editing: widget.editing,
    );
    showCrisisSupportIfNeeded(messenger, widget.feed.singleton);
    if (!mounted) return;
    if (error == null) {
      HapticUtils.success();
      navigator.pop(true);
      return;
    }
    HapticUtils.error();
    setState(() {
      _isSaving = false;
      _error = error;
    });
  }

  Future<void> _leave() async {
    if (_isSaving) return;
    if (_hasUnsavedText) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text('Leave without saving?'),
          content: const Text('Your text will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              child: const Text('Leave'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep writing'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _controller.text.trim().isNotEmpty && !_isSaving;
    return PopScope(
      canPop: !_isSaving && !_hasUnsavedText,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: AppPage(
        title: _isNew ? 'New post' : 'Edit post',
        onBack: _leave,
        // A FilledButton, because the action is disabled until there is text
        // and ModernButton has no disabled state.
        dock: FilledButton(
          onPressed: canSave ? _save : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(AppSpace.control),
          ),
          child: _isSaving
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : Text(_isNew ? 'Share post' : 'Save changes'),
        ),
        body: Builder(builder: _buildForm),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_displayName case final name?) ...[
            Text(
              'You appear as $name.',
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpace.tight),
          ],
          TextField(
            controller: _controller,
            minLines: 6,
            maxLines: null,
            maxLength: _maxLength,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            style: textTheme.bodyLarge?.copyWith(fontSize: 19),
            decoration: const InputDecoration(
              hintText: 'Ask a question, or share what helped you today.',
              hintMaxLines: 4,
            ),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(AppIcons.warning, size: 22, color: colors.error),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      error,
                      style: textTheme.bodyLarge?.copyWith(color: colors.error),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          ChoiceGroup<String>(
            title: 'Topic',
            options: [for (final topic in postTopics) (topic, topic)],
            selected: _topic,
            onSelected: (topic) {
              HapticUtils.selectionClick();
              setState(() => _topic = topic);
            },
          ),
        ],
      ),
    );
  }
}
