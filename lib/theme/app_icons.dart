import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;

/// The icon set. Every screen takes its icons from here, so one family and
/// one stroke weight runs through the app.
///
/// Outlined glyphs mark navigation and actions. Filled glyphs mark the
/// selected tab, a completed state, or a category.
class AppIcons {
  AppIcons._();

  // Tabs.
  static const home = CupertinoIcons.house;
  static const homeFill = CupertinoIcons.house_fill;
  static const health = CupertinoIcons.heart_circle;
  static const healthFill = CupertinoIcons.heart_circle_fill;
  static const practice = CupertinoIcons.play_circle;
  static const practiceFill = CupertinoIcons.play_circle_fill;
  static const like = CupertinoIcons.heart;
  static const likeFill = CupertinoIcons.heart_fill;
  static const community = CupertinoIcons.bubble_left_bubble_right;
  static const communityFill = CupertinoIcons.bubble_left_bubble_right_fill;
  static const profile = CupertinoIcons.person;
  static const profileFill = CupertinoIcons.person_fill;

  // Navigation and common actions.
  static const back = CupertinoIcons.chevron_back;
  static const forward = CupertinoIcons.chevron_forward;
  static const down = CupertinoIcons.chevron_down;
  static const up = CupertinoIcons.chevron_up;
  static const close = CupertinoIcons.xmark;
  static const hideKeyboard = CupertinoIcons.keyboard_chevron_compact_down;
  static const add = CupertinoIcons.plus;
  static const remove = CupertinoIcons.minus;
  static const check = CupertinoIcons.checkmark;
  static const checkCircle = CupertinoIcons.checkmark_circle_fill;
  static const circle = CupertinoIcons.circle;
  static const box = CupertinoIcons.square;
  static const boxChecked = CupertinoIcons.checkmark_square_fill;
  static const edit = CupertinoIcons.pencil;
  static const delete = CupertinoIcons.trash;
  static const settings = CupertinoIcons.gear;
  static const adjust = CupertinoIcons.slider_horizontal_3;
  static const more = CupertinoIcons.ellipsis;
  static const search = CupertinoIcons.search;
  static const share = CupertinoIcons.share;
  static const external = CupertinoIcons.arrow_up_right;
  static const refresh = CupertinoIcons.arrow_clockwise;
  static const play = CupertinoIcons.play_fill;
  static const pause = CupertinoIcons.pause_fill;
  static const stop = CupertinoIcons.stop_fill;

  // Categories.
  static const medication = Icons.medication_outlined;
  static const symptom = CupertinoIcons.waveform_path_ecg;
  static const movement = Icons.accessibility_new_rounded;
  static const speech = CupertinoIcons.waveform;
  static const motionCoach = CupertinoIcons.camera_viewfinder;
  static const routine = CupertinoIcons.list_bullet;
  static const topic = CupertinoIcons.tag;
  static const seated = Icons.chair_alt_outlined;
  static const standing = Icons.accessibility_new_rounded;
  static const support = Icons.back_hand_outlined;
  static const raiseHand = CupertinoIcons.hand_raised;
  static const weights = Icons.fitness_center_rounded;
  static const comfort = CupertinoIcons.smiley;
  static const inView = CupertinoIcons.viewfinder;
  static const range = CupertinoIcons.arrow_up_down;
  static const sides = CupertinoIcons.arrow_right_arrow_left;
  static const pace = CupertinoIcons.speedometer;
  static const language = CupertinoIcons.globe;
  static const checkMark = CupertinoIcons.checkmark_circle;
  static const repetitions = Icons.repeat_rounded;
  static const walk = Icons.directions_walk_rounded;
  static const trend = CupertinoIcons.chart_bar_alt_fill;
  static const calendar = CupertinoIcons.calendar;
  static const clock = CupertinoIcons.clock;
  static const history = CupertinoIcons.time;

  // Media.
  static const camera = CupertinoIcons.camera;
  static const video = CupertinoIcons.videocam;
  static const videoOff = Icons.videocam_off_outlined;
  static const photoLibrary = CupertinoIcons.photo_on_rectangle;
  static const sound = CupertinoIcons.speaker_2;
  static const soundOff = CupertinoIcons.speaker_slash;

  // Account and status.
  static const lock = CupertinoIcons.lock;
  static const phone = CupertinoIcons.device_phone_portrait;
  static const cloud = CupertinoIcons.cloud;
  static const cloudOff = CupertinoIcons.cloud_bolt;
  static const mail = CupertinoIcons.envelope;
  static const bell = CupertinoIcons.bell;
  static const moon = CupertinoIcons.moon;
  static const document = CupertinoIcons.doc_text;
  static const privacy = CupertinoIcons.hand_raised;
  static const info = CupertinoIcons.info_circle;
  static const help = CupertinoIcons.question_circle;
  static const warning = CupertinoIcons.exclamationmark_circle;
  static const tour = CupertinoIcons.map;
  static const signOut = CupertinoIcons.square_arrow_right;
  static const show = CupertinoIcons.eye;
  static const hide = CupertinoIcons.eye_slash;
  static const call = CupertinoIcons.phone;
  static const book = CupertinoIcons.book;
}
