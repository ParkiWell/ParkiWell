import 'package:flutter/material.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/exerciseVideo.dart';
import 'package:parkiwell/Recovery/games.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/Recovery/speechAudio.dart';
import 'package:parkiwell/settings.dart';

final Map<String, WidgetBuilder> _routeBuilders = {
  '/editLogScreen': (context) => const EditLogScreen(),
  '/editScheduleScreen': (context) => const EditScheduleScreen(),
  '/logScreen': (context) => const LogScreen(),
  '/scheduleScreen': (context) => const ScheduleScreen(),
  '/exerciseScreen': (context) => const ExerciseScreen(),
  '/exerciseVideoScreen': (context) => const ExerciseVideo(),
  '/speechAudio': (context) => const SpeechAudio(),
  '/gamesScreen': (context) => const GamesScreen(),
  '/speechScreen': (context) => const SpeechScreen(),
  '/settingsScreen': (context) => const SettingsScreen(),
};

/// Builds named routes as [MaterialPageRoute] so each platform gets its own
/// transition. On iOS that is the standard push with the edge-swipe back
/// gesture, which a custom [PageRouteBuilder] does not provide.
Route<dynamic>? onGenerateAppRoute(RouteSettings settings) {
  final builder = _routeBuilders[settings.name];
  if (builder == null) return null;

  return MaterialPageRoute<dynamic>(settings: settings, builder: builder);
}

// Keep plain map for route name checks (e.g. tests that inspect route keys)
var namedRoutes = _routeBuilders;
