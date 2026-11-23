import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/item_classifier.dart';
import 'package:smart_receipt/ocr/image_quality.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_service.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';
import 'package:smart_receipt/screens/review_transaction.dart';

OcrScanResult _scan(List<String> lines) {
  final OcrRawResult raw = OcrRawResult(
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
  return OcrScanResult(
    sourcePath: '/tmp/none.jpg',
    quality: const ImageQualityReport(
      brightness: 200,
      blurScore: 500,
      rotationDegrees: 0,
      width: 600,
      height: 900,
      preparedPath: '/tmp/prepared.jpg',
    ),
    raw: raw,
    parsed: ReceiptParser().parse(raw),
  );
}

Widget _harness(OcrScanResult scan) => MaterialApp(
      home: ReviewTransactionScreen(
        scan: scan,
        predictions: const <ItemPrediction>[],
      ),
    );

Widget _harnessWith(
  OcrScanResult scan,
  List<ItemPrediction> predictions,
) =>
    MaterialApp(
      home: ReviewTransactionScreen(scan: scan, predictions: predictions),
    );

void main() {
  testWidgets('mode scan menemukan item dari hasil OCR', (WidgetTester t) async {
    await t.pumpWidget(_harness(_scan(<String>[
      'INDOMARET',
      'MIE INSTAN GORENG',
      '  3.500',
      'TOTAL',
      '  3.500',
    ])));
    await t.pumpAndSettle();
    expect(find.textContaining('MIE INSTAN GORENG', findRichText: true),
        findsOneWidget);
  });

  testWidgets('mode scan tanpa prediksi tetap menampilkan item dan kategori Lainnya',
      (WidgetTester t) async {
    await t.pumpWidget(_harness(_scan(<String>[
      'TOKO A',
      'BARANG ANEH',
      '  9.000',
      'TOTAL',
      '  9.000',
    ])));
    await t.pumpAndSettle();
    expect(find.text('Lainnya'), findsWidgets);
  });

  testWidgets('mode scan memakai categoryId prediksi dan menandai perlu dicek',
      (WidgetTester t) async {
    await t.pumpWidget(_harnessWith(
      _scan(<String>[
        'TOKO A',
        'AIR MINERAL',
        '  4.000',
        'TOTAL',
        '  4.000',
      ]),
      const <ItemPrediction>[
        ItemPrediction(
          // Label sengaja berbeda dari nama kategori id 2 supaya terbukti
          // pemetaannya lewat `categoryId`, bukan `topLabel`.
          topLabel: 'Transportasi',
          categoryId: 2,
          confidence: 0.42,
          needsReview: true,
          source: ItemPredictionSource.model,
        ),
      ],
    ));
    await t.pumpAndSettle();
    expect(find.text('Minuman'), findsWidgets);
    expect(find.text('Transportasi'), findsNothing);
    expect(find.text('Perlu dicek'), findsOneWidget);
  });
}
