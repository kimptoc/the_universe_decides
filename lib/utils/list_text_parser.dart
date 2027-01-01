/// Turns free text, typed or pasted, into list options and back.
library;

final _bullet = RegExp(r'^(?:[-*•‣◦–](?:\s+|$))?(?:\[[ xX]?\](?:\s+|$))?');
final _number = RegExp(r'^\d{1,3}[.)](?:\s+|$)');

/// Splits [text] into trimmed, non-blank options.
///
/// Text with line breaks holds one option per line, so a comma inside a line
/// stays part of its option. Text on a single line is split on commas.
/// Bullets and checkboxes are dropped, and so is numbering when every one of
/// several lines has it, as in a list copied from a notes app.
List<String> parseListText(String text) {
  var lines = _nonBlank(text.split(RegExp(r'\r\n|\r|\n')));
  if (lines.length > 1 && lines.every(_number.hasMatch)) {
    lines = [for (final line in lines) line.replaceFirst(_number, '')];
  }
  lines = _nonBlank(lines.map((line) => line.replaceFirst(_bullet, '')));
  return lines.length == 1 ? _nonBlank(lines.single.split(',')) : lines;
}

/// One option per line, the format [parseListText] reads back.
String formatListText(Iterable<String> options) => options.join('\n');

List<String> _nonBlank(Iterable<String> values) => [
  for (final value in values)
    if (value.trim().isNotEmpty) value.trim(),
];
