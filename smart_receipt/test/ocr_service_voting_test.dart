import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:smart_receipt/ocr/ocr_engine.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_service.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

/// OCR engine stub: answers per path substring so the test can tell the
/// first pass, the sharpened pass and the binarised pass apart.
class _FakeOcrEngine implements OcrEngine {
  _FakeOcrEngine({
    this.overrides = const {},
    required this.defaultResult,
  });

  final Map<String, OcrRawResult> overrides;
  final OcrRawResult defaultResult;
  final List<String> recognizedPaths = <String>[];

  @override
  Future<OcrRawResult> recognize(String imagePath) async {
    recognizedPaths.add(imagePath);
    for (final MapEntry<String, OcrRawResult> e in overrides.entries) {
      if (imagePath.contains(e.key)) {
        return e.value;
      }
    }
    return defaultResult;
  }

  @override
  Future<void> dispose() async {}
}

/// Parser that throws when asked to parse the voted raw, to prove the voting
/// block honours its best-effort contract.
class _ThrowingParser extends ReceiptParser {
  @override
  ParsedReceipt parse(OcrRawResult raw) {
    if (raw.fullText.contains('VOTE-TRIGGER')) {
      throw StateError('simulated parse failure');
    }
    return super.parse(raw);
  }
}

OcrLine _line(String text, int i) => OcrLine(
      text: text,
      left: 10,
      top: 10.0 + i * 20,
      right: 200,
      bottom: 25.0 + i * 20,
    );

OcrRawResult _raw(List<String> texts) => OcrRawResult(
      lines: <OcrLine>[
        for (int i = 0; i < texts.length; i++) _line(texts[i], i),
      ],
      fullText: texts.join('\n'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  // path_provider goes through a method channel that has no host
  // implementation in plain VM tests; point it at the test's temp dir.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (MethodCall call) async => tmp.path,
  );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ocr_service_vote_');
  });

  tearDown(() {
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  Future<String> writeWhiteJpg(String name) async {
    final img.Image im = img.Image(width: 400, height: 300);
    img.fill(im, color: img.ColorRgb8(255, 255, 255));
    final File f = File('${tmp.path}/$name');
    await f.writeAsBytes(img.encodeJpg(im, quality: 95));
    return f.path;
  }

  test('weak first pass: majority amount from variants wins the tie',
      () async {
    final _FakeOcrEngine engine = _FakeOcrEngine(
      overrides: <String, OcrRawResult>{
        'sharpened': _raw(<String>['TOTAL 29.000']),
        'binary': _raw(<String>['TOTAL 29.000']),
      },
      defaultResult: _raw(<String>['TOTAL 29.500']),
    );
    final OcrService service = OcrService(engine: engine);
    addTearDown(service.dispose);

    final String src = await writeWhiteJpg('src.jpg');
    final OcrScanResult scan = await service.process(src);

    // The first pass says 29.500; two of three readings say 29.000, and the
    // majority reading must be the one that survives.
    expect(scan.parsed.total, 29000);
  });

  test('voted reading that parses worse loses to the existing best',
      () async {
    // First pass: one real item (3500), no total -> weak, score 10.
    // Both variants read the amount as `3.5`, which is not a parseable
    // amount, so the voted parse drops the item (score -50) and must lose.
    final _FakeOcrEngine engine = _FakeOcrEngine(
      overrides: <String, OcrRawResult>{
        'sharpened': _raw(<String>['AQUA 600ML 3.5']),
        'binary': _raw(<String>['AQUA 600ML 3.5']),
      },
      defaultResult: _raw(<String>['AQUA 600ML 3.500']),
    );
    final OcrService service = OcrService(engine: engine);
    addTearDown(service.dispose);

    final String src = await writeWhiteJpg('src.jpg');
    final OcrScanResult scan = await service.process(src);

    expect(scan.parsed.items.length, 1);
    expect(scan.parsed.items.single.price, 3500);
  });

  OcrRawResult _rawConf(List<String> texts, double conf) => OcrRawResult(
      lines: <OcrLine>[
        for (int i = 0; i < texts.length; i++)
          OcrLine(
            text: texts[i],
            left: 10,
            top: 10.0 + i * 20,
            right: 200,
            bottom: 25.0 + i * 20,
            confidence: conf,
          ),
      ],
      fullText: texts.join('\n'));

  test('tied retry candidates are decided by the reported confidence',
      () async {
    // First pass and the crop retry parse identically (score 10 each); only
    // the reported confidence differs. The higher-confidence reading must
    // become the result — which is observable through scan.raw.
    final _FakeOcrEngine engine = _FakeOcrEngine(
      overrides: <String, OcrRawResult>{
        'crop': _rawConf(<String>['AQUA 600ML 3.500'], 0.9),
      },
      defaultResult: _rawConf(<String>['AQUA 600ML 3.500'], 0.4),
    );
    final OcrService service = OcrService(engine: engine);
    addTearDown(service.dispose);

    final String src = await writeWhiteJpg('src.jpg');
    final OcrScanResult scan = await service.process(src);

    expect(scan.parsed.items.length, 1);
    expect(scan.raw.averageConfidence, closeTo(0.9, 1e-9),
        reason: 'the tied crop reading (confidence 0.9) must win over '
            'the first pass (confidence 0.4)');
  });

  /// Parser that throws when it is asked to parse the voted raw, to prove the
  /// voting block honours its best-effort contract.
  test('a parse failure inside the voting block keeps the previous best',
      () async {
    // First pass is weak; both variants agree on a different amount, so the
    // voted raw is built and its parse throws. The scan must still complete
    // with the pre-vote reading instead of failing outright.
    final _FakeOcrEngine engine = _FakeOcrEngine(
      overrides: <String, OcrRawResult>{
        'sharpened': _raw(<String>['AQUA 600ML VOTE-TRIGGER 3.900']),
        'binary': _raw(<String>['AQUA 600ML VOTE-TRIGGER 3.900']),
      },
      defaultResult: _raw(<String>['AQUA 600ML 3.500']),
    );
    final OcrService service =
        OcrService(engine: engine, parser: _ThrowingParser());
    addTearDown(service.dispose);

    final String src = await writeWhiteJpg('src.jpg');
    final OcrScanResult scan = await service.process(src);

    expect(scan.parsed.items.length, 1);
    expect(scan.parsed.items.single.price, 3500);
  });

  test('the binarised variant is OCR\'d at most once per weak scan', () async {
    final _FakeOcrEngine engine = _FakeOcrEngine(
      overrides: <String, OcrRawResult>{
        'sharpened': _raw(<String>['AQUA 600ML 3.900']),
        'binary': _raw(<String>['AQUA 600ML 3.900']),
      },
      defaultResult: _raw(<String>['AQUA 600ML 3.500']),
    );
    final OcrService service = OcrService(engine: engine);
    addTearDown(service.dispose);

    final String src = await writeWhiteJpg('src.jpg');
    await service.process(src);

    final int binaryReads = engine.recognizedPaths
        .where((String p) => p.contains('binary'))
        .length;
    expect(binaryReads, 1,
        reason: 'strategy 3 already OCR\'s the binarised image; the vote must '
            'reuse that reading instead of preparing and reading it again');
  });

  test('healthy first pass never runs the extra variant reads', () async {
    final _FakeOcrEngine engine = _FakeOcrEngine(
      defaultResult: _raw(<String>['AQUA 600ML 3.500', 'TOTAL 3.500']),
    );
    final OcrService service = OcrService(engine: engine);
    addTearDown(service.dispose);

    final String src = await writeWhiteJpg('src.jpg');
    final OcrScanResult scan = await service.process(src);

    expect(scan.parsed.total, 3500);
    expect(
      engine.recognizedPaths
          .where((String p) =>
              p.contains('sharpened') ||
              p.contains('binary') ||
              p.contains('crop') ||
              p.contains('persp'))
          .length,
      0,
      reason: 'a reconciling scan must not pay for extra OCR variants',
    );
  });
}
