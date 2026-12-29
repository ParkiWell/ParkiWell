import 'package:flutter/material.dart';

import '../services/cloud_backend_service.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';

/// Optional cloud-generated narrative, layered strictly on top of the
/// deterministic feedback above it. Requested lazily, cached server-side,
/// and absent on any failure, so an offline session misses nothing it
/// needs.
class MotionAiSummaryCard extends StatefulWidget {
  const MotionAiSummaryCard({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<MotionAiSummaryCard> createState() => _MotionAiSummaryCardState();
}

class _MotionAiSummaryCardState extends State<MotionAiSummaryCard> {
  late final Future<String?> _summary;

  @override
  void initState() {
    super.initState();
    _summary = _fetchWithRetry();
  }

  /// The session row reaches the backend through the async sync journal, so
  /// the very first request usually races it. A few spaced retries cover
  /// the normal sync latency; after that the card simply stays hidden.
  Future<String?> _fetchWithRetry() async {
    final CloudBackendService cloud = CloudBackendService();
    for (int attempt = 0; attempt < 3; attempt += 1) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(seconds: 3 * attempt));
        if (!mounted) return null;
      }
      final String? summary = await cloud.getMotionSessionSummary(
        widget.sessionId,
      );
      if (summary != null && summary.isNotEmpty) return summary;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FutureBuilder<String?>(
      future: _summary,
      builder: (BuildContext context, AsyncSnapshot<String?> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final String? summary = snapshot.data;
        if (summary == null || summary.isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.section),
          child: GlassSurface(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('AI summary', style: text.titleMedium),
                const SizedBox(height: 12),
                Text(summary, style: text.bodyLarge),
                const SizedBox(height: 12),
                Text(
                  'Written by an AI service from the measurements above. Not '
                  'medical advice.',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
