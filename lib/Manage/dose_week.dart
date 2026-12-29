import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../home/dose_legend.dart';
import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import 'day_words.dart';
import 'medication_day.dart';

enum _Bead { taken, skipped, open }

/// The last seven days of one medication, one bead per dose. A full bead
/// was taken, a barred one was skipped, and an empty one has no record.
class DoseWeek extends StatelessWidget {
  final MedicationEntry entry;

  /// Recorded doses of [entry], in any order. Must not be empty.
  final List<DoseRecord> records;

  const DoseWeek({super.key, required this.entry, required this.records});

  static const double _size = 18;
  static const double _gap = 7;

  List<_Bead> _statusesOn(DateTime day, DateTime firstRecord) {
    final onDay = records.where(
      (record) => DateUtils.isSameDay(record.scheduledAt, day),
    );
    final taken = onDay.where((record) => record.taken).length;
    final skipped = onDay.length - taken;
    // No plan is shown before the first record, because the medication may
    // not have been added yet.
    final planned = !entry.isDueOn(day) || day.isBefore(firstRecord)
        ? 0
        : math.max(1, entry.times.length);
    return [
      for (var i = 0; i < taken; i++) _Bead.taken,
      for (var i = 0; i < skipped; i++) _Bead.skipped,
      for (var i = taken + skipped; i < planned; i++) _Bead.open,
    ];
  }

  String _describe(DateTime day, List<_Bead> statuses) {
    int count(_Bead status) => statuses.where((item) => item == status).length;
    final parts = [
      if (count(_Bead.taken) case final n when n > 0) '$n taken',
      if (count(_Bead.skipped) case final n when n > 0) '$n skipped',
      if (count(_Bead.open) case final n when n > 0) '$n not recorded',
    ];
    final name = dayLabel(day, DateTime.now());
    return '$name, ${parts.isEmpty ? 'no doses' : parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final firstRecord = DateUtils.dateOnly(
      records
          .map((record) => record.scheduledAt)
          .reduce((a, b) => a.isBefore(b) ? a : b),
    );
    final days = [
      for (var ago = 6; ago >= 0; ago--)
        DateTime(now.year, now.month, now.day - ago),
    ];

    Widget mark(_Bead status) => CustomPaint(
      size: const Size.square(_size),
      painter: _BeadPainter(status, colors),
    );
    final chart = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final day in days)
          Expanded(
            child: Builder(
              builder: (context) {
                final statuses = _statusesOn(day, firstRecord);
                final isToday = DateUtils.isSameDay(day, now);
                return Semantics(
                  label: _describe(day, statuses),
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final status in statuses.reversed) ...[
                          mark(status),
                          const SizedBox(height: _gap),
                        ],
                        const SizedBox(height: 3),
                        Text(
                          weekdayNames[day.weekday - 1].substring(0, 3),
                          maxLines: 1,
                          // Seven labels share the width of the page.
                          textScaler: MediaQuery.textScalerOf(
                            context,
                          ).clamp(maxScaleFactor: 1.3),
                          style: textTheme.labelMedium?.copyWith(
                            color: isToday
                                ? colors.textPrimary
                                : colors.textSecondary,
                            fontWeight: isToday
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chart,
        const SizedBox(height: AppSpace.s4),
        DoseLegend([
          (mark(_Bead.taken), 'Taken'),
          (mark(_Bead.skipped), 'Skipped'),
          (mark(_Bead.open), 'Not recorded'),
        ]),
      ],
    );
  }
}

class _BeadPainter extends CustomPainter {
  final _Bead status;
  final AppColors colors;

  const _BeadPainter(this.status, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    if (status == _Bead.taken) {
      canvas.drawCircle(center, radius, Paint()..color = colors.medication);
      return;
    }
    final ring = Paint()
      ..color = colors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, radius - 1, ring);
    if (status == _Bead.skipped) {
      canvas.drawLine(
        center.translate(-radius * 0.45, 0),
        center.translate(radius * 0.45, 0),
        ring..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_BeadPainter old) =>
      old.status != status || old.colors != colors;
}
