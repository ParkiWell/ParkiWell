import 'dart:io';

import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/soft_breaks.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;

/// Shows crisis support resources when the last community action contained
/// crisis language. The content is never blocked for this reason. The
/// message tells the author where to get help.
void showCrisisSupportIfNeeded(
  ScaffoldMessengerState messenger,
  Singleton singleton,
) {
  final support = singleton.consumeLastCommunitySupportMessage();
  if (support == null) return;
  messenger.showSnackBar(
    SnackBar(content: Text(support), duration: const Duration(seconds: 10)),
  );
}

/// The mark of an author: a disc of two blended colors that stay the same
/// for one member, so a reader can follow a person through a thread of
/// numbered aliases. A person's own photo shows in its place.
class AuthorMark extends StatelessWidget {
  final String authorId;
  final String imagePath;

  /// The photo of the person on this device.
  final String ownImagePath;
  final double size;

  const AuthorMark({
    super.key,
    required this.authorId,
    required this.imagePath,
    required this.ownImagePath,
    this.size = 40,
  });

  static const String _defaultImage = '711128';

  static List<(Color, Color)> _blendsOf(AppColors colors) => [
    (colors.primary, colors.primaryLight),
    (colors.secondary, colors.secondaryLight),
    (colors.primaryDark, colors.secondaryLight),
    (colors.primaryLight, colors.surfaceVariant),
    (colors.secondary, colors.primaryLight),
    (colors.primaryDark, colors.primary),
  ];

  @override
  Widget build(BuildContext context) {
    // String.hashCode can differ between runs. The sum of the characters
    // keeps one member in one color.
    final sum = authorId.codeUnits.fold<int>(0, (total, unit) => total + unit);
    final blends = _blendsOf(context.colors);
    final (dark, light) = blends[sum % blends.length];
    final disc = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: sum.isEven ? Alignment.topLeft : Alignment.topRight,
          end: sum.isEven ? Alignment.bottomRight : Alignment.bottomLeft,
          colors: [light, dark],
        ),
      ),
    );

    // Server rows can carry any file path. Only the photo of the person who
    // owns this device is read from disk.
    Widget? photo;
    if (imagePath.isNotEmpty && !imagePath.contains(_defaultImage)) {
      if (imagePath.startsWith('images/')) {
        photo = Image.asset(
          imagePath,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => disc,
        );
      } else if (imagePath == ownImagePath) {
        photo = Image.file(
          File(imagePath),
          fit: BoxFit.cover,
          // Decodes near the size on screen, not at the size of the photo.
          cacheWidth: 144,
          errorBuilder: (_, _, _) => disc,
        );
      }
    }
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: photo == null ? disc : ClipOval(child: photo),
      ),
    );
  }
}

/// The name of a member, which wraps after the hyphen of an alias when text
/// is large.
class MemberName extends StatelessWidget {
  final String name;

  /// Goes before the name, as in "Posting as".
  final String? prefix;

  /// Goes after the name, as in "(you)".
  final String? suffix;

  const MemberName(this.name, {super.key, this.prefix, this.suffix});

  @override
  Widget build(BuildContext context) {
    final text = [?prefix, name, ?suffix].join(' ');
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: WholeWordText(
        usesLargeText(context) ? withSoftBreaks(text) : text,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}

/// One option in a set of topics or orders.
///
/// The selected state shows a filled shape and a check, so it does not
/// depend on color alone.
class ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = selected ? colors.textOnPrimary : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? context.filledButtonColor : colors.surface,
        // A full capsule on one line. Two lines keep the same corners.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: selected
              ? BorderSide.none
              : BorderSide(color: colors.border, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(
                      AppIcons.check,
                      size: scaledIconSize(context, 16),
                      color: foreground,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: WholeWordText(
                      label,
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge?.copyWith(color: foreground),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A filter that is set. A tap takes it away.
class FilterPill extends StatelessWidget {
  final String label;
  final VoidCallback onRemove;

  const FilterPill({super.key, required this.label, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: 'Remove filter: $label',
      excludeSemantics: true,
      onTap: onRemove,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: colors.border, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticUtils.selectionClick();
            onRemove();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: WholeWordText(
                      label,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(width: AppSpace.s2),
                  Icon(
                    AppIcons.close,
                    size: scaledIconSize(context, 18),
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A set of [ChoicePill]s with a heading.
class ChoiceGroup<T> extends StatelessWidget {
  final String title;
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  const ChoiceGroup({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final pills = [
      for (final (value, label) in options)
        ChoicePill(
          label: label,
          selected: value == selected,
          onTap: () => onSelected(value),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        const SizedBox(height: AppSpace.heading),
        if (usesLargeText(context))
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, pill) in pills.indexed) ...[
                if (index > 0) const SizedBox(height: AppSpace.s2),
                pill,
              ],
            ],
          )
        else
          Wrap(spacing: AppSpace.s2, runSpacing: AppSpace.s3, children: pills),
      ],
    );
  }
}
