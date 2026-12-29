import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../services/app_logger.dart';

/// The compiled fragment shaders behind the glass, the silk, and the 3D mark.
///
/// [load] runs once before the first frame. A surface whose shader is
/// missing draws its plain fallback, so a load failure never blocks the
/// app.
class AppShaders {
  AppShaders._();

  static ui.FragmentProgram? _glass;
  static ui.FragmentProgram? _silk;
  static ui.FragmentProgram? _logo;
  static ui.Image? _logoField;

  /// Null when the renderer cannot run a shader over the backdrop.
  static ui.FragmentProgram? get glass =>
      ui.ImageFilter.isShaderFilterSupported ? _glass : null;

  static ui.FragmentProgram? get silk => _silk;

  static ui.FragmentProgram? get logo => _logo;

  /// The distance map of the mark that [logo] reads.
  static ui.Image? get logoField => _logoField;

  static Future<void> load() async {
    Future<ui.FragmentProgram?> program(String asset) async {
      try {
        return await ui.FragmentProgram.fromAsset(asset);
      } catch (error, stackTrace) {
        AppLogger().warning('Shader $asset is unavailable', error, stackTrace);
        return null;
      }
    }

    Future<ui.Image?> image(String asset) async {
      try {
        final data = await rootBundle.load(asset);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        return (await codec.getNextFrame()).image;
      } catch (error, stackTrace) {
        AppLogger().warning('Image $asset is unavailable', error, stackTrace);
        return null;
      }
    }

    final (glass, silk, logo, logoField) = await (
      program('shaders/liquid_glass.frag'),
      program('shaders/silk.frag'),
      program('shaders/logo3d.frag'),
      image('images/logo_field.png'),
    ).wait;
    _glass = glass;
    _silk = silk;
    _logo = logo;
    _logoField = logoField;
  }
}
