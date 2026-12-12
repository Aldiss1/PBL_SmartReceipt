import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_text_corrector.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

OcrRawResult _raw(List<String> lines) {
  return OcrRawResult(
    lines: <OcrLine>[
      for (int i = 0; i < lines.length; i++)
        OcrLine(
          text: lines[i],
          left: 0,
          top: i * 22.0,
          right: 100,
          bottom: i * 22.0 + 18,
        ),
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

      test('0isC → DISC (port raka)', () {
        expect(_fix('TOTAL 0isC.'), contains('DISC'));
        expect(_fix('TOTAL 0isC.'), isNot(contains('0isC')));
      });

      test('KEMBALI AN → KEMBALIAN (port raka)', () {
        expect(_fix('KEMBALI AN 5.000'), contains('KEMBALIAN'));
      });

      test('TOTAL Iter → TOTAL ITEM (port raka)', () {
        expect(_fix('TOTAL Iter 2'), contains('TOTAL ITEM'));
      });

      test('nominal bertanda minus tetap terbaca (port raka)', () {
        expect(_fix('Disc.-4,800'), contains('DISC'));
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

      test('attached quantity multiplier 1x / Ix is preserved as 1 x, never Ix', () {
        expect(_fix('1x 2.000'), '1 x 2.000');
        expect(_fix('Ix 9.000'), '1 x 9.000');
        expect(_fix('lx 8.000'), '1 x 8.000');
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

      test('Alfamart 2-line receipt with 1x does not emit Ix noise items', () {
        final OcrRawResult raw = _raw(<String>[
          'Alfamart Jogja',
          'Jl. Kenangan',
          'Jogja',
          '08897482739',
          '18.7.2024 08:49 #281',
          'Cimory',
          '1x 2.000',
          '2.000',
          'Cimory hazelnut',
          '1x 9.000',
          '9.000',
          'Frestea madu',
          '1x 8.000',
          '8.000',
          'Ice cream aice',
          '1x 5.000',
          '5.000',
          'Kanzler',
          '1x 10.000',
          '10.000',
          'Le Minerale',
          '1x 4.000',
          '4.000',
          'Total Rp38.000',
          'Tunai Rp38.000',
          'Lunas',
          'Barang yang sudah dibeli tidak b',
          'isa dikembalikan lagi',
          'Kasir : Sinta',
          'Terima kasih',
        ]);

        final OcrRawResult corrected = correctOcrText(raw);
        final ParsedReceipt parsed = ReceiptParser().parse(corrected);

        expect(
          parsed.items.map((ParsedItem i) => i.name).toList(),
          <String>[
            'Cimory',
            'Cimory hazelnut',
            'Frestea madu',
            'Ice cream aice',
            'Kanzler',
            'Le Minerale',
          ],
        );
        expect(
          parsed.items.map((ParsedItem i) => i.price).toList(),
          <int>[2000, 9000, 8000, 5000, 10000, 4000],
        );
        expect(parsed.total, 38000);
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

    test('a pack size whose number starts the token is left alone', () {
      // The digit is at a word boundary with a letter on one side, which the
      // digit→letter rule treated as an OCR misread: `1L` became `IL`, `1KG`
      // became `IKG`, `2PCS` became `ZPCS`. These are correct readings, and
      // damaging them loses real item names.
      for (final String name in <String>[
        'SUSU UHT ULTRA 1L',
        'TELUR AYAM NEGERI 1KG',
        'BTR ABC AA 2PCS',
        'SHAMPO CLEAR 170ML',
        'SARI ROTI TAWAR 400G',
        'SABUN 300ML',
      ]) {
        expect(_fix(name), contains(name), reason: '$name must not be altered');
      }
    });

    test('a pack size survives next to the price on the same line', () {
      expect(_fix('SUSU UHT ULTRA 1L  22.500'), contains('SUSU UHT ULTRA 1L'));
      expect(_fix('BTR ABC AA 2PCS  9.900'), contains('BTR ABC AA 2PCS'));
    });

    test('digit → letter still fixes a name that is not a pack size', () {
      // The mask must not become a blanket exemption for leading digits.
      expect(_fix('1NDOMIE GORENG  3.500'), contains('INDOMIE GORENG'));
      expect(_fix('SAB0N LIFEBUOY  5.000'), contains('SABON LIFEBUOY'));
      expect(_fix('1 SOT0 MEDAN-NASI  59.500'), contains('SOTO'));
    });

    test('a unit letter misread as a lookalike is repaired', () {
      // ML Kit read the `G` of `65G` as `C`. Only a documented single-letter
      // confusion is rewritten, and only when the result is a real unit.
      expect(_fix('KOPI KAPAL API 65C  12.500'), contains('KOPI KAPAL API 65G'));
      expect(_fix('KOPI KAPAL API 65C'), contains('65G'));
    });

    test('a two-letter unit is never guessed at', () {
      // `cc` is a real unit, so `600CC` must not be "repaired" into `600CG`.
      expect(_fix('OLI MOTOR 600CC'), contains('600CC'));
      expect(_fix('AQUA 600ML'), contains('600ML'));
    });

    test('a pack size split by a space is rejoined', () {
      // ML Kit read `170ML` as `17 OML`: the zero drifted into its own token and
      // became a letter. Joining the tokens must happen before the line is split
      // into name and numbers, otherwise `250 S` lands in the numbers column.
      expect(_fix('SHAMPO CLEAR 17 OML  22.500'), contains('SHAMPO CLEAR 170ML'));
      expect(_fix('TISSUE PASEO 250 S  22.500'), contains('TISSUE PASEO 250S'));
      expect(_fix('AQUA 600 ML  5.000'), contains('AQUA 600ML'));
      expect(_fix('SUSU UHT ULTRA 1 L  22.500'), contains('SUSU UHT ULTRA 1L'));
      expect(_fix('SABUN 85 G'), contains('SABUN 85G'));
      expect(_fix('BTR ABC AA 2 PCS'), contains('BTR ABC AA 2PCS'));
    });

    test('a word unit is not glued to its number', () {
      // `lembar` and `sheet` are words, not symbols: `2 LEMBAR` reads better
      // with the space, and gluing them would corrupt a correct line.
      expect(_fix('TISU PASEO 250 LEMBAR'), contains('250 LEMBAR'));
      expect(_fix('KERTAS 1 SHEET'), contains('1 SHEET'));
    });

    test('a split pack size must not swallow an amount', () {
      // `TELUR 1 500` is a 1500 price next to TELUR, not a 1L pack size.
      expect(_fix('TELUR 1 500'), isNot(contains('1500')));
    });

    test('a subtotal split by OCR is rejoined', () {
      // `SUB TOTAL` came back as `Sub Tota l`.
      expect(_fix('Sub Tota l 60.454'), contains('SUB TOTAL'));
    });
  });

  group('confidence per baris dipertahankan', () {
    test('koreksi teks tidak menghapus confidence ML Kit', () {
      // ML Kit melaporkan confidence per baris dan parser memakainya untuk
      // menandai item yang bacaannya meragukan. Koreksi teks hanya boleh
      // mengubah teks, bukan skor: kalau skor ikut hilang, penanda itu tidak
      // pernah muncul di perangkat.
      final OcrRawResult raw = OcrRawResult(
        lines: const <OcrLine>[
          OcrLine(
            text: 'SUSU 1 LITER',
            left: 0,
            top: 0,
            right: 100,
            bottom: 18,
            confidence: 0.31,
          ),
          OcrLine(
            text: 'TOTAL 1O.OOO',
            left: 0,
            top: 22,
            right: 100,
            bottom: 40,
            confidence: 0.88,
          ),
        ],
        fullText: 'SUSU 1 LITER\nTOTAL 1O.OOO',
      );

      final OcrRawResult corrected = correctOcrText(raw);

      expect(corrected.lines.first.confidence, 0.31);
      expect(corrected.lines.last.confidence, 0.88);
    });
  });
}
