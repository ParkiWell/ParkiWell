import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/app_page.dart';

/// Announces the games that are planned. None can be played yet, so the page
/// shows text only and nothing that looks like a button.
class GamesScreen extends StatelessWidget {
  const GamesScreen({super.key});

  static const List<(String, String)> _planned = [
    ('Memory match', 'Find the matching pairs of cards.'),
    ('Number puzzles', 'Work through short number problems.'),
    ('Pattern recognition', 'Spot what comes next in a sequence.'),
  ];

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Games',
      // AppPage reports the extent of its bar through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) {
          final textTheme = Theme.of(context).textTheme;
          return ListView(
            padding: pagePadding(context),
            children: [
              Semantics(
                header: true,
                child: Text('Coming soon', style: textTheme.headlineLarge),
              ),
              for (final (title, description) in _planned)
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: textTheme.bodyLarge?.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
