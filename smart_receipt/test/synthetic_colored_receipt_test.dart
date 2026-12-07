import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:smart_receipt/ocr/image_quality.dart';

import '../tool/synthetic_receipts.dart';

/// Builds a synthetic receipt for [palette], writes it to [dir] and runs the
/// real preprocessing + colour-aware binarisation on it.
Future<_Sample> _prepareSample(
  Directory dir,
  ReceiptPalette palette, {
  required bool onDesk,
  double noise = 0.004,
  int blurRadius = 1,
}) async {
  final img.Image source = onDesk
      ? syntheticReceiptOnDesk(
          palette: palette,
          noise: noise,
          blurRadius: blurRadius,
          seed: palette.name.hashCode,
        )
      : syntheticReceiptTight(
          palette: palette,
          noise: noise,
          blurRadius: blurRadius,
          seed: palette.name.hashCode,
        );
  final String srcPath = '${dir.path}/${palette.name}_${onDesk ? 'desk' : 'tight'}.jpg';
  await File(srcPath).writeAsBytes(img.encodeJpg(source, quality: 92));

  final ImagePreprocessor pre = ImagePreprocessor();
  final String preparedPath = '${dir.path}/${palette.name}_prepared.jpg';
  final ImageQualityReport report = await pre.prepare(
    sourcePath: srcPath,
    outputPath: preparedPath,
  );

  final String binaryPath = '${dir.path}/${palette.name}_binary.jpg';
  await pre.prepareBinarized(
    preparedPath: report.preparedPath,
    outputPath: binaryPath,
  );

  final img.Image prepared =
      img.decodeImage(File(report.preparedPath).readAsBytesSync())!;
  final img.Image binary =
      img.decodeImage(File(binaryPath).readAsBytesSync())!;

  return _Sample(
    palette: palette,
    source: source,
    prepared: prepared,
    binary: binary,
    report: report,
    region: await pre.detectPaperBounds(report.preparedPath),
    containsPaper: await pre.containsReceiptPaper(report.preparedPath),
  );
}

class _Sample {
  const _Sample({
    required this.palette,
    required this.source,
    required this.prepared,
    required this.binary,
    required this.report,
    required this.region,
    required this.containsPaper,
  });

  final ReceiptPalette palette;
  final img.Image source;
  final img.Image prepared;
  final img.Image binary;
  final ImageQualityReport report;
  final ImageRegion? region;
  final bool containsPaper;
}

/// Fraction of pixels below [dark] and above [bright] inside [region].
({double dark, double bright}) _inkStats(img.Image image, ImageRegion region) {
  final int left = region.left.floor().clamp(0, image.width - 1);
  final int top = region.top.floor().clamp(0, image.height - 1);
  final int right = region.right.ceil().clamp(left + 1, image.width);
  final int bottom = region.bottom.ceil().clamp(top + 1, image.height);
  int dark = 0;
  int bright = 0;
  int total = 0;
  for (int y = top; y < bottom; y++) {
    for (int x = left; x < right; x++) {
      final int v = image.getPixel(x, y).r.toInt();
      if (v < 60) dark++;
      if (v > 200) bright++;
      total++;
    }
  }
  return (dark: dark / total, bright: bright / total);
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('synthetic_receipt_');
  });

  tearDown(() {
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  group('Synthetic colored receipts — tight framing', () {
    for (final ReceiptPalette palette in kReceiptPalettes) {
      test('${palette.name}: paper is detected and print survives binarisation',
          () async {
        final _Sample s = await _prepareSample(tmp, palette, onDesk: false);

        expect(s.containsPaper, isTrue,
            reason: '${palette.name} receipt must be accepted as paper');

        // The prepared image must keep the paper colour (regression guard:
        // the skew/blur estimators used to grayscale the working image).
        final img.Pixel center =
            s.prepared.getPixel(s.prepared.width ~/ 2, s.prepared.height ~/ 2);
        final int distance = _maxChannelDistance(center, palette);
        // ignore: avoid_print
        print('[${palette.name}] paper=${palette.paperR},${palette.paperG},'
            '${palette.paperB} prepared_center=${center.r.toInt()},'
            '${center.g.toInt()},${center.b.toInt()} dist=$distance');
        expect(distance, lessThan(90),
            reason: 'paper colour must survive preprocessing');

        // Binarised output: both black print and white paper must be present.
        final ImageRegion whole =
            ImageRegion(0, 0, s.binary.width.toDouble(), s.binary.height.toDouble());
        final ({double dark, double bright}) stats = _inkStats(s.binary, whole);
        // ignore: avoid_print
        print('[${palette.name}] binary dark=${stats.dark.toStringAsFixed(3)} '
            'bright=${stats.bright.toStringAsFixed(3)}');
        expect(stats.dark, greaterThan(0.01),
            reason: 'black print must survive on ${palette.name} paper');
        expect(stats.bright, greaterThan(0.30),
            reason: '${palette.name} paper must become white');
      });
    }
  });

  group('Synthetic colored receipts — on a desk', () {
    for (final ReceiptPalette palette in kReceiptPalettes) {
      test('${palette.name}: crop box lands on the sheet, not the desk',
          () async {
        final _Sample s = await _prepareSample(tmp, palette, onDesk: true);

        expect(s.containsPaper, isTrue);
        expect(s.region, isNotNull,
            reason: '${palette.name} sheet must be located on the desk');

        final ImageRegion region = s.region!;
        final double widthRatio = region.width / s.report.width;
        final double heightRatio = region.height / s.report.height;
        final double leftRatio = region.left / s.report.width;
        final double topRatio = region.top / s.report.height;
        // ignore: avoid_print
        print('[${palette.name}] crop w=${widthRatio.toStringAsFixed(2)} '
            'h=${heightRatio.toStringAsFixed(2)} '
            'left=${leftRatio.toStringAsFixed(2)} top=${topRatio.toStringAsFixed(2)}');

        // The sheet occupies ~46% x 60% of the frame and is centred.
        expect(widthRatio, lessThan(0.75));
        expect(heightRatio, lessThan(0.85));
        expect(leftRatio, greaterThan(0.10));
        expect(topRatio, greaterThan(0.05));

        // The crop must contain the sheet's colour, not the grey desk.
        final img.Pixel mid = s.prepared.getPixel(
          ((region.left + region.right) / 2).round().clamp(0, s.prepared.width - 1),
          ((region.top + region.bottom) / 2).round().clamp(0, s.prepared.height - 1),
        );
        expect(_maxChannelDistance(mid, palette), lessThan(110));
      });
    }
  });

  group('Synthetic colored receipts — robustness', () {
    test('noisy, slightly blurred red receipt is still recognised', () async {
      final _Sample s = await _prepareSample(
        tmp,
        kReceiptPalettes.firstWhere((ReceiptPalette p) => p.name == 'merah'),
        onDesk: true,
        noise: 0.02,
        blurRadius: 1,
      );
      expect(s.containsPaper, isTrue);
      expect(s.region, isNotNull);
    });

    test('noisy blue receipt still binarises with readable print', () async {
      final _Sample s = await _prepareSample(
        tmp,
        kReceiptPalettes.firstWhere((ReceiptPalette p) => p.name == 'biru'),
        onDesk: false,
        noise: 0.02,
        blurRadius: 1,
      );
      final ImageRegion whole =
          ImageRegion(0, 0, s.binary.width.toDouble(), s.binary.height.toDouble());
      final ({double dark, double bright}) stats = _inkStats(s.binary, whole);
      expect(stats.dark, greaterThan(0.01));
      expect(stats.bright, greaterThan(0.25));
    });
  });

  test('writes inspectable sample images', () async {
    final Directory out = Directory('${tmp.path}/samples');
    final List<String> files = await writeSamples(out);
    expect(files.length, kReceiptPalettes.length * 4);
    for (final String path in files) {
      expect(File(path).existsSync(), isTrue);
      expect(File(path).lengthSync(), greaterThan(1000));
    }
  });
}

int _maxChannelDistance(img.Pixel pixel, ReceiptPalette palette) {
  int max3(int a, int b, int c) => a > b ? (a > c ? a : c) : (b > c ? b : c);
  return max3(
    (pixel.r.toInt() - palette.paperR).abs(),
    (pixel.g.toInt() - palette.paperG).abs(),
    (pixel.b.toInt() - palette.paperB).abs(),
  );
}
