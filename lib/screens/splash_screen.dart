import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/logo_3d.dart';
import '../widgets/reveal.dart';

/// Shown while saved records load.
///
/// Loading usually takes a few frames, so the mark waits briefly before it
/// appears and a normal launch goes straight to the first screen. The
/// message appears only when loading takes noticeably long.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      body: AmbientCanvas(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Reveal(
                delay: Duration(milliseconds: 160),
                rise: 8,
                child: Logo3D(size: 190),
              ),
              const SizedBox(height: 12),
              Reveal(
                delay: const Duration(milliseconds: 1500),
                rise: 8,
                child: Text(
                  'Loading your records',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
