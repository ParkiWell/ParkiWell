import 'package:flutter/material.dart';

import '../services/home_layout.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart' show raisedDecoration;

/// The things a person can start at any time, one tile for each.
///
/// The saved priorities decide which [tiles] there are and their order. Nothing
/// that happens during the day changes them, so each tile stays where the hand
/// expects it.
class QuickActions extends StatelessWidget {
  final List<HomeTile> tiles;
  final ValueChanged<HomeTile> onOpen;

  const QuickActions({super.key, required this.tiles, required this.onOpen});

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _build(context, box.maxWidth));

  Widget _build(BuildContext context, double width) {
    // Five times the font size is the width of "Movement". When its share of
    // the row cannot hold it, the tiles become a list.
    final fontSize = Theme.of(context).textTheme.titleSmall?.fontSize ?? 16;
    final tileWidth = (width - AppSpace.s3 * (tiles.length - 1)) / tiles.length;
    final longestWord = MediaQuery.textScalerOf(context).scale(fontSize) * 5;
    final sideBySide = tileWidth - AppSpace.s2 * 2 >= longestWord;
    // A narrow tile gives up some of its margin for that word.
    final margin = ((tileWidth - longestWord) / 2).clamp(
      AppSpace.s2,
      AppSpace.s4,
    );

    final children = [
      for (final tile in tiles)
        _ActionTile(
          tile: tile,
          uprightMargin: sideBySide ? margin : null,
          onPressed: () => onOpen(tile),
        ),
    ];
    if (!sideBySide) {
      return Column(
        children: [
          for (final (index, tile) in children.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpace.s2),
            tile,
          ],
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, tile) in children.indexed) ...[
            if (index > 0) const SizedBox(width: AppSpace.s3),
            Expanded(child: tile),
          ],
        ],
      ),
    );
  }
}

class _ActionTile extends StatefulWidget {
  final HomeTile tile;

  /// The space beside the label when the icon sits above it. Null when the icon
  /// sits before the label.
  final double? uprightMargin;
  final VoidCallback onPressed;

  const _ActionTile({
    required this.tile,
    required this.uprightMargin,
    required this.onPressed,
  });

  @override
  State<_ActionTile> createState() => _ActionTileState();
}

class _ActionTileState extends State<_ActionTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final margin = widget.uprightMargin;
    final (glyph, tint, text) = switch (widget.tile) {
      HomeTile.logSymptom => (
        AppIcons.symptom,
        colors.symptom,
        'Log a symptom',
      ),
      HomeTile.movementVideos => (
        AppIcons.movement,
        colors.movement,
        'Movement videos',
      ),
      HomeTile.speechVideos => (
        AppIcons.speech,
        colors.speech,
        'Speech videos',
      ),
    };
    final icon = Icon(glyph, size: scaledIconSize(context, 28), color: tint);
    final style = Theme.of(context).textTheme.titleSmall;

    return AnimatedScale(
      scale: _pressed && !still ? AppMotion.pressScale : 1,
      duration: AppMotion.press,
      curve: AppMotion.curve,
      child: Semantics(
        button: true,
        child: DecoratedBox(
          decoration: raisedDecoration(context),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(AppRadius.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onHighlightChanged: (value) => setState(() => _pressed = value),
              onTap: widget.onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSpace.row,
                  minWidth: double.infinity,
                ),
                child: margin != null
                    ? Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: margin,
                          vertical: AppSpace.s4,
                        ),
                        child: Column(
                          children: [
                            icon,
                            const SizedBox(height: AppSpace.s2),
                            Text(
                              text,
                              textAlign: TextAlign.center,
                              style: style,
                            ),
                          ],
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.card,
                          vertical: AppSpace.s4,
                        ),
                        child: Row(
                          children: [
                            // Large text needs the width of the icon.
                            if (!usesLargeText(context)) ...[
                              icon,
                              const SizedBox(width: AppSpace.s4),
                            ],
                            Expanded(child: WholeWordText(text, style: style)),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
