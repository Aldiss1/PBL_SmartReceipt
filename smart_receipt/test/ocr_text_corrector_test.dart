import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_text_corrector.dart';

OcrRawResult _raw(List<String> lines) {
  return OcrRawResult(
    lines: <OcrLine>[
      for (final String t in lines)
        OcrLine(text: t, left: 0, top: 0, right: 100, bottom: 10),
    ],
    fullText: lines.join('\n'),
  );
}

String _fix(String line) =>
    correctOcrText(_raw(<String>[line])).lines.first.text;

void main() {
  group('Post-OCR text corrector', () {
    // -----------------------------------------------------------------------
    // Keyword fixes
    // -----------------------------------------------------------------------
    group('keyword correction', () {
      test('T0TAL → TOTAL', () {
        expect(_fix('T0TAL  33.900'), contains('TOTAL'));
      });

      test('SUBT0TAL → SUBTOTAL or SUB TOTAL', () {
        final String result = _fix('SUBT0TAL  15.000');
        expect(
          result.contains('SUBTOTAL') || result.contains('SUB TOTAL'),
          isTrue,
        );
      });

      test('TUNAl → TUNAI', () {
        expect(_fix('TUNAl  50.000'), contains('TUNAI'));
      });

      test('KEMBALl → KEMBALI', () {
        expect(_fix('KEMBALl  16.100'), contains('KEMBALI'));
      });

      test('D1SK0N → DISKON', () {
        expect(_fix('D1SK0N  1.000'), contains('DISKON'));
      });

      test('QR1S → QRIS', () {
        expect(_fix('QR1S  33.900'), contains('QRIS'));
      });
    });

    // -----------------------------------------------------------------------
    // Amount-part corrections (letters → digits in price fields)
    // -----------------------------------------------------------------------
    group('amount correction (letters → digits)', () {
      test('O in amount becomes 0: Rp 1O.OOO → Rp 10.000', () {
        final String result = _fix('SABUN  Rp 1O.OOO');
        expect(result, contains('10.000'));
      });

      test('l in amount becomes 1: Rp l5.000 → Rp 15.000', () {
        final String result = _fix('SUSU  Rp l5.000');
        expect(result, contains('15.000'));
      });

      test('I in amount becomes 1: Rp I0.000 → Rp 10.000', () {
        final String result = _fix('ROTI  Rp I0.000');
        expect(result, contains('10.000'));
      });

      test('S in amount becomes 5: 3.S00 → 3.500', () {
        final String result = _fix('MIE  3.S00');
        expect(result, contains('3.500'));
      });

      test('B in amount becomes 8: B.000 → 8.000', () {
        final String result = _fix('TELUR  B.000');
        expect(result, contains('8.000'));
      });

      test('comma-thousands normalised: 10,000 → 10.000', () {
        final String result = _fix('AQUA  10,000');
        expect(result, contains('10.000'));
      });
    });

    // -----------------------------------------------------------------------
    // Name-part corrections (digits → letters when flanked by letters)
    // -----------------------------------------------------------------------
    group('name correction (digits → letters when flanked by letters)', () {
      test('0 between letters → O: SAB0N → SABON', () {
        final String result = _fix('SAB0N  5.000');
        expect(result, contains('SABON'));
      });

      test('1 at start before letters → I: 1NDOMIE → INDOMIE', () {
        final String result = _fix('1NDOMIE  3.500');
        expect(result, contains('INDOMIE'));
      });

      test('5 before letters → S: 5ABUN → SABUN', () {
        final String result = _fix('5ABUN LIFEBUOY  10.000');
        expect(result, contains('SABUN'));
      });

      test('8 before letters → B: 8ERAS → BERAS', () {
        final String result = _fix('8ERAS 5KG  45.000');
        expect(result, contains('BERAS'));
      });

      test('digit NOT flanked by letters stays: MILD 16 unchanged', () {
        final String result = _fix('MILD 16  25.000');
        expect(result, contains('16'));
      });

      test('digit NOT flanked by letters stays: AQUA 600ML 600 unchanged', () {
        final String result = _fix('AQUA 600ML  4.000');
        // 600 should stay, ML should stay
        expect(result, contains('600'));
      });
    });

    // -----------------------------------------------------------------------
    // Full-line integration
    // -----------------------------------------------------------------------
    group('full-line integration', () {
      test('complex line with both name and amount errors', () {
        // "5ABUN LIFEBU0Y  Rp 1O.O0O"  →  name: SABUN LIFEBUOY, price: 10.000
        final String result = _fix('5ABUN LIFEBU0Y  Rp 1O.O0O');
        expect(result, contains('SABUN'));
        expect(result, contains('10.000'));
      });

      test('total line corrected end-to-end', () {
        final String result = _fix('T0TAL  Rp 3l.5OO');
        expect(result, contains('TOTAL'));
        expect(result, contains('31.500'));
      });

      test('empty line returned unchanged', () {
        expect(_fix(''), isEmpty);
      });

      test('pure number line returned with digits corrected', () {
        // A price-only line like `3.5OO` on its own.
        final String result = _fix('3.5OO');
        expect(result, contains('3.500'));
      });
    });

    // -----------------------------------------------------------------------
    // correctOcrText: result has same line count
    // -----------------------------------------------------------------------
    test('correctOcrText preserves line count', () {
      final OcrRawResult input = _raw(<String>[
        '1NDOMIE GORENG  Rp 3.5OO',
        'AQUA 600ML  Rp 4.OOO',
        'T0TAL  Rp 7.5OO',
      ]);
      final OcrRawResult output = correctOcrText(input);
      expect(output.lines.length, input.lines.length);
    });

    test('correctOcrText returns empty unchanged', () {
      const OcrRawResult empty = OcrRawResult.empty();
      final OcrRawResult result = correctOcrText(empty);
      expect(result.isEmpty, isTrue);
    });

    // -----------------------------------------------------------------------
    // Digits inside a product name
    // -----------------------------------------------------------------------
    test('a digit at the end of a word becomes the letter it resembles', () {
      // Real ML Kit output read `SOTO` as `SOT0`. The old rule only fixed a
      // digit when both neighbours were letters, or when it sat at the very
      // start/end of the whole string, so a digit before a space was missed.
      expect(_fix('1 SOT0 MEDAN-NASI 59.500'), contains('SOTO'));
    });

    test('a pack size is still left alone', () {
      // `85G`, `250S` and `600ML` must survive: their digits are flanked by
      // digits or by nothing at all.
      for (final String name in <String>[
        'SABUN LIFEBUOY 85G',
        'TISSUE PASEO 250S',
        'AQUA 600ML',
        'KOPI KAPAL API 65G',
        'INDOMIE MI GORENG 85G',
      ]) {
        expect(_fix(name), contains(name), reason: '$name must not be altered');
      }
    });

    test('a subtotal split by OCR is rejoined', () {
      // `SUB TOTAL` came back as `Sub Tota l`.
      expect(_fix('Sub Tota l 60.454'), contains('SUB TOTAL'));
    });

    group('confidence preservation', () {
      test('correctOcrText keeps per-line confidence intact', () {
        final OcrRawResult raw = OcrRawResult(
          lines: <OcrLine>[
            OcrLine(
                text: 'T0TAL 33.900',
                left: 0,
                top: 0,
                right: 100,
                bottom: 10,
                confidence: 0.93),
            OcrLine(
                text: 'AQUA 600ML',
                left: 0,
                top: 20,
                right: 100,
                bottom: 30),
          ],
          fullText: 'T0TAL 33.900\nAQUA 600ML',
        );

        final OcrRawResult corrected = correctOcrText(raw);

        expect(corrected.lines[0].confidence, 0.93);
        expect(corrected.lines[1].confidence, isNull);
        // The text fixes still happen — preservation must not skip them.
        expect(corrected.lines[0].text, contains('TOTAL'));
      });
    });
  });
}
