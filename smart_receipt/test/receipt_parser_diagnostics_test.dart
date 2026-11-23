// Diagnostics-only tests for the receipt parser instrumentation (task 8).
//
// These verify that the parser exposes which candidate reconstructions it
// built, their scores, and how many item lines were rejected for lacking
// numbers — without changing which candidate wins.
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

OcrRawResult _raw(List<String> lines) => OcrRawResult(
      lines: <OcrLine>[
        for (int i = 0; i < lines.length; i++)
          OcrLine(
            text: lines[i],
            left: 0,
            top: i * 20.0,
            right: 400,
            bottom: i * 20.0 + 18,
          ),
      ],
      fullText: lines.join('\n'),
    );

void main() {
  test('kandidat dan skornya terekspos, pemenang adalah skor tertinggi', () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'INDOMARET',
      'MIE INSTAN GORENG',
      '  3.500',
      'TOTAL',
      '  3.500',
    ]));
    expect(p.candidateSources, isNotEmpty);
    expect(p.candidateSources.length, p.candidateScores.length);
    expect(p.candidateSources, contains(p.source));
    final int best = p.candidateScores.reduce((int a, int b) => a > b ? a : b);
    expect(p.candidateScores[p.candidateSources.indexOf(p.source)], best);
  });

  test('baris tanpa angka dihitung sebagai rejectedWithoutNumbers', () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'INDOMARET',
      'Jl. Kaliurang KM 5',
      'MIE INSTAN GORENG',
      '  3.500',
    ]));
    expect(p.rejectedWithoutNumbers, greaterThan(0));
  });

  test('rejectedWithoutNumbers deterministik untuk input yang sama', () {
    final List<String> lines = <String>[
      'INDOMARET',
      'Jl. Kaliurang KM 5',
      'MIE INSTAN GORENG',
      '  3.500',
      'TOTAL',
      '  3.500',
    ];
    final ParsedReceipt a = ReceiptParser().parse(_raw(lines));
    final ParsedReceipt b = ReceiptParser().parse(_raw(lines));
    expect(a.rejectedWithoutNumbers, b.rejectedWithoutNumbers);
    expect(a.candidateSources, b.candidateSources);
    expect(a.candidateScores, b.candidateScores);
  });

  test('instrumentasi tidak mengubah pemenang atau isinya', () {
    final List<String> lines = <String>[
      'INDOMARET',
      'MIE INSTAN GORENG',
      '  3.500',
      'TEPUNG BERAS',
      '  12.000',
      'TOTAL',
      '  15.500',
    ];
    final ParsedReceipt p = ReceiptParser().parse(_raw(lines));
    expect(p.items.map((ParsedItem i) => i.name), contains('MIE INSTAN GORENG'));
    expect(p.total, 15500);
    expect(p.totalFromReceipt, isTrue);
  });
}
