import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

/// Lines taken from real ML Kit output where OCR dropped the thousands
/// separator and split the amount across a space: `49 182` (vale_05) and
/// `18 000` (valc_08).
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
  test('amount split by a bare space at end of row is joined: 49 182 -> 49182',
      () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'TOKO A',
      '1 LIPTON ICE TEA DEL 49 182',
      'SUB TOTAL 49.182',
      'TOTAL 49.182',
    ]));
    final ParsedItem item =
        p.items.firstWhere((ParsedItem i) => i.name.contains('LIPTON'));
    expect(item.price, 49182);
  });

  test('amount split by a bare space mid-name is NOT joined', () {
    // `TELUR 1 500` mid-row could be qty 1 x 500; the name keeps both tokens
    // and the row is not turned into a price of 1500 for a different product.
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'TOKO A',
      'TELUR 1 500 5.000',
      'TOTAL 5.000',
    ]));
    // Whatever the parser decides, it must not invent a 1500 price out of a
    // quantity sitting next to a three-digit pack size.
    for (final ParsedItem i in p.items) {
      expect(i.price, isNot(1500));
    }
  });

  test('aligned two-column receipts are unchanged by the join', () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'INDOMARET',
      'MIE INSTAN GORENG 3.500',
      'AQUA 600ML 4.000',
      'TOTAL 7.500',
    ]));
    expect(p.items.length, 2);
    expect(p.items[0].name, contains('MIE INSTAN GORENG'));
    expect(p.items[0].price, 3500);
    expect(p.total, 7500);
  });
}
