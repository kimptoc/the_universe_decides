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
  var lines = _withoutBullets(text.split(_lineBreak));
  if (lines.length > 1 && lines.every(_number.hasMatch)) {
    // A checkbox may follow the number, as in "1. [ ] Milk".
    lines = _withoutBullets(
      lines.map((line) => line.replaceFirst(_number, '')),
    );
  }
  return lines.length == 1 ? _withoutBullets(lines.single.split(',')) : lines;
}

final _lineBreak = RegExp(r'\r\n|\r|\n');
final _heading = RegExp(r'^#+');
final _titleEnd = RegExp(r'[?:？：]$');

/// Separates a title on the first line of [text] from the options below it.
///
/// The first line is a title when it alone starts with "#" or ends with "?"
/// or ":", or when every line below has a bullet or number and it has none.
/// Otherwise it is an option like the rest, and the title is null.
({String? title, String options}) splitListTitle(String text) {
  final lines = _nonBlank(text.split(_lineBreak));
  final none = (title: null, options: text);
  if (lines.length < 2 || _isMarked(lines.first)) return none;
  final first = lines.first;
  final rest = lines.sublist(1);

  // Several lines that look alike are a list of questions or tags.
  bool standsOut(RegExp look) =>
      look.hasMatch(first) && !rest.any(look.hasMatch);
  if (!standsOut(_heading) &&
      !standsOut(_titleEnd) &&
      !(rest.length > 1 && rest.every(_isMarked))) {
    return none;
  }
  final title = first
      .replaceFirst(_heading, '')
      .replaceFirst(RegExp(r'[:：]$'), '')
      .trim();
  return title.isEmpty ? none : (title: title, options: rest.join('\n'));
}

bool _isMarked(String line) =>
    _number.hasMatch(line) || _bullet.matchAsPrefix(line)!.end > 0;

/// One option per line, the format [parseListText] reads back.
String formatListText(Iterable<String> options) => options.join('\n');

List<String> _withoutBullets(Iterable<String> values) =>
    _nonBlank(values.map((value) => value.trim().replaceFirst(_bullet, '')));

List<String> _nonBlank(Iterable<String> values) => [
  for (final value in values)
    if (value.trim().isNotEmpty) value.trim(),
];
