import 'package:flutter/material.dart';

enum TutorialTooltipPosition { above, below }

/// One card of the guided tour.
class TutorialStep {
  /// The widget to spotlight. Null shows a centered card with no spotlight,
  /// for the welcome and the closing card.
  final GlobalKey? targetKey;
  final String title;
  final String description;

  /// Replaces "Next" on the primary button.
  final String? actionLabel;
  final EdgeInsets spotlightPadding;
  final TutorialTooltipPosition tooltipPosition;

  /// Runs when the step becomes current, before its target is located.
  /// Steps use it to switch to the tab that holds the target.
  final VoidCallback? onStepStarted;

  /// An optional step is skipped when its target is not on screen, for a
  /// feature that a build or a device can turn off.
  final bool optional;

  const TutorialStep({
    required this.title,
    required this.description,
    this.targetKey,
    this.actionLabel,
    this.spotlightPadding = const EdgeInsets.all(8),
    this.tooltipPosition = TutorialTooltipPosition.below,
    this.onStepStarted,
    this.optional = false,
  });
}

/// The guided tour. It starts only when the person asks for it.
class TutorialService extends ChangeNotifier {
  static final TutorialService _instance = TutorialService._internal();
  factory TutorialService() => _instance;
  TutorialService._internal();

  List<TutorialStep> _steps = const <TutorialStep>[];
  VoidCallback? _onEnd;
  int _currentStepIndex = -1;
  int _lastAnnouncedStep = -1;

  bool get isActive =>
      _currentStepIndex >= 0 && _currentStepIndex < _steps.length;
  int get currentStepIndex => _currentStepIndex;
  int get totalSteps => _steps.length;
  TutorialStep? get currentStep => isActive ? _steps[_currentStepIndex] : null;
  bool get canGoBack => _currentStepIndex > 0;

  bool _isRequested = false;

  /// Whether the tour was asked for and has not started yet.
  bool get isRequested => _isRequested;

  /// Asks the overlay around the tabs to start the tour.
  void request() {
    _isRequested = true;
    notifyListeners();
  }

  /// Shows [steps]. [onEnd] runs after the last step or when the person skips
  /// the rest.
  void start(List<TutorialStep> steps, {VoidCallback? onEnd}) {
    _isRequested = false;
    if (steps.isEmpty) return;
    _steps = List<TutorialStep>.from(steps);
    _onEnd = onEnd;
    _currentStepIndex = 0;
    _lastAnnouncedStep = -1;
    _announceStepIfNeeded();
    notifyListeners();
  }

  void next() {
    if (!isActive) return;
    _currentStepIndex += 1;
    if (_currentStepIndex >= _steps.length) {
      complete();
      return;
    }
    _announceStepIfNeeded();
    notifyListeners();
  }

  void previous() {
    if (!canGoBack) return;
    _currentStepIndex -= 1;
    _lastAnnouncedStep = -1;
    _announceStepIfNeeded();
    notifyListeners();
  }

  /// Ends the tour, after the last step or before.
  void complete() {
    final onEnd = _onEnd;
    dismiss();
    onEnd?.call();
  }

  void dismiss() {
    _isRequested = false;
    _steps = const <TutorialStep>[];
    _onEnd = null;
    _currentStepIndex = -1;
    _lastAnnouncedStep = -1;
    notifyListeners();
  }

  void _announceStepIfNeeded() {
    if (!isActive) return;
    if (_lastAnnouncedStep == _currentStepIndex) return;
    _lastAnnouncedStep = _currentStepIndex;
    _steps[_currentStepIndex].onStepStarted?.call();
  }
}
