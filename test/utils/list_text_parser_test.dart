import 'package:flutter_test/flutter_test.dart';
import 'package:theuniversedecides/l10n/generated/app_localizations.dart';
import 'package:theuniversedecides/utils/list_text_parser.dart';

void main() {
  test('a single line is split on commas', () {
    expect(parseListText(' Pizza, Nova York ,, Sushi '), [
      'Pizza',
      'Nova York',
      'Sushi',
    ]);
    expect(parseListText('  \n '), isEmpty);
  });

  test('several lines hold one option each, commas included', () {
    expect(parseListText('Pizza, large\r\n\r\nSushi\n'), [
      'Pizza, large',
      'Sushi',
    ]);
  });

  test('bullets and checkboxes are dropped', () {
    expect(parseListText('- Pizza\n• Sushi\n- [x] Tacos\n-5 degrees'), [
      'Pizza',
      'Sushi',
      'Tacos',
      '-5 degrees',
    ]);
  });

  test('numbering is dropped only when every line has it', () {
    expect(parseListText('1. Pizza\n2) Sushi'), ['Pizza', 'Sushi']);
    expect(parseListText('7. Heaven\nSushi'), ['7. Heaven', 'Sushi']);
  });

  test('markers are dropped in combination, alone, and from one line', () {
    expect(parseListText('1. [ ] Milk\n2. [x] Eggs'), ['Milk', 'Eggs']);
    expect(parseListText('- Milk\n- \n- [ ]\n- Eggs'), ['Milk', 'Eggs']);
    expect(parseListText('- Milk\n'), ['Milk']);
    expect(parseListText('- 1. Milk\n- 2. Eggs'), ['Milk', 'Eggs']);
    expect(parseListText('[ ] Milk, [x] Eggs'), ['Milk', 'Eggs']);
  });

  test('a first line that looks like a title is split off', () {
    for (final (text, title) in [
      ('What is for dinner?\nPizza\nSushi', 'What is for dinner?'),
      ('Dinner:\nPizza\nSushi', 'Dinner'),
      ('## Dinner\n\nPizza\nSushi', 'Dinner'),
      ('Dinner\n1. Pizza\n2. Sushi', 'Dinner'),
      ('Dinner\n- Pizza\n- Sushi', 'Dinner'),
      ('Dinner?\nPizza, Sushi', 'Dinner?'),
    ]) {
      final split = splitTitledLists(text).single;
      expect(split.title, title, reason: text);
      expect(parseListText(split.options), ['Pizza', 'Sushi'], reason: text);
    }
  });

  test('a first line like any other stays an option', () {
    for (final text in [
      'Pizza\nSushi\nTacos',
      'Who?\nWhat?\nWhere?',
      '#one\n#two',
      '#1 Pizza\nSushi',
      'Are you in?\nYes',
      '1. Who?\n2. Pizza',
      '- Pizza:\n- Sushi',
      'Dinner?',
      'Dinner?\n',
      '#\nPizza',
    ]) {
      expect(splitTitledLists(text), isEmpty, reason: text);
    }
  });

  test('every title starts another list', () {
    for (final text in [
      'Dinner?\nPizza\nSushi\n\nFilm?\nAlien\nHeat',
      '# Dinner?\nPizza\nSushi\n# Film?\nAlien\nHeat',
      'Dinner?\n- Pizza\n- Sushi\nFilm?\n1. Alien\n2. Heat',
      'Dinner?\nPizza, Sushi\nFilm?\nAlien, Heat',
    ]) {
      final lists = splitTitledLists(text);
      expect(lists.map((list) => list.title), [
        'Dinner?',
        'Film?',
      ], reason: text);
      expect(lists.map((list) => parseListText(list.options)), [
        ['Pizza', 'Sushi'],
        ['Alien', 'Heat'],
      ], reason: text);
    }
    expect(
      splitTitledLists(
        'Dinner\n- Pizza\n- Sushi\nFilm\n- Alien\n- Heat',
      ).map((list) => list.title),
      ['Dinner', 'Film'],
    );
  });

  test('a question among the options of a headed list stays an option', () {
    final list = splitTitledLists('# Tonight\nStay in?\nPub\nFilm').single;
    expect(parseListText(list.options), ['Stay in?', 'Pub', 'Film']);
  });

  test('the example shown in every language is a titled list', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final example = lookupAppLocalizations(locale).listPasteExample;
      final list = splitTitledLists(example).single;
      expect(parseListText(list.options), hasLength(2), reason: '$locale');
    }
  });

  test('the marks around a code block are ignored', () {
    final lists = splitTitledLists(
      '```text\n# Dinner?\nPizza\nSushi\n\n# Film?\nAlien\nHeat\n```',
    );
    expect(lists.map((list) => list.title), ['Dinner?', 'Film?']);
    expect(parseListText(lists.last.options), ['Alien', 'Heat']);
    expect(parseListText('```\nPizza\nSushi\n```'), ['Pizza', 'Sushi']);
  });

  test('copied lists are read back unchanged', () {
    const lists = [
      (title: 'Dinner?', options: ['Pizza, large', 'Eat out?', 'Sushi']),
      (title: '#1 film', options: ['Alien', 'Heat']),
      (title: 'To do:', options: ['Shop', 'Cook']),
    ];
    final text = formatTitledLists([
      lists.first,
      (title: 'Emptied', options: const []),
      ...lists.skip(1),
    ]);
    expect(
      text,
      '# Dinner?\nPizza, large\nEat out?\nSushi\n\n# #1 film\nAlien\nHeat'
      '\n\n# To do:\nShop\nCook',
    );
    final read = splitTitledLists(text);
    expect(read.map((list) => list.title), lists.map((list) => list.title));
    expect(
      read.map((list) => parseListText(list.options)),
      lists.map((list) => list.options),
    );
  });

  test('copied text is read back unchanged', () {
    const options = ['Pizza, large', 'Nova York'];
    expect(parseListText(formatListText(options)), options);
  });
}
