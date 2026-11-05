import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_raw_text.dart';

OcrLine _line(String text, {double? confidence}) => OcrLine(
      text: text,
      left: 0,
      top: 0,
      right: 10,
      bottom: 10,
      confidence: confidence,
    );

void main() {
  test('confidence defaults to null and is preserved', () {
    expect(
      const OcrLine(text: 'x', left: 0, top: 0, right: 1, bottom: 1)
          .confidence,
      isNull,
    );
    expect(_line('x', confidence: 0.8).confidence, 0.8);
  });

  test('averageConfidence averages non-null line confidences', () {
    final OcrRawResult raw = OcrRawResult(
      lines: [_line('a', confidence: 0.6), _line('b', confidence: 0.9)],
      fullText: 'a\nb',
    );
    expect(raw.averageConfidence, closeTo(0.75, 1e-9));
  });

  test('averageConfidence is null when no line has confidence', () {
    final OcrRawResult raw = OcrRawResult(
      lines: [_line('a'), _line('b')],
      fullText: 'a\nb',
    );
    expect(raw.averageConfidence, isNull);
  });

  test('averageConfidence ignores null lines but keeps non-null ones', () {
    final OcrRawResult raw = OcrRawResult(
      lines: [_line('a'), _line('b', confidence: 0.5)],
      fullText: 'a\nb',
    );
    expect(raw.averageConfidence, 0.5);
  });
}
