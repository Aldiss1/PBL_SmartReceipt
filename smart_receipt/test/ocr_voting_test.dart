import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_voting.dart';

OcrLine line(String text, double top, {double? confidence}) => OcrLine(
      text: text,
      left: 0,
      top: top,
      right: 200,
      bottom: top + 10,
      confidence: confidence,
    );

OcrRawResult raw(List<OcrLine> lines) => OcrRawResult(
      lines: lines,
      fullText: lines.map((OcrLine l) => l.text).join('\n'),
    );

void main() {
  test('2 of 3 variants agree on amount -> majority replaces primary', () {
    final OcrRawResult result = voteAmounts([
      raw([line('TOTAL 29.500', 10, confidence: 0.3)]),
      raw([line('TOTAL 29.000', 10, confidence: 0.9)]),
      raw([line('TOTAL 29.000', 12, confidence: 0.8)]),
    ]);
    expect(result.lines.single.text, 'TOTAL 29.000');
    // Geometry and confidence come from the chosen reading.
    expect(result.lines.single.confidence, 0.9);
  });

  test('letter-mangled amount that normalises to the same value is a vote',
      () {
    // `29.0OO` normalises to `29.000`, so all three readings agree and the
    // primary text is kept as-is (the corrector later fixes the letters).
    final OcrRawResult result = voteAmounts([
      raw([line('TOTAL 29.000', 10)]),
      raw([line('TOTAL 29.000', 10)]),
      raw([line('TOTAL 29.0OO', 10)]),
    ]);
    expect(result.lines.single.text, 'TOTAL 29.000');
  });

  test('all three variants differ -> primary reading kept', () {
    final OcrRawResult result = voteAmounts([
      raw([line('5.000', 10)]),
      raw([line('5.100', 10)]),
      raw([line('5.200', 10)]),
    ]);
    expect(result.lines.single.text, '5.000');
  });

  test('line with no positional match is untouched', () {
    final OcrRawResult result = voteAmounts([
      raw([line('AQUA 600ML 3.500', 10)]),
      raw([line('SOMETHING 999', 500)]),
      raw([line('OTHER 888', 700)]),
    ]);
    expect(result.lines.single.text, 'AQUA 600ML 3.500');
  });

  test('extra line appearing only in a variant is not merged in', () {
    final OcrRawResult result = voteAmounts([
      raw([line('TOTAL 29.000', 10)]),
      raw([
        line('TOTAL 29.000', 10),
        line('EXTRA 999', 500),
      ]),
      raw([line('TOTAL 29.000', 10)]),
    ]);
    expect(result.lines.length, 1);
    expect(result.lines.single.text, 'TOTAL 29.000');
  });

  test('non-amount lines are never voted', () {
    final OcrRawResult result = voteAmounts([
      raw([line('INDOMIE GORENG', 10)]),
      raw([line('INDOMIE GOREBG', 10)]),
      raw([line('INDOMIE GORENG', 10)]),
    ]);
    expect(result.lines.single.text, 'INDOMIE GORENG');
  });

  test('primary kept when its value has the most votes anyway', () {
    final OcrRawResult result = voteAmounts([
      raw([line('TOTAL 29.000', 10)]),
      raw([line('TOTAL 28.000', 10)]),
      raw([line('TOTAL 29.000', 10)]),
    ]);
    expect(result.lines.single.text, 'TOTAL 29.000');
  });

  test('linesOverlap: identical boxes overlap', () {
    expect(linesOverlap(line('a', 10), line('b', 10)), isTrue);
  });

  test('linesOverlap: disjoint boxes do not', () {
    expect(linesOverlap(line('a', 10), line('b', 500)), isFalse);
  });

  test('linesOverlap: slight vertical shift still overlaps (IoU >= 0.6)', () {
    expect(linesOverlap(line('a', 10), line('b', 12)), isTrue);
  });

  test('linesOverlap: large offset falls below the 0.6 threshold', () {
    // 10px box shifted 6px vertically: IoU = 4/16 = 0.25 < 0.6.
    expect(linesOverlap(line('a', 10), line('b', 16)), isFalse);
  });
}
