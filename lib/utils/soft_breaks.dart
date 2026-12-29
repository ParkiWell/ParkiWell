/// [text] with places where a long word may wrap: after a hyphen, and before
/// the @ sign and the dots of an address.
///
/// Without them large text breaks an alias, a phone number, or an email at an
/// arbitrary character. Give the original text to a screen reader.
String withSoftBreaks(String text) => text
    .replaceAll('-', '-\u200B')
    .replaceAllMapped(RegExp(r'[@.](?=\S)'), (match) => '\u200B${match[0]}');
