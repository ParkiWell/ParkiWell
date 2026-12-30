import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'legal_document.dart';

export 'legal_document.dart' show LegalDocumentType;

/// Opens [type] above the current page or sheet.
Future<void> openLegalDocument(BuildContext context, LegalDocumentType type) {
  HapticUtils.selectionClick();
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => LegalDocumentScreen(type: type)),
  );
}

/// One legal document as a page to read: large headings and body text on
/// the canvas, in a column narrow enough to follow from line to line.
class LegalDocumentScreen extends StatefulWidget {
  final LegalDocumentType type;

  const LegalDocumentScreen({super.key, required this.type});

  @override
  State<LegalDocumentScreen> createState() => _LegalDocumentScreenState();
}

class _LegalDocumentScreenState extends State<LegalDocumentScreen> {
  /// Holds about 70 characters of body text to a line.
  static const double _measure = 580;

  late final Future<List<LegalBlock>> _blocks = loadLegalDocument(widget.type);

  Future<void> _open(LegalLink link) async {
    if (link.document case final document?) {
      return openLegalDocument(context, document);
    }
    final opened = await launchUrl(
      Uri.parse(link.target),
      mode: LaunchMode.externalApplication,
    ).catchError((Object _) => false);
    if (!opened && mounted) {
      showAppMessage(context, "Couldn't open the page. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
    // The bar has room for a short name. The full title leads the page.
    title: switch (widget.type) {
      LegalDocumentType.washingtonHealthData => 'Washington health data',
      LegalDocumentType.nevadaHealthData => 'Nevada health data',
      _ => widget.type.title,
    },
    body: ContentColumn(
      maxWidth: _measure + AppSpace.gutter * 2,
      child: FutureBuilder(
        future: _blocks,
        builder: (context, snapshot) {
          final blocks = snapshot.data;
          if (blocks == null) return const SizedBox.shrink();
          return ListView.builder(
            padding: pagePadding(context),
            itemCount: blocks.length + 1,
            itemBuilder: (context, index) => index == 0
                ? Semantics(
                    header: true,
                    child: Text(
                      widget.type.title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  )
                : _Block(block: blocks[index - 1], onOpen: _open),
          );
        },
      ),
    ),
  );
}

class _Block extends StatelessWidget {
  final LegalBlock block;
  final void Function(LegalLink link) onOpen;

  const _Block({required this.block, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    if (block.kind == LegalBlockKind.heading) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.section),
        child: Semantics(
          header: true,
          child: Text(block.text, style: textTheme.titleLarge),
        ),
      );
    }

    final body = Text.rich(
      TextSpan(
        children: [
          for (final span in block.spans)
            TextSpan(
              text: span.text,
              style: span.isBold
                  ? TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    )
                  : null,
            ),
        ],
      ),
      style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.heading),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (block.kind == LegalBlockKind.item)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(child: Text('•', style: textTheme.bodyLarge)),
                const SizedBox(width: AppSpace.s3),
                Expanded(child: body),
              ],
            )
          else
            body,
          for (final link in block.links)
            TextActionButton(text: link.label, onPressed: () => onOpen(link)),
        ],
      ),
    );
  }
}
