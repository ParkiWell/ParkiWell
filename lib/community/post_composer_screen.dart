import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/content_filter.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../legal/legal_document_screen.dart';
import '../utils/words.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/labeled_field.dart';
import '../widgets/modern_button.dart';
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

  /// A new post has one draft, and each published post has one of its own.
  late final String _draftKey = switch (widget.editing) {
    null => newPostDraft,
    final post => editDraft(post),
  };
  late final String _draftTopicKey = '$_draftKey-topic';
  late final String _draft = _singleton.communityDraft(_draftKey);

  late final _controller = TextEditingController(
    text: _draft.isEmpty ? widget.editing?.content : _draft,
  );
  late String _topic = _draftTopic();

  /// True while an edit shows what the person wrote before the app was closed.
  late bool _isRestoredEdit = !_isNew && _draft.isNotEmpty;
  late final AppLifecycleListener _lifecycle;
  bool _isSaving = false;
  String? _error;

  /// The name other members see on the post.
  String? _displayName;

  Singleton get _singleton => widget.feed.singleton;

  bool get _isNew => widget.editing == null;

  /// The topic of the draft, or the one the post starts with.
  String _draftTopic() {
    final saved = _singleton.communityDraft(_draftTopicKey);
    return postTopics.contains(saved)
        ? saved
        : widget.editing?.topic ?? defaultTopic;
  }

  /// Goes back from a draft to the text that others see.
  void _usePublished() {
    _controller.text = widget.editing!.content;
    setState(() {
      _topic = widget.editing!.topic ?? defaultTopic;
      _isRestoredEdit = false;
    });
    _forgetDraft();
  }

  bool get _hasUnsavedText =>
      _controller.text.trim() != (widget.editing?.content ?? '').trim();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChange);
    _lifecycle = AppLifecycleListener(onInactive: _keepDraft);
    _singleton.communityDisplayName().then((name) {
      if (mounted) setState(() => _displayName = name);
    });
  }

  /// Keeps unfinished text on this device, because the system can end the app
  /// at any time in the background.
  Future<void> _keepDraft() async {
    final text = _hasUnsavedText ? _controller.text : '';
    await _singleton.saveCommunityDraft(_draftKey, text);
    await _singleton.saveCommunityDraft(
      _draftTopicKey,
      text.trim().isEmpty ? '' : _topic,
    );
  }

  Future<void> _forgetDraft() async {
    await _singleton.saveCommunityDraft(_draftKey, '');
    await _singleton.saveCommunityDraft(_draftTopicKey, '');
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  String? get _tooLong {
    final over = _controller.text.trim().length - _maxLength;
    return over > 0
        ? 'Shorten the post by ${counted(over, 'character')}.'
        : null;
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
    showCrisisSupportIfNeeded(messenger, _singleton);
    await (error == null ? _forgetDraft() : _keepDraft());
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
      final leave = await (_isNew
          ? showChoiceDialog<bool>(
              context,
              title: 'Save this draft?',
              message:
                  'You can finish it later. The draft stays on this device '
                  'until you publish it, delete it, or sign out.',
              primary: const DialogChoice('Save draft', true),
              others: const [
                DialogChoice('Delete draft', false, isDestructive: true),
              ],
              cancelLabel: 'Keep writing',
            )
          : showChoiceDialog<bool?>(
              context,
              title: 'Discard changes?',
              message: "What you've written will be lost.",
              primary: const DialogChoice<bool?>('Keep writing', null),
              others: const [
                DialogChoice<bool?>('Discard', false, isDestructive: true),
              ],
              cancelLabel: null,
            ));
      if (leave == null) return;
      await (leave ? _keepDraft() : _forgetDraft());
      if (!mounted) return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final length = _controller.text.trim().length;
    final canSave = length > 0 && length <= _maxLength && !_isSaving;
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
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    semanticsLabel: 'Saving',
                  ),
                )
              : Text(
                  _isNew ? 'Publish post' : 'Save changes',
                  textScaler: buttonTextScaler(context),
                ),
        ),
        body: Builder(builder: _buildForm),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_displayName case final name? when _isNew) ...[
            MemberName(name, prefix: 'Posting as'),
            const SizedBox(height: AppSpace.s1),
            Text(
              'Other members will see this as your display name. You can change '
              'it in Profile, under Community privacy.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpace.s6),
          ],
          if (_isRestoredEdit) ...[
            Text(
              'These are your unpublished changes. Other members still see the '
              'earlier version.',
              style: textTheme.bodyMedium,
            ),
            TextActionButton(
              text: 'Go back to the published version',
              onPressed: _usePublished,
            ),
            const SizedBox(height: AppSpace.s4),
          ],
          LabeledField(
            label: 'Post',
            child: TextField(
              controller: _controller,
              minLines: 5,
              maxLines: null,
              maxLength: _maxLength,
              // Pasted text over the limit stays whole, and the message under
              // the field says how much to remove.
              maxLengthEnforcement: MaxLengthEnforcement.none,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              style: textTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: 'Ask a question or share an experience.',
                hintMaxLines: 4,
                errorText: _tooLong,
                errorMaxLines: 3,
              ),
            ),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    AppIcons.warning,
                    size: scaledIconSize(context, 22),
                    color: colors.error,
                  ),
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
          TextActionButton(
            text: 'Community rules',
            onPressed: () => openLegalDocument(
              context,
              LegalDocumentType.termsOfService,
              section: 'Community rules',
            ),
          ),
          const SizedBox(height: AppSpace.s4),
          ChoiceGroup<String>(
            title: 'Topic',
            options: [
              for (final topic in postTopics) (topic, topicLabel(topic)),
            ],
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
