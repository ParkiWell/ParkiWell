import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'legal_document.dart';

export 'legal_document.dart' show LegalDocumentType;

/// Opens [type] above the current page or sheet, at the heading [section] when
/// there is one.
Future<void> openLegalDocument(
  BuildContext context,
  LegalDocumentType type, {
  String? section,
}) {
  HapticUtils.selectionClick();
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LegalDocumentScreen(type: type, section: section),
    ),
  );
}

/// One legal document as a page to read: large headings and body text on
/// the canvas, in a column narrow enough to follow from line to line.
class LegalDocumentScreen extends StatefulWidget {
  final LegalDocumentType type;

  /// The heading to start at, without its number.
  final String? section;

  const LegalDocumentScreen({super.key, required this.type, this.section});

  @override
  State<LegalDocumentScreen> createState() => _LegalDocumentScreenState();
}

class _LegalDocumentScreenState extends State<LegalDocumentScreen> {
  /// Holds about 70 characters of body text to a line.
  static const double _measure = 580;

  late final Future<List<LegalBlock>> _blocks = loadLegalDocument(widget.type);
  final GlobalKey _sectionKey = GlobalKey();

  bool _isSection(LegalBlock block) =>
      block.kind == LegalBlockKind.heading &&
      block.text.replaceFirst(RegExp(r'^\d+\. '), '') == widget.section;

  @override
  void initState() {
    super.initState();
    if (widget.section == null) return;
    // The section has a place once the frame with the loaded text is laid out.
    _blocks.then(
      (_) => WidgetsBinding.instance.addPostFrameCallback((_) {
        final heading = _sectionKey.currentContext;
        if (heading != null) Scrollable.ensureVisible(heading);
      }),
    );
  }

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
    hasPageTitle: true,
    body: ContentColumn(
      maxWidth: _measure + AppSpace.gutter * 2,
      child: FutureBuilder(
        future: _blocks,
        builder: (context, snapshot) {
          final blocks = snapshot.data;
          if (blocks == null) return const SizedBox.shrink();
          Widget item(BuildContext context, int index) => index == 0
              ? PageTitle(widget.type.title)
              : _Block(
                  key: _isSection(blocks[index - 1]) ? _sectionKey : null,
                  block: blocks[index - 1],
                  onOpen: _open,
                );
          final count = blocks.length + 1;
          return widget.section == null
              ? PageScroll.builder(itemCount: count, itemBuilder: item)
              // A list that is built on demand does not know where a later
              // section is.
              : PageScroll(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < count; i++) item(context, i),
                    ],
                  ),
                );
        },
      ),
    ),
  );
}

class _Block extends StatelessWidget {
  final LegalBlock block;
  final void Function(LegalLink link) onOpen;

  const _Block({super.key, required this.block, required this.onOpen});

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
