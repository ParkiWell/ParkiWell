import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';

/// Shows where records are kept: three of them slide into a phone, and the
/// phone locks. A tap plays it again.
class SetupRecordsVault extends StatefulWidget {
  final double height;

  const SetupRecordsVault({super.key, required this.height});

  @override
  State<SetupRecordsVault> createState() => _SetupRecordsVaultState();
}

class _SetupRecordsVaultState extends State<SetupRecordsVault>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  )..addListener(_feel);
  Timer? _start;
  int _felt = 0;
  bool _scheduled = false;

  /// When each record lands and when the lock closes, as fractions of the
  /// sequence.
  static const _beats = [0.34, 0.48, 0.62, 0.80];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _start?.cancel();
      _felt = _beats.length;
      _controller.value = 1;
    } else if (!_scheduled) {
      _start = Timer(const Duration(milliseconds: 260), _play);
    }
    _scheduled = true;
  }

  void _play() {
    if (!mounted) return;
    _felt = 0;
    _controller.forward(from: 0);
  }

  void _feel() {
    while (_felt < _beats.length && _controller.value >= _beats[_felt]) {
      _felt++;
      _felt == _beats.length
          ? HapticUtils.success()
          : HapticUtils.selectionClick();
    }
  }

  @override
  void dispose() {
    _start?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final records = [
      (AppIcons.medication, colors.primary, 'Levodopa', 'Taken'),
      (AppIcons.symptom, colors.speech, 'Tremor', 'Mild'),
      (AppIcons.motionCoach, colors.movement, 'Arm raises', '8 reps'),
    ];
    final still = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      image: true,
      label:
          'Medication, symptom, and exercise records stored securely on a '
          'phone.',
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: still ? null : _play,
          child: SizedBox(
            height: widget.height,
            child: FittedBox(
              child: MediaQuery.withNoTextScaling(
                child: SizedBox(
                  width: 350,
                  height: 312,
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) => _scene(context, records),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _scene(
    BuildContext context,
    List<(IconData, Color, String, String)> records,
  ) {
    final colors = context.colors;
    final t = _controller.value;
    double part(double from, double to, Curve curve) =>
        curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));
    final locked = part(_beats[3] - 0.06, _beats[3] + 0.14, Curves.easeOutBack);

    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        // The phone.
        Container(
          width: 216,
          height: 300,
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: BorderRadius.circular(42),
            border: Border.all(
              color: context.isDarkMode
                  ? const Color(0xFFDCE7FF)
                  : const Color(0xFF0B1F4D),
              width: 7,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0B1F4D).withValues(alpha: 0.30),
                blurRadius: 44,
                offset: const Offset(0, 22),
              ),
            ],
          ),
        ),
        Positioned(
          top: 18,
          child: Container(
            width: 58,
            height: 15,
            decoration: BoxDecoration(
              color: context.isDarkMode
                  ? const Color(0xFFDCE7FF)
                  : const Color(0xFF0B1F4D),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        for (var i = 0; i < records.length; i++)
          _record(
            context,
            records[i],
            i,
            part(_beats[i] - 0.28, _beats[i], Curves.easeOutCubic),
          ),
        Positioned(
          bottom: 20,
          child: Transform.scale(
            scale: locked,
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: colors.primary,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.42),
                    blurRadius: 22,
                    offset: const Offset(0, 9),
                  ),
                ],
              ),
              child: Icon(AppIcons.lock, size: 27, color: colors.textOnPrimary),
            ),
          ),
        ),
      ],
    );
  }

  /// One record. It starts wide of the phone and shrinks to fit inside.
  Widget _record(
    BuildContext context,
    (IconData, Color, String, String) record,
    int index,
    double landed,
  ) {
    final colors = context.colors;
    final (icon, color, title, value) = record;
    final side = index.isEven ? -1.0 : 1.0;
    return Positioned(
      top: 46 + index * 60,
      child: Opacity(
        opacity: (landed * 2.4).clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(side * 150 * (1 - landed), -26 * (1 - landed)),
          child: Transform.rotate(
            angle: side * 0.16 * (1 - landed),
            child: Transform.scale(
              scale: 1 + 0.34 * (1 - landed),
              child: Container(
                width: 184,
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(17),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(
                        0xFF0B1F4D,
                      ).withValues(alpha: 0.08 + 0.12 * (1 - landed)),
                      blurRadius: 14 + 12 * (1 - landed),
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 21, color: color),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
