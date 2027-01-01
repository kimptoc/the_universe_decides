/// Turns free text, typed or pasted, into list options and back.
library;

final _bullet = RegExp(r'^(?:[-*•‣◦–]\s+)?(?:\[[ xX]?\]\s+)?');
final _number = RegExp(r'^\d{1,3}[.)]\s+');

/// Splits [text] into trimmed, non-blank options.
///
/// Text with line breaks holds one option per line, so a comma inside a line
/// stays part of its option. Text on a single line is split on commas.
/// Bullets and checkboxes are dropped from multi-line text, and numbering is
/// dropped when every line has it, as in a list copied from a notes app.
List<String> parseListText(String text) {
  final lines = _nonBlank(text.split(RegExp(r'\r\n|\r|\n')));
  if (lines.length < 2) return _nonBlank(text.split(','));

  final options = _nonBlank(
    lines.map((line) => line.replaceFirst(_bullet, '')),
  );
  return options.every(_number.hasMatch)
      ? _nonBlank(options.map((option) => option.replaceFirst(_number, '')))
      : options;
}

/// One option per line, the format [parseListText] reads back.
String formatListText(Iterable<String> options) => options.join('\n');

List<String> _nonBlank(Iterable<String> values) => [
  for (final value in values)
    if (value.trim().isNotEmpty) value.trim(),
];
