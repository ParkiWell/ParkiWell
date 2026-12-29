import 'dart:io';

import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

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

  static const List<(Color, Color)> _blends = [
    (Color(0xFF2866EE), Color(0xFF8DB8FF)),
    (Color(0xFF0F7A78), Color(0xFF6FE0DA)),
    (Color(0xFF1949B8), Color(0xFF2ECFC0)),
    (Color(0xFF5A8DFF), Color(0xFFDCEBFF)),
    (Color(0xFF0C8582), Color(0xFF5A8DFF)),
    (Color(0xFF12388F), Color(0xFF5C97FF)),
  ];

  @override
  Widget build(BuildContext context) {
    // String.hashCode can differ between runs. The sum of the characters
    // keeps one member in one color.
    final sum = authorId.codeUnits.fold<int>(0, (total, unit) => total + unit);
    final (dark, light) = _blends[sum % _blends.length];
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
        shape: StadiumBorder(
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
                    Icon(AppIcons.check, size: 16, color: foreground),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (value, label) in options)
              ChoicePill(
                label: label,
                selected: value == selected,
                onTap: () => onSelected(value),
              ),
          ],
        ),
      ],
    );
  }
}
