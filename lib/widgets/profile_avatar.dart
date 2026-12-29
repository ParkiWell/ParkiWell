import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/app_logger.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/profile_image_store.dart';

/// True when the person chose a photo of their own.
bool hasProfilePhoto(String image) =>
    image.isNotEmpty && !image.contains('711128');

/// The person's photo in a circle, or their initials without one.
///
/// The avatar decorates a name or a labeled control beside it, so it is
/// silent to a screen reader.
class ProfileAvatar extends StatelessWidget {
  final String image;
  final String? name;
  final double size;

  const ProfileAvatar({
    super.key,
    required this.image,
    required this.name,
    this.size = 72,
  });

  String get _initials => (name ?? '')
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .take(2)
      .map((part) => part.characters.first.toUpperCase())
      .join();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final initials = _initials;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: context.isDarkMode
              ? [const Color(0xFF24407C), const Color(0xFF17264A)]
              : [const Color(0xFFDCE8FF), const Color(0xFFBCD2FF)],
        ),
      ),
      child: Center(
        child: initials.isEmpty
            ? Icon(
                AppIcons.profileFill,
                size: size * 0.46,
                color: colors.navSelected,
              )
            : Text(
                initials,
                // The circle has a fixed size, so the initials keep one
                // size too.
                textScaler: TextScaler.noScaling,
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  fontSize: size * 0.36,
                  color: colors.navSelected,
                ),
              ),
      ),
    );

    // Decode at display size, not photo size.
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final Widget picture;
    if (!hasProfilePhoto(image)) {
      picture = placeholder;
    } else if (image.startsWith('images/')) {
      picture = Image.asset(
        image,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      );
    } else {
      picture = Image.file(
        File(image),
        cacheWidth: pixels,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      );
    }

    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipOval(child: picture),
      ),
    );
  }
}

/// The outcome of a photo change. A person who closes the picker sees no
/// message, so it is separate from a failure.
enum PhotoChange { saved, cancelled, failed }

/// Lets the person pick a photo and saves it as their profile photo.
Future<PhotoChange> pickProfilePhoto() async {
  try {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null) return PhotoChange.cancelled;
    final previous = Singleton().image;
    final stored = await _storeUnderNewName(picked);
    if (!await Singleton().updateUser(profileImage: stored)) {
      await _deleteStoredPhoto(stored);
      return PhotoChange.failed;
    }
    await _deleteStoredPhoto(previous);
    return PhotoChange.saved;
  } catch (error, stackTrace) {
    AppLogger().warning('Unable to change profile photo', error, stackTrace);
    return PhotoChange.failed;
  }
}

/// Goes back to the initials.
Future<bool> removeProfilePhoto() async {
  final previous = Singleton().image;
  if (!await Singleton().updateUser(profileImage: '')) return false;
  await _deleteStoredPhoto(previous);
  return true;
}

/// Stores [picked] under a name no earlier photo had. Flutter caches
/// decoded files by path, so a new photo under the old path would keep
/// showing the old picture.
Future<String> _storeUnderNewName(XFile picked) async {
  final path = await persistPickedImage(picked);
  final folder = File(path).parent.path;
  final extension = path.split('.').last;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final renamed = await File(path).rename('$folder/photo-$stamp.$extension');
  return renamed.path;
}

/// Deletes [path] when it is a photo this app stored.
Future<void> _deleteStoredPhoto(String path) async {
  if (!path.contains('/avatars/')) return;
  try {
    final file = File(path);
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // Sign-out and deletion remove the whole folder later.
  }
}
