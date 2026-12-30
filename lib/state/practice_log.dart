import 'package:uuid/uuid.dart';

/// The practice videos, the finished sessions, and the weekly goals, with
/// everything that is counted from them.
///
/// It only holds the values. [RecordChanges] records and deletes sessions.
class PracticeLog {
  final Uuid _uuid = const Uuid();

  // Speech therapy exercises for Parkinson's (official YouTube channels)
  Map<String, List<String>> speeches = {
    "0ndTdBnVwFY": [
      "LSVT LOUD Introduction",
      "An introduction to LSVT LOUD, a voice program for people with Parkinson's, from LSVT Global.",
      "9:55",
      "Source: LSVT Global (YouTube)",
    ],
    "fJXCDDZJLDg": [
      "Introduction to LSVT LOUD",
      "An overview of LSVT LOUD that introduces its daily voice exercises.",
      "",
      "Source: LSVT Global (YouTube)",
    ],
    "dzKy4vKp5_I": [
      "Voice Exercises with Rachel",
      "Guided vocal warm-ups and speaking exercises for people with Parkinson's.",
      "25:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "0TKUdR5Nisk": [
      "Beatles Sing Along",
      "A sing-along for practicing a loud, clear voice, rhythm, and articulation.",
      "45:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "zO5KQb4mUFA": [
      "Speaking with INTENT",
      "A talk about speaking with intent, swallowing, and communication with Parkinson's.",
      "53:00",
      "Source: UT Southwestern Medical Center (YouTube)",
    ],
    "RmWOwGvyVZI": [
      "LSVT BIG & LOUD Combined",
      "Voice exercises from LSVT LOUD and movement exercises from LSVT BIG in one session.",
      "15:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "L8bkqvf6TRs": [
      "LSVT LOUD Vocal Therapy",
      "A voice session that focuses on loudness, breath support, and clear speech.",
      "22:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "kGZYg19rYCU": [
      "SPEAK OUT! Program Overview",
      "An overview of SPEAK OUT!, a program for speaking with intent, from Parkinson Voice Project.",
      "8:00",
      "Source: Parkinson Voice Project (YouTube)",
    ],
    "O0k_3tsrVYA": [
      "SPEAK OUT! Lesson 4",
      "A guided speech lesson from Parkinson Voice Project's SPEAK OUT! series.",
      "30:00",
      "Source: Parkinson Voice Project (YouTube)",
    ],
    "BNZ3XrGc-aw": [
      "Let's Talk Speech: Part 1",
      "A talk about common speech changes in Parkinson's and practical ways to communicate.",
      "35:00",
      "Source: APDA (YouTube)",
    ],
    "WjQRwn8SFZk": [
      "Speech & Swallowing in PD",
      "A discussion of speech and swallowing with Parkinson's, from the American Parkinson Disease Association.",
      "58:00",
      "Source: APDA (YouTube)",
    ],
  };

  // Physical therapy exercises from official Parkinson-focused sources
  Map<String, List<String>> exercises = {
    "QbWyxn8XE-I": [
      "Exercise Essentials: Intro",
      "An introduction to exercise with Parkinson's from the Davis Phinney Foundation.",
      "10:00",
      "Source: Davis Phinney Foundation (YouTube)",
    ],
    "AZV3_NfcpVs": [
      "Sit 'n' Fit Workout",
      "A chair-based aerobic session.",
      "14:05",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "HHtgtNmBivo": [
      "Chair Workout for Balance",
      "A chair workout that focuses on balance and mobility.",
      "35:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "4wB43bbSdm8": [
      "Seated Workout",
      "A seated movement session that focuses on coordination.",
      "12:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "No2EIvShhP0": [
      "Reach Your Peak Chair Class",
      "A chair workout with mobility and coordination exercises from Parkinson's UK.",
      "30:00",
      "Source: Parkinson's UK (YouTube)",
    ],
    "RfI_v-HQb5I": [
      "Managing Symptoms Exercises",
      "A session of seated exercises to follow at home.",
      "20:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "G5OvzAORfuc": [
      "PWR!Moves + Aerobic",
      "A moderate- to high-intensity class that combines PWR!Moves with aerobic exercise.",
      "33:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "4qAbME5b7y0": [
      "PWR!Moves Flow",
      "A flowing PWR!Moves session that focuses on posture and changes of position.",
      "20:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "jyOk-2DmVnU": [
      "Move to Improve",
      "Strength and balance exercises that progress from sitting to standing.",
      "37:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "eFhjqxZ5UkY": [
      "PWR Moves Class",
      "A movement class for all levels that focuses on range of motion, agility, and coordination.",
      "44:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "AG4prHkdCjY": [
      "Fitness Friday: PWR! Moves",
      "A PWR!Moves session to follow at home.",
      "24:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "zIFtb-R24Ec": [
      "Strong & Steady",
      "A class that focuses on stability and controlled movement.",
      "20:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "pgtGOgVIhqc": [
      "LSVT BIG Movements",
      "An introduction to LSVT BIG, a program that practices larger movements.",
      "24:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
  };

  int exerNum = 0;
  int weeklySpeechExerciseGoal = 4;
  int weeklyPhysicalExerciseGoal = 4;
  final List<Map<String, dynamic>> recoverySessions = <Map<String, dynamic>>[];

  static const String recoveryTypePhysical = 'physical';
  static const String recoveryTypeSpeech = 'speech';

  int get totalRecoverySessions => recoverySessions.length;

  int get weeklyPhysicalExerciseSessions => recoverySessionsForType(
    recoveryTypePhysical,
    from: _startOfWeek(DateTime.now()),
  );
  int get weeklySpeechExerciseSessions => recoverySessionsForType(
    recoveryTypeSpeech,
    from: _startOfWeek(DateTime.now()),
  );

  double get recoveryProgress {
    final totalGoal = weeklyPhysicalExerciseGoal + weeklySpeechExerciseGoal;
    if (totalGoal == 0) return 0;
    final completed =
        weeklyPhysicalExerciseSessions + weeklySpeechExerciseSessions;
    return (completed / totalGoal).clamp(0, 1).toDouble();
  }

  DateTime _startOfWeek(DateTime date) {
    final local = DateTime(date.year, date.month, date.day);
    return local.subtract(Duration(days: local.weekday - DateTime.monday));
  }

  DateTime? parseSessionDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  String? _normalizeRecoveryType(String? type) {
    final normalized = type?.trim().toLowerCase();
    if (normalized == recoveryTypeSpeech) return recoveryTypeSpeech;
    if (normalized == recoveryTypePhysical ||
        normalized == 'exercise' ||
        normalized == 'physical_exercise') {
      return recoveryTypePhysical;
    }
    return null;
  }

  Map<String, dynamic>? normalizedRecoverySession(Map entry) {
    final type = _normalizeRecoveryType(entry['type']?.toString());
    final rawVideoId = (entry['video_id'] ?? entry['videoId'] ?? '')
        .toString()
        .trim();
    // Motion coach sessions live in their own id namespace and must survive
    // cache reloads, mutation replays, and cloud restores; only YouTube-style
    // ids go through YouTube normalization.
    final videoId =
        rawVideoId.length > motionSessionIdPrefix.length &&
            rawVideoId.startsWith(motionSessionIdPrefix)
        ? rawVideoId
        : normalizeYouTubeVideoId(rawVideoId);
    final completedAt =
        parseSessionDate(entry['completed_at']) ?? DateTime.now();

    if (type == null || videoId == null) return null;

    return <String, dynamic>{
      'id': (entry['id']?.toString().trim().isNotEmpty == true)
          ? entry['id'].toString()
          : _uuid.v4(),
      'type': type,
      'video_id': videoId,
      'title':
          entry['title']?.toString() ??
          (type == recoveryTypeSpeech
              ? speeches[videoId]?.first
              : exercises[videoId]?.first) ??
          '',
      // The account reads a time without a zone as UTC.
      'completed_at': completedAt.toUtc().toIso8601String(),
    };
  }

  void addLegacyRecoverySession(String type, String videoId) {
    final normalized = normalizeYouTubeVideoId(videoId);
    if (normalized == null) return;
    final title = type == recoveryTypeSpeech
        ? speeches[normalized]?.first ?? 'Speech session'
        : exercises[normalized]?.first ?? 'Movement session';
    recoverySessions.add(<String, dynamic>{
      'id': _uuid.v4(),
      'type': type,
      'video_id': normalized,
      'title': title,
      'completed_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Identifier prefix for camera-coached motion sessions stored in the
  /// shared recovery log. They are not YouTube videos, so their ids live in
  /// a distinct namespace while still counting as physical sessions for the
  /// weekly plan, history, and cloud sync (the backend accepts any text id).
  static const String motionSessionIdPrefix = 'motion:';

  int recoverySessionsForType(String type, {DateTime? from, DateTime? to}) {
    final normalizedType = _normalizeRecoveryType(type);
    if (normalizedType == null) return 0;
    return recoverySessions.where((session) {
      if (session['type'] != normalizedType) return false;
      final completedAt = parseSessionDate(session['completed_at']);
      if (completedAt == null) return false;
      if (from != null && completedAt.isBefore(from)) return false;
      if (to != null && !completedAt.isBefore(to)) return false;
      return true;
    }).length;
  }

  int recoverySessionCountForVideo(String type, String videoId) {
    final normalizedType = _normalizeRecoveryType(type);
    final normalizedVideoId = normalizeYouTubeVideoId(videoId);
    if (normalizedType == null || normalizedVideoId == null) return 0;
    return recoverySessions.where((session) {
      return session['type'] == normalizedType &&
          session['video_id'] == normalizedVideoId;
    }).length;
  }

  int exerciseSessionCountForVideo(String videoId) {
    return recoverySessionCountForVideo(recoveryTypePhysical, videoId);
  }

  int speechSessionCountForVideo(String videoId) {
    return recoverySessionCountForVideo(recoveryTypeSpeech, videoId);
  }

  List<String> recommendedPhysicalExerciseIds({int limit = 2}) {
    final ids = exercises.keys.toList();
    ids.sort((a, b) {
      final countCompare = exerciseSessionCountForVideo(
        a,
      ).compareTo(exerciseSessionCountForVideo(b));
      if (countCompare != 0) return countCompare;
      return exercises[a]!.first.compareTo(exercises[b]!.first);
    });
    return ids.take(limit).toList();
  }

  List<String> recommendedSpeechExerciseIds({int limit = 1}) {
    final ids = speeches.keys.toList();
    ids.sort((a, b) {
      final countCompare = speechSessionCountForVideo(
        a,
      ).compareTo(speechSessionCountForVideo(b));
      if (countCompare != 0) return countCompare;
      return speeches[a]!.first.compareTo(speeches[b]!.first);
    });
    return ids.take(limit).toList();
  }

  static final RegExp _youtubeIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

  String? normalizeYouTubeVideoId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    // Already a video ID
    if (_youtubeIdPattern.hasMatch(trimmed)) {
      return trimmed;
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final host = uri.host.toLowerCase();
    String? candidate;

    if (host.contains('youtu.be')) {
      final path = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
      candidate = path.trim();
    } else if (host.contains('youtube.com') ||
        host.contains('youtube-nocookie.com')) {
      candidate = uri.queryParameters['v']?.trim();
      if (candidate == null || candidate.isEmpty) {
        final segments = uri.pathSegments;
        if (segments.isNotEmpty) {
          if (segments.first == 'embed' && segments.length > 1) {
            candidate = segments[1].trim();
          } else if (segments.first == 'shorts' && segments.length > 1) {
            candidate = segments[1].trim();
          }
        }
      }
    }

    if (candidate == null || !_youtubeIdPattern.hasMatch(candidate)) {
      return null;
    }
    return candidate;
  }

  /// Forgets the sessions and puts the goals back to their defaults.
  void clear() {
    recoverySessions.clear();
    exerNum = 0;
    weeklySpeechExerciseGoal = 4;
    weeklyPhysicalExerciseGoal = 4;
  }
}
