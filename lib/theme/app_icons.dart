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
  static const close = CupertinoIcons.xmark;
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
  static const trend = CupertinoIcons.chart_bar_alt_fill;
  static const calendar = CupertinoIcons.calendar;
  static const clock = CupertinoIcons.clock;
  static const history = CupertinoIcons.time;

  // Media.
  static const camera = CupertinoIcons.camera;
  static const video = CupertinoIcons.videocam;
  static const photoLibrary = CupertinoIcons.photo_on_rectangle;
  static const sound = CupertinoIcons.speaker_2;
  static const soundOff = CupertinoIcons.speaker_slash;

  // Account and status.
  static const lock = CupertinoIcons.lock;
  static const phone = CupertinoIcons.device_phone_portrait;
  static const cloud = CupertinoIcons.cloud;
  static const cloudDone = CupertinoIcons.checkmark_shield;
  static const cloudOff = CupertinoIcons.cloud_bolt;
  static const mail = CupertinoIcons.envelope;
  static const bell = CupertinoIcons.bell;
  static const sun = CupertinoIcons.sun_max;
  static const moon = CupertinoIcons.moon;
  static const automatic = CupertinoIcons.circle_lefthalf_fill;
  static const document = CupertinoIcons.doc_text;
  static const privacy = CupertinoIcons.hand_raised;
  static const info = CupertinoIcons.info_circle;
  static const warning = CupertinoIcons.exclamationmark_circle;
  static const tour = CupertinoIcons.map;
  static const signOut = CupertinoIcons.square_arrow_right;
  static const exportData = CupertinoIcons.arrow_up_doc;
  static const importData = CupertinoIcons.arrow_down_doc;
  static const show = CupertinoIcons.eye;
  static const hide = CupertinoIcons.eye_slash;
  static const call = CupertinoIcons.phone;
  static const book = CupertinoIcons.book;
}
