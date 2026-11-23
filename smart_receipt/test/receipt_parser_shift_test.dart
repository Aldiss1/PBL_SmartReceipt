// Regression tests for the two parser fixes ruled by the controller after the
// Task 9 diagnosis (`docs/superpowers/specs/2026-11-23-ocr-diagnosis.md`):
//
//   A. `scoreOf` must not award the reconciliation bonus to a parse that found
//      no items at all (`valc_05`).
//   B. `_splitRow` must split a grouped amount glued to the end of a word
//      (`Garlca108,000`) without splitting pack sizes or names (`vald_10`).
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

/// Builds an [OcrRawResult] from plain lines, the way ML Kit hands them over.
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

/// Builds an [OcrRawResult] the way ML Kit returns a table: every cell is its
/// own `TextLine`, with a bounding box that reflects its column.
OcrRawResult _rawTable(List<List<String>> rows) {
  const double nameLeft = 20;
  const double nameRight = 280;
  const double qtyLeft = 300;
  const double qtyRight = 325;
  const double unitLeft = 340;
  const double unitRight = 405;
  const double totalLeft = 430;
  const double totalRight = 505;

  final List<OcrLine> lines = <OcrLine>[];
  final StringBuffer text = StringBuffer();
  double top = 0;

  void add(String value, double left, double right) {
    if (value.isEmpty) {
      return;
    }
    lines.add(OcrLine(
      text: value,
      left: left,
      top: top,
      right: right,
      bottom: top + 18,
    ));
    text.writeln(value);
  }

  for (final List<String> row in rows) {
    if (row.length == 1) {
      add(row[0], nameLeft, nameRight);
    } else if (row.length == 2) {
      add(row[0], nameLeft, nameRight);
      add(row[1], totalLeft, totalRight);
    } else {
      add(row[0], nameLeft, nameRight);
      add(row[1], qtyLeft, qtyRight);
      add(row[2], unitLeft, unitRight);
      add(row[3], totalLeft, totalRight);
    }
    top += 24;
  }

  return OcrRawResult(lines: lines, fullText: text.toString());
}

void main() {
  group('Fix A — a parse without items cannot reconcile', () {
    // Route: direct invariant on `scoreOf` rather than a full valc_05 layout.
    // The real valc_05 geometry (prices two rows below their names) could not
    // be reproduced without copying the device coordinates: every synthetic
    // layout tried still handed at least one price to an item in every
    // candidate, so no candidate ever produced zero items while a rival
    // produced items. The invariant is the defect itself, so it is asserted
    // here on hand-built `ParsedReceipt`s with the valc_05 numbers.
    test('empty parse scores lower than one that found an item', () {
      // Same receipt-level numbers as the valc_05 winner: the printed total is
      // also the tax line, so an item-less parse has `gap == 0` trivially.
      final ParsedReceipt empty = ParsedReceipt(
        store: 'KFC',
        date: null,
        items: const <ParsedItem>[],
        total: 30000,
        paymentMethod: 'Tunai',
        taxTotal: 30000,
        totalFromReceipt: true,
      );

      final ParsedReceipt oneItem = ParsedReceipt(
        store: 'KFC',
        date: null,
        items: <ParsedItem>[
          ParsedItem(name: 'SAYAP', qty: 1, price: 13636, lineTotal: 13636),
        ],
        total: 30000,
        paymentMethod: 'Tunai',
        taxTotal: 30000,
        totalFromReceipt: true,
      );

      // Before the fix the empty parse scored 70 (20 total + 100 trivial
      // reconciliation - 50 empty) and beat the parse that found an item
      // (30: 10 item + 20 total, no reconciliation).
      expect(ReceiptParser.scoreOf(empty),
          lessThan(ReceiptParser.scoreOf(oneItem)));
    });

    test('an empty parse never earns the reconciliation bonus', () {
      final ParsedReceipt empty = ParsedReceipt(
        store: 'KFC',
        date: null,
        items: const <ParsedItem>[],
        total: 13636,
        paymentMethod: 'Tunai',
        taxTotal: 13636,
        totalFromReceipt: true,
      );

      // 20 for the printed total, -50 for having no items: no +100, no +10.
      expect(ReceiptParser.scoreOf(empty), -30);
    });
  });

  group('Fix B — grouped amount glued to a word', () {
    test('splits Garlca108,000 into a name and a price', () {
      final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
        'WARUNG MAKAN SEDERHANA',
        'DF Fish Flėt Garlca108,000',
        'TOTAL 108,000',
      ]));

      expect(p.items, hasLength(1));
      expect(p.items.single.name, contains('DF Fish Fl'));
      expect(p.items.single.price, 108000);
    });

    test('leaves pack sizes and names alone', () {
      final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
        'TOKO',
        'AQUA600 1 3.000 3.000',
        'ROKOK16 1 24.000 24.000',
        'POWERBANK 10,000MAH 1 50.000 50.000',
        'TOTAL 77.000',
      ]));

      expect(
        p.items.map((ParsedItem i) => i.name).toList(),
        <String>['AQUA600', 'ROKOK16', 'POWERBANK 10,000MAH'],
      );
      expect(p.items.map((ParsedItem i) => i.price).toList(),
          <int>[3000, 24000, 50000]);
    });
  });

  group('the fixes do not disturb a receipt that already parses', () {
    test('a perfectly aligned two-column receipt is unchanged', () {
      final ParsedReceipt p = ReceiptParser().parse(_rawTable(<List<String>>[
        <String>['INDOMARET'],
        <String>['JL. KALIURANG KM 5'],
        <String>['MIE INSTAN GORENG', '1', '3.500', '3.500'],
        <String>['TEPUNG BERAS', '1', '12.000', '12.000'],
        <String>['TOTAL', '15.500'],
      ]));

      // Recorded from the pre-fix code on this exact fixture.
      expect(p.source, 'geometri');
      expect(
        p.items.map((ParsedItem i) => i.name).toList(),
        <String>['MIE INSTAN GORENG', 'TEPUNG BERAS'],
      );
      expect(p.items.map((ParsedItem i) => i.price).toList(),
          <int>[3500, 12000]);
      expect(p.total, 15500);
    });

    test('a receipt with discount and tax still earns the reconciliation bonus',
        () {
      final ParsedReceipt p = ParsedReceipt(
        store: 'Indomaret',
        date: null,
        items: <ParsedItem>[
          ParsedItem(name: 'KOPI', qty: 1, price: 10000, lineTotal: 10000),
        ],
        total: 10600,
        paymentMethod: 'Tunai',
        discountTotal: 500,
        taxTotal: 1100,
        totalFromReceipt: true,
      );

      // 10 (one item) + 20 (printed total) + 100 (reconciles:
      // 10600 + 500 - 1100 - 10000 == 0).
      expect(ReceiptParser.scoreOf(p), 130);
    });
  });
}
