import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import 'legal_documents.dart';

export 'legal_documents.dart' show LegalDocumentType;

/// One legal document as a page to read: large headings and body text on
/// the canvas, in a column narrow enough to follow from line to line.
class LegalDocumentScreen extends StatelessWidget {
  final LegalDocumentType type;

  const LegalDocumentScreen({super.key, required this.type});

  /// Holds about 70 characters of body text to a line.
  static const double _measure = 580;

  @override
  Widget build(BuildContext context) {
    final document = LegalDocument.of(type);
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;

    return AppPage(
      title: document.title,
      body: ContentColumn(
        maxWidth: _measure + AppSpace.gutter * 2,
        // The Builder is below AppPage, where the MediaQuery padding
        // includes the floating top bar.
        child: Builder(
          builder: (context) => ListView.builder(
            padding: pagePadding(context),
            itemCount: document.sections.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Text(
                  'In effect since ${document.effectiveDate}',
                  style: textTheme.bodyMedium,
                );
              }
              final section = document.sections[index - 1];
              return Padding(
                padding: const EdgeInsets.only(top: 34),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(section.title, style: textTheme.titleLarge),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      section.body,
                      style: textTheme.bodyLarge?.copyWith(
                        height: 1.55,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
