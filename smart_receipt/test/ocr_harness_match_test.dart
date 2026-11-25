// Unit tests for the matching rules inside the OCR harness.
//
// The harness lives under integration_test/, so importing it from a unit test
// needs a relative path; it has no platform dependency of its own.
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_accuracy.dart' show editDistance;

/// Mirrors the harness rule under test. Kept in sync by hand — the harness is
/// an integration_test file that cannot be imported without Flutter bindings.
int matched(List<String> expected, List<String> parsed) {
  String normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  const double threshold = 0.84;
  final List<String> haystack = parsed.map(normalize).toList();
  int hits = 0;
  for (final String want in expected) {
    final String needle = normalize(want);
    if (needle.isEmpty) {
      continue;
    }
    final bool hit = haystack.any((String p) =>
        p.contains(needle) ||
        (needle.contains(p) && p.length >= 4) ||
        (1 -
                editDistance(needle.split(''), p.split('')) / needle.length >=
            threshold));
    if (hit) {
      hits++;
    }
  }
  return hits;
}

void main() {
  group('harness fuzzy name matching', () {
    test('a two-edit misread of a long name still counts as found', () {
      // ML Kit read TELUR as TETUR and NEGERI as NEGERT. Three substitutions
      // over a 19-character reference is 84% — a miss here under-reports the
      // pipeline by exactly the error the fix already made.
      expect(
        matched(
          <String>['TELUR AYAM NEGERI 1KG'],
          <String>['TETUR AYAM NEGERT 1KG'],
        ),
        1,
      );
    });

    test('an unrelated short name is rejected', () {
      expect(matched(<String>['SUSU'], <String>['SABUN']), 0,
          reason: 'SUSU vs SABUN differs');
      expect(
        matched(<String>['SUSU UHT ULTRA'], <String>['SABUN LIFEBUOY']),
        0,
      );
    });

    test('empty reference never matches and never divides by zero', () {
      expect(matched(<String>[''], <String>['anything']), 0);
      expect(matched(<String>[''], <String>[]), 0);
    });

    test('exact containment still matches', () {
      expect(
        matched(<String>['INDOMIE GORENG'], <String>['INDOMIE GORENG 85G']),
        1,
      );
    });

    test('a single char swap at threshold boundary', () {
      // 1 edit / 6 chars = 0.833 ratio < 0.84 — NOT found.
      expect(matched(<String>['KOPIKO'], <String>['KAPIKO']), 0);
      // 1 edit / 7 chars = 0.857 >= 0.84 — found.
      expect(matched(<String>['KOPIKOX'], <String>['KAPIKOX']), 1);
    });
  });

  group('editDistance (contract used by the harness)', () {
    test('identical strings cost nothing', () {
      expect(editDistance('abc'.split(''), 'abc'.split('')), 0);
    });

    test('pure substitution costs one per char', () {
      expect(editDistance('abcd'.split(''), 'abxd'.split('')), 1);
    });

    test('empty versus non-empty costs the length', () {
      expect(editDistance(<String>[], 'abcd'.split('')), 4);
    });
  });
}
