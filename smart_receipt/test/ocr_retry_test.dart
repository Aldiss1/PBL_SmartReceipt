import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/ocr_service.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

/// One item, total derived from it: `scoreOf` = 10.
ParsedReceipt _oneItem() => ParsedReceipt(
      store: 'Test Store',
      date: null,
      items: [ParsedItem(name: 'INDOMIE', qty: 1, price: 3500)],
      total: 3500,
      paymentMethod: 'Tunai',
    );

/// No items: `scoreOf` = -50.
ParsedReceipt _empty() => ParsedReceipt(
      store: 'Test Store',
      date: null,
      items: const [],
      total: 0,
      paymentMethod: 'Tunai',
    );

void main() {
  test('higher score wins regardless of confidence', () {
    final int winner = pickBetterResult(_oneItem(), 0.1, _empty(), 0.99);
    expect(winner, 1);
  });

  test('lower score loses even with higher confidence', () {
    final int winner = pickBetterResult(_empty(), 0.99, _oneItem(), 0.1);
    expect(winner, 2);
  });

  test('equal scores: higher confidence wins', () {
    final int winner = pickBetterResult(_oneItem(), 0.6, _oneItem(), 0.9);
    expect(winner, 2);
  });

  test('equal scores, null confidence: first (existing) candidate wins', () {
    expect(pickBetterResult(_oneItem(), null, _oneItem(), 0.9), 1);
    expect(pickBetterResult(_oneItem(), 0.9, _oneItem(), null), 1);
    expect(pickBetterResult(_oneItem(), null, _oneItem(), null), 1);
  });

  test('equal scores and equal confidence: first (existing) candidate wins',
      () {
    expect(pickBetterResult(_oneItem(), 0.8, _oneItem(), 0.8), 1);
  });
}
