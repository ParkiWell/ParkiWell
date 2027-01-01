import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The address for privacy requests, reports, and questions.
///
/// The documents in `legal/`, the password reset email in
/// `supabase/email_templates/`, and the website repeat this address. Update
/// them together, and never publish a personal address.
const String legalContactEmail = 'support@parkiwell.com';

/// The control in Profile, under "Backup and data", that withdraws the consent to
/// store health data in an account. The consent form and the Privacy Policy tell
/// people to choose it by this name.
const String withdrawHealthConsentLabel = 'Delete account and keep records';

/// The legal documents of ParkiWell.
///
/// The app shows the Markdown files in `legal/` from its assets. The website
/// keeps its own copy, which must be updated together with these files.
enum LegalDocumentType {
  termsOfService('Terms of Service', 'TERMS_OF_SERVICE.md'),
  privacyPolicy('Privacy Policy', 'PRIVACY_POLICY.md'),
  washingtonHealthData(
    'Washington Consumer Health Data Privacy Policy',
    'WASHINGTON_HEALTH_DATA_POLICY.md',
  ),
  nevadaHealthData(
    'Nevada Consumer Health Data Privacy Policy',
    'NEVADA_HEALTH_DATA_POLICY.md',
  );

  const LegalDocumentType(this.title, this._file);

  final String title;
  final String _file;

  String get asset => 'legal/$_file';
}

enum LegalBlockKind { heading, paragraph, item }

/// A link in a document. It opens a web page, or another document when
/// [document] is set.
typedef LegalLink = ({
  String label,
  String target,
  LegalDocumentType? document,
});

/// Text with the parts between `**` marked as bold.
typedef LegalSpan = ({String text, bool isBold});

/// One heading, paragraph, or list item.
class LegalBlock {
  const LegalBlock(this.kind, this.spans, this.links);

  final LegalBlockKind kind;
  final List<LegalSpan> spans;

  /// The links of the block. The page shows each one as a button of its own,
  /// because a word in a sentence is a small target.
  final List<LegalLink> links;

  String get text => spans.map((span) => span.text).join();
}

/// Reads the small part of Markdown that the documents use: `#` headings,
/// paragraphs of one line, `- ` items, `**bold**`, and links.
List<LegalBlock> parseLegalDocument(String markdown) => [
  for (final line in markdown.split('\n'))
    if (line.trim().isNotEmpty && !line.startsWith('# '))
      if (line.startsWith('## '))
        _block(LegalBlockKind.heading, line.substring(3))
      else if (line.startsWith('- '))
        _block(LegalBlockKind.item, line.substring(2))
      else
        _block(LegalBlockKind.paragraph, line),
];

final RegExp _link = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');

LegalBlock _block(LegalBlockKind kind, String source) {
  final links = <LegalLink>[];
  final plain = source.replaceAllMapped(_link, (match) {
    final target = match[2]!;
    LegalDocumentType? document;
    for (final type in LegalDocumentType.values) {
      if (type._file == target) document = type;
    }
    links.add((label: match[1]!, target: target, document: document));
    return match[1]!;
  });
  final parts = plain.split('**');
  return LegalBlock(kind, [
    for (var i = 0; i < parts.length; i += 1)
      if (parts[i].isNotEmpty) (text: parts[i], isBold: i.isOdd),
  ], links);
}

Future<List<LegalBlock>> loadLegalDocument(
  LegalDocumentType type, {
  AssetBundle? bundle,
}) async =>
    parseLegalDocument(await (bundle ?? rootBundle).loadString(type.asset));
