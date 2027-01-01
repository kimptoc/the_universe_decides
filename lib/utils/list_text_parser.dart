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
  var lines = _withoutBullets(_lines(text));
  if (lines.length > 1 && lines.every(_number.hasMatch)) {
    // A checkbox may follow the number, as in "1. [ ] Milk".
    lines = _withoutBullets(
      lines.map((line) => line.replaceFirst(_number, '')),
    );
  }
  return lines.length == 1 ? _withoutBullets(lines.single.split(',')) : lines;
}

final _lineBreak = RegExp(r'\r\n|\r|\n');
final _heading = RegExp(r'^#+(?:\s+|$)');
final _titleEnd = RegExp(r'[?:？：]$');

/// A title and the text of the options below it.
typedef TitledList = ({String title, String options});

/// Splits [text] into lists, each starting at a line that is its title.
///
/// The first line decides what titles look like: they start with "# ", end with
/// "?" or ":", or are the only lines without a bullet or number. Empty when the
/// text has no titles, so all of it is options. That includes lines that look
/// like titles but have no options below them, as in a list of questions.
List<TitledList> splitTitledLists(String text) {
  final lines = _lines(text);
  if (lines.isEmpty || _isMarked(lines.first)) return const [];
  return _split(lines, _heading.hasMatch, minOptions: 1) ??
      _split(
        lines,
        (line) => _titleEnd.hasMatch(line) && !_isMarked(line),
        minOptions: 2,
      ) ??
      _split(lines, (line) => !_isMarked(line), minOptions: 2) ??
      const [];
}

/// Null unless the lines matching [isTitle] divide [lines] into lists
/// with at least [minOptions] each.
List<TitledList>? _split(
  List<String> lines,
  bool Function(String line) isTitle, {
  required int minOptions,
}) {
  if (!isTitle(lines.first)) return null;
  final starts = [
    for (final (index, line) in lines.indexed)
      if (isTitle(line)) index,
  ];
  final lists = <TitledList>[];
  for (final (i, start) in starts.indexed) {
    final end = i + 1 < starts.length ? starts[i + 1] : lines.length;
    // A colon only marks a title that has no "#", so there it is kept.
    final title = lines[start]
        .replaceFirst(
          _heading.hasMatch(lines[start]) ? _heading : RegExp(r'[:：]$'),
          '',
        )
        .trim();
    final options = lines.sublist(start + 1, end).join('\n');
    if (title.isEmpty || parseListText(options).length < minOptions) {
      return null;
    }
    lists.add((title: title, options: options));
  }
  return lists;
}

bool _isMarked(String line) =>
    _number.hasMatch(line) || _bullet.matchAsPrefix(line)!.end > 0;

/// One option per line, the format [parseListText] reads back.
String formatListText(Iterable<String> options) => options.join('\n');

/// The format [splitTitledLists] reads back: each title after "# ", one option
/// per line, and a blank line between lists. Lists without options are left
/// out, as the rest could not be read back with them.
String formatTitledLists(
  Iterable<({String title, List<String> options})> lists,
) => [
  for (final (:title, :options) in lists)
    if (options.isNotEmpty) '# $title\n${formatListText(options)}',
].join('\n\n');

/// The non-blank lines of [text], without the "```" lines around a code block
/// copied from an AI chat.
List<String> _lines(String text) => [
  for (final line in _nonBlank(text.split(_lineBreak)))
    if (!line.startsWith('```')) line,
];

List<String> _withoutBullets(Iterable<String> values) =>
    _nonBlank(values.map((value) => value.trim().replaceFirst(_bullet, '')));

List<String> _nonBlank(Iterable<String> values) => [
  for (final value in values)
    if (value.trim().isNotEmpty) value.trim(),
];
