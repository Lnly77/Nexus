import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/domain/text_norm.dart';

void main() {
  group('stem and normalize', () {
    test('Russian forms of one word give one stem', () {
      final a = TextNorm.tokens('домофону').first;
      expect(TextNorm.tokens('домофона').first, a);
      expect(TextNorm.tokens('домофон').first, a);
    });

    test('ё and й are folded, Polish diacritics are removed', () {
      expect(TextNorm.normalize('Ёлка'), 'елка');
      expect(TextNorm.normalize('Łódź'), 'lodz');
    });

    test('short words keep at least three letters', () {
      expect(TextNorm.stem('код'), 'код');
    });

    test('punctuation splits words', () {
      expect(TextNorm.tokens('Код, домофон; (дом)').length, 3);
    });
  });

  group('typos', () {
    test('edit distance counts a swap of neighbours as one step', () {
      expect(TextNorm.distance('ab', 'ba', 1), 1);
      expect(TextNorm.distance('abc', 'abd', 1), 1);
      expect(TextNorm.distance('abc', 'xyz', 1), greaterThan(1));
    });

    test('a long word may have two typos, a short one none', () {
      expect(TextNorm.allowedTypos('код'), 0);
      expect(TextNorm.allowedTypos('домофон'), 2);
    });

    test('fuzzy score finds a misspelled word and rejects an unrelated one', () {
      final doc = TextNorm.tokens('код домофона в общежитии');
      expect(TextNorm.fuzzyScore(TextNorm.tokens('домафон'), doc), isNotNull);
      expect(TextNorm.fuzzyScore(TextNorm.tokens('самолёт'), doc), isNull);
    });
  });
}
