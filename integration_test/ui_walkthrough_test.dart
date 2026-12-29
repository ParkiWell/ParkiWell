import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:parkiwell/main.dart' as app;

/// Walks the real app the way a new user does and captures a screenshot at
/// every step.
///
/// Run on an iPhone simulator. Uninstall the app first to include setup and
/// the tutorial:
///   flutter drive --driver=test_driver/walkthrough_driver.dart \
///     --target=integration_test/ui_walkthrough_test.dart \
///     --dart-define=WALK_OUT=/tmp/parkiwell-walk -d "iPhone 17 Pro"
///
/// WALK_OUT is a host directory. A simulator app can write to it directly,
/// so each screenshot is on disk as soon as it is taken. Without WALK_OUT
/// the driver saves the screenshots when the test ends.
///
/// WALK_STAGE selects the stages to run as a comma-separated list of
/// setup, tabs, and features. The default runs all three.
///
/// With --dart-define=WALK_DEVICE_SHOTS=true the walk asks a host process
/// to capture each screen with `xcrun simctl io <device> screenshot`, so
/// the images include the status bar and the software keyboard. The host
/// process watches WALK_OUT for `.req-<name>` files and writes
/// `<name>.png` for each one.
///
/// A missing control is logged with a WALK-NOTE prefix and the walk
/// continues, so one broken step does not hide the screens after it.
/// Framework errors (overflows, exceptions) are logged with WALK-ERROR.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  const outDir = String.fromEnvironment('WALK_OUT');
  // True when a host watcher takes the screenshots with `simctl io`. See
  // the walkthrough runner notes in the file header.
  const deviceShots = bool.fromEnvironment('WALK_DEVICE_SHOTS');
  const stageList = String.fromEnvironment(
    'WALK_STAGE',
    defaultValue: 'setup,tabs,features',
  );
  final stages = stageList.split(',').map((s) => s.trim()).toSet();

  testWidgets('new-user walkthrough', (tester) async {
    var shotIndex = 0;
    final errors = <String>[];
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString().split('\n').first;
      final where = details.context?.toDescription() ?? '';
      errors.add('$text | $where');
      // ignore: avoid_print
      print('WALK-ERROR: $text | $where');
    };

    void note(String message) {
      // ignore: avoid_print
      print('WALK-NOTE: $message');
    }

    Future<void> wait(int ms) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> shot(String name) async {
      shotIndex += 1;
      final label = '${shotIndex.toString().padLeft(3, '0')}-$name';
      if (deviceShots && outDir.isNotEmpty) {
        // A host watcher sees the request file, takes a simulator
        // screenshot (status bar and keyboard included), and writes
        // $label.png. The walk waits for it so the screen does not change
        // during the capture.
        final target = File('$outDir/$label.png');
        await File('$outDir/.req-$label').create(recursive: true);
        for (var i = 0; i < 100 && !target.existsSync(); i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (!target.existsSync()) note('device screenshot $label timed out');
        return;
      }
      try {
        final bytes = await binding.takeScreenshot(label);
        if (outDir.isNotEmpty) {
          final file = File('$outDir/$label.png');
          await file.create(recursive: true);
          await file.writeAsBytes(bytes);
          (binding.reportData?['screenshots'] as List<dynamic>?)?.clear();
        }
      } catch (e) {
        note('screenshot $label failed: $e');
      }
    }

    Future<bool> tap(Finder finder, String what, {int settleMs = 700}) async {
      // A control below the fold is scrolled into view first, as a user
      // scrolls to it. Large text pushes many controls below the fold.
      if (finder.evaluate().isNotEmpty &&
          finder.hitTestable().evaluate().isEmpty) {
        try {
          await tester.ensureVisible(finder.first);
          await wait(400);
        } catch (_) {
          // The control is not inside a scrollable.
        }
      }
      final hittable = finder.hitTestable();
      if (hittable.evaluate().isEmpty) {
        note(
          'cannot tap "$what": '
          '${finder.evaluate().isEmpty ? 'not found' : 'found but not hittable'}',
        );
        return false;
      }
      await tester.tap(hittable.first, warnIfMissed: false);
      await wait(settleMs);
      return true;
    }

    Future<bool> tapText(String text, {int settleMs = 700}) =>
        tap(find.text(text), text, settleMs: settleMs);

    Future<bool> tapTooltip(String tooltip, {int settleMs = 700}) =>
        tap(find.byTooltip(tooltip), tooltip, settleMs: settleMs);

    /// Returns the centre and height of the first vertical scrollable that
    /// can still scroll down, or null when none can.
    ({Offset center, double height})? scrollTarget() {
      for (final element in find.byType(Scrollable).hitTestable().evaluate()) {
        final state = (element as StatefulElement).state as ScrollableState;
        final position = state.position;
        if (position.axis != Axis.vertical) continue;
        if (position.maxScrollExtent <= 0) continue;
        if (position.pixels >= position.maxScrollExtent - 1) continue;
        final box = element.renderObject! as RenderBox;
        return (
          center: box.localToGlobal(box.size.center(Offset.zero)),
          height: box.size.height,
        );
      }
      return null;
    }

    Future<void> scrollShots(String name, {int maxPages = 6}) async {
      await shot('$name-top');
      for (var page = 1; page <= maxPages; page++) {
        final target = scrollTarget();
        if (target == null) return;
        final distance = (target.height * 0.62).clamp(120.0, 520.0);
        await tester.dragFrom(target.center, Offset(0, -distance));
        await wait(650);
        await shot('$name-scroll$page');
      }
    }

    /// Returns the current screen to its top, the way a user scrolls back
    /// up. A tab reopens at the position where it was left.
    Future<void> scrollToTop() async {
      for (var i = 0; i < 8; i++) {
        var moved = false;
        for (final element
            in find.byType(Scrollable).hitTestable().evaluate()) {
          final state = (element as StatefulElement).state as ScrollableState;
          final position = state.position;
          if (position.axis != Axis.vertical || position.pixels <= 1) continue;
          final box = element.renderObject! as RenderBox;
          await tester.dragFrom(
            box.localToGlobal(box.size.center(Offset.zero)),
            Offset(0, box.size.height * 0.6),
          );
          await wait(350);
          moved = true;
          break;
        }
        if (!moved) return;
      }
    }

    /// Scrolls down until [finder] can be tapped or the page ends.
    Future<bool> scrollTo(Finder finder, String what) async {
      for (var i = 0; i < 30; i++) {
        if (finder.hitTestable().evaluate().isNotEmpty) return true;
        final target = scrollTarget();
        if (target == null) break;
        await tester.dragFrom(target.center, Offset(0, -target.height * 0.45));
        await wait(450);
      }
      final found = finder.hitTestable().evaluate().isNotEmpty;
      if (!found) note('could not scroll to "$what"');
      return found;
    }

    /// Captures the screen with the keyboard open, then closes the
    /// keyboard the way a user does before reaching for a button.
    Future<void> closeKeyboard(String shotName) async {
      await wait(500);
      await shot('$shotName-keyboard');
      FocusManager.instance.primaryFocus?.unfocus();
      await wait(600);
    }

    NavigatorState rootNavigator() =>
        tester.state<NavigatorState>(find.byType(Navigator).first);

    Future<void> back() async {
      for (final tooltip in const ['Back', 'Go back', 'Close']) {
        final control = find.byTooltip(tooltip).hitTestable();
        if (control.evaluate().isNotEmpty) {
          await tester.tap(control.first, warnIfMissed: false);
          await wait(700);
          return;
        }
      }
      if (rootNavigator().canPop()) {
        note('no back control found; popping the route directly');
        rootNavigator().pop();
      }
      await wait(700);
    }

    Future<void> popToRoot() async {
      for (var i = 0; i < 6; i++) {
        if (!rootNavigator().canPop()) break;
        rootNavigator().pop();
        await wait(500);
      }
    }

    Future<void> openTab(String tab) async {
      await popToRoot();
      await tapText(tab, settleMs: 1100);
    }

    // ----------------------------------------------------------------
    // Launch
    // ----------------------------------------------------------------
    try {
      app.main();
      await wait(600);
      await shot('splash');
      // The splash holds for its animation and the startup sync.
      for (var i = 0; i < 40; i++) {
        if (find.text('Create my care plan').evaluate().isNotEmpty ||
            find.text('Home').evaluate().isNotEmpty) {
          break;
        }
        await wait(300);
      }
      await wait(1500);

      final freshInstall = find
          .text('Create my care plan')
          .evaluate()
          .isNotEmpty;

      // --------------------------------------------------------------
      // Setup and tutorial
      // --------------------------------------------------------------
      if (freshInstall) {
        await shot('onboarding-welcome');
        await tapText('Create my care plan', settleMs: 900);
        await shot('setup-1-profile-empty');

        // Submit the empty form first, the way a hurried user does.
        await tapText('Continue to goals');
        await shot('setup-1-profile-errors');

        final fields = find.byType(TextField);
        if (fields.evaluate().length >= 2) {
          await tester.enterText(fields.at(0), 'Janet');
          await tester.enterText(fields.at(1), 'Rivera');
          await wait(300);
        } else {
          note(
            'profile step: expected 2 text fields, found '
            '${fields.evaluate().length}',
          );
        }
        await closeKeyboard('setup-1-profile');
        await shot('setup-1-profile-filled');
        await tapText('Continue to goals', settleMs: 900);
        await shot('setup-2-goals');
        await tapTooltip(
          'Increase Speech exercises weekly goal',
          settleMs: 300,
        );
        await tapText('Continue to account', settleMs: 900);
        await shot('setup-3-account-empty');
        await tapText('Create account');
        await shot('setup-3-account-errors');

        final accountFields = find.byType(TextField);
        if (accountFields.evaluate().length >= 3) {
          await tester.enterText(accountFields.at(0), 'janet@example.com');
          await tester.enterText(accountFields.at(1), 'walkthrough-pass-1');
          await tester.enterText(accountFields.at(2), 'walkthrough-pass-1');
          await wait(300);
        } else {
          note(
            'account step: expected 3 text fields, found '
            '${accountFields.evaluate().length}',
          );
        }
        await closeKeyboard('setup-3-account');
        await shot('setup-3-account-filled');
        await tapText('Create account', settleMs: 2500);
        await wait(1500);
        await shot('after-setup');
      } else {
        note('not a fresh install; setup skipped');
      }

      // The tour starts on the first launch after setup.
      await wait(1200);
      if (find.text('Start tour').evaluate().isNotEmpty ||
          find.text('Skip tour').evaluate().isNotEmpty) {
        var finished = false;
        for (var step = 1; step <= 20 && !finished; step++) {
          // Wait for the card of this step to settle.
          await wait(1400);
          final card = find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == 'TutorialTooltip',
          );
          final texts = find
              .descendant(of: card, matching: find.byType(Text))
              .hitTestable()
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .toList();
          note(
            'tour card $step: '
            '${texts.length > 1 ? texts[1] : '(card not visible)'}',
          );
          await shot('tour-${step.toString().padLeft(2, '0')}');
          var advanced = false;
          for (final label in const ['Start tour', 'Next', 'Done']) {
            final button = find.text(label).hitTestable();
            if (button.evaluate().isEmpty) continue;
            await tester.tap(button.first, warnIfMissed: false);
            advanced = true;
            finished = label == 'Done';
            break;
          }
          if (!advanced) {
            note('tour stuck at card $step: no button is reachable');
            break;
          }
        }
        await wait(900);
        if (find.text('Skip tour').evaluate().isNotEmpty ||
            find.text('Done').evaluate().isNotEmpty) {
          note('tour is still on screen after the last card');
        }
        await shot('after-tour');
      } else if (freshInstall) {
        note('the tour did not start after setup');
      }

      // --------------------------------------------------------------
      // Tab tour
      // --------------------------------------------------------------
      if (stages.contains('tabs')) {
        for (final tab in const [
          'Home',
          'Manage',
          'Recovery',
          'Community',
          'Profile',
        ]) {
          await openTab(tab);
          await scrollShots('tab-${tab.toLowerCase()}');
        }
      }

      // --------------------------------------------------------------
      // Feature flows
      // --------------------------------------------------------------
      if (stages.contains('features')) {
        // Log a symptom.
        await openTab('Manage');
        await tapText('Log a symptom', settleMs: 900);
        await scrollShots('symptom-form-empty', maxPages: 3);
        await tapText('Save symptom');
        await shot('symptom-form-validation');
        final symptomField = find.byType(TextField);
        if (symptomField.evaluate().isNotEmpty) {
          await tester.enterText(
            symptomField.first,
            'Left-hand tremor became stronger after lunch',
          );
          await wait(300);
        }
        await closeKeyboard('symptom-form');
        await tapText('Severe', settleMs: 400);
        await shot('symptom-form-filled');
        await tapText('Save symptom', settleMs: 1800);
        await shot('symptom-saved');
        await scrollShots('symptom-history', maxPages: 2);
        // Open the first entry.
        await tap(
          find.textContaining('Left-hand tremor'),
          'first symptom entry',
          settleMs: 900,
        );
        await shot('symptom-entry-actions');
        await popToRoot();

        // Add a medication.
        await openTab('Manage');
        await tapText('Add a medication', settleMs: 900);
        await shot('medication-form-empty');
        await scrollTo(find.text('Save medication'), 'Save medication');
        await tapText('Save medication');
        await shot('medication-form-validation');
        final medFields = find.byType(TextField);
        if (medFields.evaluate().length >= 2) {
          await tester.enterText(medFields.at(0), 'Carbidopa-Levodopa 25/100');
          await tester.enterText(medFields.at(1), '1 tablet with breakfast');
          await wait(300);
        }
        await closeKeyboard('medication-form');
        await tapText('Everyday', settleMs: 400);
        await shot('medication-form-filled');
        await scrollTo(find.text('Add time'), 'Add time');
        await tapText('Add time', settleMs: 900);
        await shot('medication-time-picker');
        await tapText('Set time', settleMs: 900);
        await shot('medication-time-added');
        await scrollTo(find.text('Save medication'), 'Save medication');
        await tapText('Save medication', settleMs: 1500);
        await shot('medication-saved-dialog');
        await tapText('View medications', settleMs: 1200);
        await scrollShots('medication-list', maxPages: 2);
        await tap(
          find.textContaining('Carbidopa-Levodopa'),
          'medication card',
          settleMs: 900,
        );
        await shot('medication-detail');
        await tapText('Mark as taken', settleMs: 900);
        await shot('medication-marked-taken');
        await popToRoot();

        // Home and Manage with data.
        await openTab('Home');
        await scrollShots('home-with-data', maxPages: 3);
        await openTab('Manage');
        await shot('manage-with-data');

        // Recovery: goal sheet, log sheet, history, libraries, players.
        await openTab('Recovery');
        await scrollToTop();
        // A lazy list builds rows only near the screen, so the walk
        // scrolls to the row before it looks for it.
        await scrollTo(find.text('Edit goal'), 'Edit goal');
        await tapText('Edit goal', settleMs: 900);
        await shot('recovery-goal-sheet');
        await tap(
          find.textContaining('-session goal'),
          'save goal',
          settleMs: 900,
        );
        await scrollTo(
          find.text('Log a completed session'),
          'Log a completed session',
        );
        await tapText('Log a completed session', settleMs: 900);
        await shot('recovery-log-sheet');
        await tapText('Add to History', settleMs: 1500);
        await shot('recovery-logged-snackbar');
        await wait(4500);
        await tapText('History', settleMs: 1000);
        await scrollShots('recovery-history', maxPages: 2);
        await tapText('Plan', settleMs: 900);
        if (await scrollTo(find.text('Speech sessions'), 'Speech sessions')) {
          await tapText('Speech sessions', settleMs: 1200);
          await scrollShots('speech-library', maxPages: 2);
          await tap(find.text('Start'), 'first speech Start', settleMs: 2500);
          await scrollShots('speech-player', maxPages: 2);
          await popToRoot();
        }
        await openTab('Recovery');
        if (await scrollTo(
          find.text('Physical sessions'),
          'Physical sessions',
        )) {
          await tapText('Physical sessions', settleMs: 1200);
          await shot('physical-library');
          await tap(
            find.byIcon(Icons.info_outline_rounded),
            'session guide',
            settleMs: 900,
          );
          await shot('physical-library-info');
          if (!await tapText('Got it')) await back();
          await tap(find.text('Start'), 'first physical Start', settleMs: 2500);
          await scrollShots('exercise-player', maxPages: 3);
          await popToRoot();
        }

        // Motion coach.
        await openTab('Home');
        if (await tapText('Motion coach', settleMs: 1500)) {
          await scrollShots('motion-home', maxPages: 4);
          await tapTooltip('Coaching settings', settleMs: 1000);
          await scrollShots('motion-settings', maxPages: 2);
          await back();
          await scrollToTop();
          if (await scrollTo(find.text('Your progress'), 'Your progress')) {
            await tapText('Your progress', settleMs: 1200);
            await scrollShots('motion-progress', maxPages: 2);
            await back();
          }
          if (await scrollTo(
            find.text('Seated exercises'),
            'Seated exercises',
          )) {
            await tapText('Seated exercises', settleMs: 1200);
            await scrollShots('motion-exercise-list', maxPages: 2);
            await back();
          }
          await popToRoot();
        }

        // Community.
        await openTab('Community');
        await tapText('Resources', settleMs: 900);
        await scrollShots('community-resources', maxPages: 2);
        await tapText('Feed', settleMs: 900);
        await tapTooltip('Write a post', settleMs: 1000);
        await shot('community-compose');
        await popToRoot();

        // Profile and settings.
        await openTab('Profile');
        await tapTooltip('Edit profile', settleMs: 900);
        await shot('profile-edit-sheet');
        await tapText('Cancel', settleMs: 700);
        await tapTooltip('Settings', settleMs: 1000);
        await scrollShots('settings', maxPages: 4);
        if (await scrollTo(find.text('Terms of Service'), 'Terms of Service')) {
          await tapText('Terms of Service', settleMs: 1500);
          await shot('legal-terms');
          await back();
        }
        await popToRoot();

        // Dark mode pass over the tabs and one form.
        await tapTooltip('Settings', settleMs: 1000);
        await tapText('Dark', settleMs: 1200);
        await shot('settings-dark');
        await popToRoot();
        for (final tab in const [
          'Home',
          'Manage',
          'Recovery',
          'Community',
          'Profile',
        ]) {
          await openTab(tab);
          await shot('dark-tab-${tab.toLowerCase()}');
        }
        await openTab('Manage');
        await tapText('Log a symptom', settleMs: 900);
        await shot('dark-symptom-form');
        await popToRoot();
        await tapText('Symptom Log', settleMs: 900);
        await shot('dark-symptom-history');
        await popToRoot();
        await tapText('Medications', settleMs: 900);
        await shot('dark-medication-list');
        await popToRoot();
        // Restore light mode for the next run.
        await tapTooltip('Settings', settleMs: 1000);
        await tapText('Automatic', settleMs: 1200);
        await popToRoot();
      }
    } finally {
      FlutterError.onError = originalOnError;
      // ignore: avoid_print
      print(
        'WALK-SUMMARY: ${errors.length} framework errors, '
        '$shotIndex screenshots',
      );
    }
  });
}
