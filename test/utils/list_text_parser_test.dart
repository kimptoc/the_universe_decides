import 'package:flutter_test/flutter_test.dart';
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

  test('copied text is read back unchanged', () {
    const options = ['Pizza, large', 'Nova York'];
    expect(parseListText(formatListText(options)), options);
  });
}
