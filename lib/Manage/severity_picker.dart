import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/severity.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart' show FieldError;
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/choice_row.dart';
import '../widgets/labeled_field.dart';
import '../widgets/liquid_glass.dart' show surfaceDecoration;
import '../widgets/modern_button.dart' show TextActionButton;

/// The severity that a person gives one symptom in a form.
class SymptomRating {
  SymptomRating([this.severity = const NotRated()]) : _opened = severity {
    if (severity case OwnWords(:final words)) _openWords(words);
  }

  Severity severity;
  final Severity _opened;

  /// Holds the words of the person while the field for them is open.
  TextEditingController? get words => _words;
  TextEditingController? _words;

  void _openWords(String text) => _words = TextEditingController(text: text);

  void useLevel(SeverityLevel level) {
    severity = StandardSeverity(level);
    _closeWords();
  }

  void useOwnWords() {
    severity = const NotRated();
    _openWords('');
  }

  void remove() {
    severity = const NotRated();
    _closeWords();
  }

  /// Leaves the field for the words when it is empty.
  void settle() {
    if (severity is NotRated) _closeWords();
  }

  /// False for a number alone, which earlier versions of the app show as a level.
  /// One that is stored already does not stop the person from changing the rest
  /// of the entry.
  bool get isValid =>
      severity is! OwnWords ||
      severity == _opened ||
      !Severity.isOnlyNumber(severity.stored);

  void dispose() => _closeWords();

  void _closeWords() {
    // The field that uses it is still on screen until the next frame.
    final words = _words;
    if (words != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => words.dispose());
    }
    _words = null;
  }
}

/// One symptom with its severity. A tap on the first line opens the levels, and
/// the line says "Not rated" until there is an answer, so nobody saves an entry
/// without a severity unknowingly.
class SeverityPanel extends StatelessWidget {
  const SeverityPanel({
    super.key,
    required this.title,
    required this.rating,
    required this.isOpen,
    required this.onToggle,
    required this.onLevel,
    required this.onOwnWords,
    required this.onRemove,
    required this.onWordsChanged,
    required this.onWordsDone,
    this.question,
    this.error,
  });

  final String title;
  final SymptomRating rating;
  final bool isOpen;

  /// Stands above the levels when "how severe" does not fit the symptom.
  final String? question;
  final String? error;
  final VoidCallback onToggle;
  final ValueChanged<SeverityLevel> onLevel;

  /// Opens the field for the words of the person.
  final VoidCallback onOwnWords;

  /// Makes the symptom "Not rated" again.
  final VoidCallback onRemove;
  final ValueChanged<String> onWordsChanged;
  final VoidCallback onWordsDone;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: surfaceDecoration(context),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(AppRadius.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            if (isOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s3,
                  0,
                  AppSpace.s3,
                  AppSpace.s1,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (question case final question?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.s1,
                          0,
                          AppSpace.s1,
                          AppSpace.s2,
                        ),
                        child: Text(question, style: textTheme.bodyMedium),
                      ),
                    SeverityPicker(
                      // Words such as "mild, but all day" begin like a level.
                      value: rating.words == null
                          ? rating.severity.level
                          : null,
                      onChanged: onLevel,
                    ),
                    if (rating.words case final words?)
                      _ownWords(context, words),
                    Wrap(
                      spacing: AppSpace.s4,
                      children: [
                        if (rating.words == null)
                          TextActionButton(
                            text: 'Use your own words',
                            semanticLabel: 'Use your own words for $title',
                            onPressed: onOwnWords,
                          ),
                        if (rating.severity is! NotRated)
                          TextActionButton(
                            text: 'Remove rating',
                            semanticLabel: 'Remove the rating of $title',
                            onPressed: onRemove,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final severity = rating.severity;
    final large = usesLargeText(context);
    return Semantics(
      container: true,
      button: true,
      expanded: isOpen,
      label: '$title, ${severity.phrase}',
      onTap: onToggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.row),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s4,
              vertical: AppSpace.s3,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWordText(title, style: textTheme.titleMedium),
                      WholeWordText(
                        severity.label,
                        style: textTheme.bodyMedium?.copyWith(
                          color: context.colors.textPrimary,
                        ),
                      ),
                      if (severity.level case final level? when !isOpen)
                        Text(level.feeling, style: textTheme.bodySmall),
                    ],
                  ),
                ),
                if (severity.level case final level? when !large) ...[
                  const SizedBox(width: AppSpace.s3),
                  SeverityMeter(level),
                ],
                const SizedBox(width: AppSpace.s3),
                Icon(
                  isOpen ? AppIcons.up : AppIcons.down,
                  size: scaledIconSize(context, 18),
                  color: context.colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ownWords(BuildContext context, TextEditingController words) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s1,
          AppSpace.s2,
          AppSpace.s1,
          AppSpace.s3,
        ),
        child: LabeledField(
          label: 'In your own words',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: words,
                autofocus: words.text.isEmpty,
                style: Theme.of(context).textTheme.bodyLarge,
                textInputAction: TextInputAction.done,
                inputFormatters: [_fitsSeverity],
                decoration: const InputDecoration(
                  hintText: 'For example, worse than usual',
                ),
                onChanged: onWordsChanged,
                onSubmitted: (_) => onWordsDone(),
              ),
              if (error case final error?) FieldError(error),
            ],
          ),
        ),
      );

  /// Keeps the text as long as [Severity.maximumLength] allows. The limit counts
  /// what is stored, so one picture letter can count as several.
  static final TextInputFormatter _fitsSeverity =
      TextInputFormatter.withFunction((old, next) {
        if (next.text.length <= Severity.maximumLength) return next;
        var kept = '';
        for (final letter in next.text.characters) {
          if (kept.length + letter.length > Severity.maximumLength) break;
          kept += letter;
        }
        return TextEditingValue(
          text: kept,
          selection: TextSelection.collapsed(offset: kept.length),
        );
      });
}

/// The five levels, one choice of the same size for each.
///
/// The word names a level. The bars beside it are the picture that the lists
/// use for the same level.
class SeverityPicker extends StatelessWidget {
  /// Null until the person selects a level.
  final SeverityLevel? value;
  final ValueChanged<SeverityLevel> onChanged;

  const SeverityPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  void _select(SeverityLevel level) {
    // A more severe level gives a stronger tap.
    switch (level) {
      case SeverityLevel.veryMild || SeverityLevel.mild:
        HapticUtils.selectionClick();
      case SeverityLevel.moderate || SeverityLevel.severe:
        HapticUtils.lightImpact();
      case SeverityLevel.verySevere:
        HapticUtils.mediumImpact();
    }
    onChanged(level);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, level) in SeverityLevel.values.indexed) ...[
        if (index > 0) const SizedBox(height: AppSpace.s2),
        ChoiceRow(
          label: level.label,
          semanticLabel: '${level.label}, severity ${level.rank} of 5',
          semanticHint: level.feeling,
          selected: level == value,
          // Large text needs the width for the word.
          trailing: usesLargeText(context) ? null : SeverityMeter(level),
          onTap: () => _select(level),
        ),
      ],
    ],
  );
}

/// The level of a symptom as five small bars. The words beside it carry the same
/// meaning, so the picture is never needed to read a level.
///
/// Only a standard level has one. Empty bars would look like a severity of zero.
class SeverityMeter extends StatelessWidget {
  final SeverityLevel level;

  const SeverityMeter(this.level, {super.key});

  static const Size size = Size(38, 30);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExcludeSemantics(
      child: CustomPaint(
        size: size,
        painter: _MeterPainter(
          level.rank,
          colors.primary,
          colors.divider,
          // The strong gray of high contrast would look filled as well.
          isRestOutlined: MediaQuery.highContrastOf(context),
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  final int level;
  final Color fill;
  final Color rest;
  final bool isRestOutlined;

  const _MeterPainter(
    this.level,
    this.fill,
    this.rest, {
    required this.isRestOutlined,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 3.0;
    final width = (size.width - gap * 4) / 5;
    for (var i = 0; i < 5; i++) {
      final height = size.height * (0.36 + 0.16 * i);
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (width + gap), size.height - height, width, height),
        const Radius.circular(2.5),
      );
      if (i < level) {
        canvas.drawRRect(bar, Paint()..color = fill);
      } else if (isRestOutlined) {
        canvas.drawRRect(
          bar.deflate(0.5),
          Paint()
            ..color = rest
            ..style = PaintingStyle.stroke,
        );
      } else {
        canvas.drawRRect(bar, Paint()..color = rest);
      }
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.level != level ||
      old.fill != fill ||
      old.rest != rest ||
      old.isRestOutlined != isRestOutlined;
}
