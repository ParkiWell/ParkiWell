import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/smooth_size.dart';

/// A row that opens to show more. It is closed at first, so a page leads with
/// what most people need.
///
/// [child] sits inside the row and is built only while the row is open.
class MotionDisclosure extends StatefulWidget {
  const MotionDisclosure({
    super.key,
    required this.header,
    required this.child,
  });

  /// A disclosure with one line of text in its row.
  factory MotionDisclosure.titled(
    String title, {
    Key? key,
    required Widget child,
  }) => MotionDisclosure(
    key: key,
    header: Builder(
      builder: (BuildContext context) =>
          WholeWordText(title, style: Theme.of(context).textTheme.titleMedium),
    ),
    child: child,
  );

  final Widget header;
  final Widget child;

  @override
  State<MotionDisclosure> createState() => _MotionDisclosureState();
}

class _MotionDisclosureState extends State<MotionDisclosure> {
  static const EdgeInsets _padding = EdgeInsets.all(AppSpace.card);

  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: () {
                HapticUtils.selectionClick();
                setState(() => _open = !_open);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: _padding,
                  child: Row(
                    children: <Widget>[
                      Expanded(child: widget.header),
                      const SizedBox(width: AppSpace.s3),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        child: Icon(
                          AppIcons.down,
                          size: scaledIconSize(context, 20),
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SmoothSize(
          child: _open
              ? Padding(padding: _padding.copyWith(top: 0), child: widget.child)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
