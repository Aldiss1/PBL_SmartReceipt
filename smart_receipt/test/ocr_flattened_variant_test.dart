import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ocr/image_quality.dart';
import 'package:smart_receipt/ocr/ocr_engine.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_service.dart';

/// Engine that always returns a weak reading (no items, no total) so the
/// retry path, and therefore the flattened variant, is exercised.
class _WeakEngine implements OcrEngine {
  @override
  Future<OcrRawResult> recognize(String imagePath) async {
    return OcrRawResult(
      lines: <OcrLine>[
        OcrLine(text: 'ALFAMART', left: 0, top: 0, right: 100, bottom: 10),
      ],
      fullText: 'ALFAMART',
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Records which preparation strategies were asked for.
class _RecordingPreprocessor extends ImagePreprocessor {
  final List<String> calls = <String>[];

  @override
  Future<ImageQualityReport> prepare({
    required String sourcePath,
    required String outputPath,
  }) async {
    return ImageQualityReport(
      brightness: 200,
      blurScore: 500,
      rotationDegrees: 0,
      width: 400,
      height: 600,
      preparedPath: sourcePath,
    );
  }

  @override
  Future<bool> containsReceiptPaper(String imagePath) async => true;

  @override
  Future<String> preparePerspectiveCorrected({
    required String preparedPath,
    required String outputPath,
  }) async {
    calls.add('perspective');
    return preparedPath;
  }

  @override
  Future<ImageRegion?> detectPaperBounds(String preparedPath) async => null;

  @override
  Future<ImageRegion?> detectInkBounds(String preparedPath) async => null;

  @override
  Future<String> prepareBinarized({
    required String preparedPath,
    required String outputPath,
  }) async {
    calls.add('binarized');
    return preparedPath;
  }

  @override
  Future<String> prepareSharpened({
    required String preparedPath,
    required String outputPath,
    double amount = 1.2,
  }) async {
    calls.add('sharpened');
    return preparedPath;
  }

  @override
  Future<String> prepareFlattened({
    required String preparedPath,
    required String outputPath,
    double k = 0.2,
  }) async {
    calls.add('flattened');
    return preparedPath;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ocr_flattened');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => tmp.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('weak first pass asks for the flattened variant', () async {
    final File photo = File('${tmp.path}/photo.jpg')
      ..writeAsBytesSync(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
    final _RecordingPreprocessor preprocessor = _RecordingPreprocessor();
    final OcrService service =
        OcrService(engine: _WeakEngine(), preprocessor: preprocessor);

    try {
      await service.process(photo.path);
    } catch (_) {
      // The weak reading may end as OcrFailure; the call log is what matters.
    }

    expect(preprocessor.calls, contains('flattened'));
  });
}
