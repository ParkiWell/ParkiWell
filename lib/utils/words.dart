/// Small pieces of a sentence that several screens build.
library;

/// Joins items the way a sentence does: "a and b", or "a, b, and c".
String joinWords(List<String> items) => switch (items) {
  [] => '',
  [final only] => only,
  [final first, final second] => '$first and $second',
  [...final rest, final last] => '${rest.join(', ')}, and $last',
};

/// "1 change" or "3 changes".
String counted(int count, String singular, [String? plural]) =>
    '$count ${count == 1 ? singular : plural ?? '${singular}s'}';

/// Capitalizes the first letter of a phrase that starts a sentence.
String sentence(String phrase) =>
    phrase.isEmpty ? phrase : phrase[0].toUpperCase() + phrase.substring(1);
