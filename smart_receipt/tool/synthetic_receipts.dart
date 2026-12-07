// Synthetic receipt generator used by the colored-receipt tests.
//
// Run directly to write sample images for visual inspection:
//
//   dart run tool/synthetic_receipts.dart
//
// The generator is intentionally self-contained (only package:image) so it can
// be imported from tests without pulling in Flutter services.

import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

import 'package:smart_receipt/ocr/image_quality.dart';

/// A paper/ink colour scheme for a synthetic receipt.
class ReceiptPalette {
  const ReceiptPalette({
    required this.name,
    required this.paperR,
    required this.paperG,
    required this.paperB,
    this.inkR = 18,
    this.inkG = 18,
    this.inkB = 18,
  });

  final String name;
  final int paperR;
  final int paperG;
  final int paperB;
  final int inkR;
  final int inkG;
  final int inkB;

  img.Color get paper => img.ColorRgb8(paperR, paperG, paperB);
  img.Color get ink => img.ColorRgb8(inkR, inkG, inkB);
}

/// The four schemes the tests exercise: a white baseline plus red, yellow, blue.
const List<ReceiptPalette> kReceiptPalettes = <ReceiptPalette>[
  ReceiptPalette(name: 'putih', paperR: 246, paperG: 246, paperB: 246),
  ReceiptPalette(name: 'merah', paperR: 205, paperG: 70, paperB: 60),
  ReceiptPalette(name: 'kuning', paperR: 236, paperG: 214, paperB: 62),
  ReceiptPalette(name: 'biru', paperR: 70, paperG: 105, paperB: 200),
];

const List<List<String>> _items = <List<String>>[
  <String>['INDOMIE GORENG 85G', '3.500'],
  <String>['AQUA 600ML', '4.000'],
  <String>['SABUN LIFEBUOY', '5.500'],
  <String>['TISSUE PASEO', '8.000'],
  <String>['PERTALITE 2L', '20.000'],
  <String>['ROTI TAWAR', '15.000'],
];

/// Draws a realistic receipt (header, items, totals, footer) onto [sheet].
void drawReceiptContent(img.Image sheet, ReceiptPalette palette) {
  final img.BitmapFont small = img.arial14;
  final img.BitmapFont large = img.arial24;
  final img.Color ink = palette.ink;
  final int pad = (sheet.width * 0.07).round();
  final int right = sheet.width - pad;

  void center(String text, img.BitmapFont font, int y) {
    img.drawString(sheet, text, font: font, y: y, color: ink);
  }

  void separator(int y) {
    img.drawLine(sheet, x1: pad, y1: y, x2: right, y2: y, color: ink);
  }

  int y = (sheet.height * 0.04).round();
  center('TOKO SEJAHTERA', large, y);
  y += (large.lineHeight + 6);
  center('Jl. Merdeka No. 12, Bandung', small, y);
  y += (small.lineHeight + 2);
  center('Telp. 0812-3456-7890', small, y);
  y += (small.lineHeight + 10);
  separator(y);
  y += 12;

  for (final List<String> item in _items) {
    img.drawString(sheet, item[0], font: small, x: pad, y: y, color: ink);
    img.drawString(
      sheet,
      item[1],
      font: small,
      x: right,
      y: y,
      color: ink,
      rightJustify: true,
    );
    y += small.lineHeight + 8;
  }

  y += 4;
  separator(y);
  y += 12;

  img.drawString(sheet, 'TOTAL', font: large, x: pad, y: y, color: ink);
  img.drawString(
    sheet,
    '56.000',
    font: large,
    x: right,
    y: y,
    color: ink,
    rightJustify: true,
  );
  y += large.lineHeight + 10;

  img.drawString(sheet, 'TUNAI', font: small, x: pad, y: y, color: ink);
  img.drawString(
    sheet,
    '60.000',
    font: small,
    x: right,
    y: y,
    color: ink,
    rightJustify: true,
  );
  y += small.lineHeight + 6;
  img.drawString(sheet, 'KEMBALI', font: small, x: pad, y: y, color: ink);
  img.drawString(
    sheet,
    '4.000',
    font: small,
    x: right,
    y: y,
    color: ink,
    rightJustify: true,
  );

  y += small.lineHeight + 16;
  separator(y);
  y += 12;
  center('Terima kasih atas kunjungan Anda', small, y);
}

/// A receipt photographed straight on, filling most of the frame.
img.Image syntheticReceiptTight({
  required ReceiptPalette palette,
  int width = 600,
  int height = 1000,
  int seed = 1,
  double noise = 0.0,
  int blurRadius = 0,
}) {
  final img.Image photo = img.Image(width: width, height: height);
  img.fill(photo, color: img.ColorRgb8(90, 90, 90));

  final int margin = (width * 0.02).round();
  final img.Image sheet = img.Image(
    width: width - margin * 2,
    height: height - margin * 2,
  );
  img.fill(sheet, color: palette.paper);
  drawReceiptContent(sheet, palette);
  img.compositeImage(photo, sheet, dstX: margin, dstY: margin);

  img.Image result = photo;
  if (blurRadius > 0) {
    result = img.gaussianBlur(result, radius: blurRadius);
  }
  if (noise > 0) {
    result = addNoise(result, amount: noise, seed: seed);
  }
  return result;
}

/// A receipt lying on a desk, occupying the middle of a larger frame. Used to
/// check that the crop box lands on the sheet, not on the whole frame.
img.Image syntheticReceiptOnDesk({
  required ReceiptPalette palette,
  int width = 1200,
  int height = 1600,
  int seed = 2,
  double noise = 0.0,
  int blurRadius = 0,
}) {
  final img.Image photo = img.Image(width: width, height: height);
  // Neutral desk with a faint texture so it is not a flat colour.
  img.fill(photo, color: img.ColorRgb8(112, 110, 106));
  final math.Random rng = math.Random(seed);
  for (int i = 0; i < width * height ~/ 40; i++) {
    final int x = rng.nextInt(width);
    final int y = rng.nextInt(height);
    final int delta = rng.nextInt(24) - 12;
    final img.Pixel p = photo.getPixel(x, y);
    p.r = (p.r.toInt() + delta).clamp(0, 255);
    p.g = (p.g.toInt() + delta).clamp(0, 255);
    p.b = (p.b.toInt() + delta).clamp(0, 255);
  }

  final int sheetW = (width * 0.46).round();
  final int sheetH = (height * 0.60).round();
  final int x0 = ((width - sheetW) / 2).round();
  final int y0 = ((height - sheetH) / 2).round();

  // Soft drop shadow under the sheet.
  img.fillRect(
    photo,
    x1: x0 + 14,
    y1: y0 + 14,
    x2: x0 + sheetW + 14,
    y2: y0 + sheetH + 14,
    color: img.ColorRgba8(0, 0, 0, 70),
  );

  final img.Image sheet = img.Image(width: sheetW, height: sheetH);
  img.fill(sheet, color: palette.paper);
  drawReceiptContent(sheet, palette);
  img.compositeImage(photo, sheet, dstX: x0, dstY: y0);

  img.Image result = photo;
  if (blurRadius > 0) {
    result = img.gaussianBlur(result, radius: blurRadius);
  }
  if (noise > 0) {
    result = addNoise(result, amount: noise, seed: seed);
  }
  return result;
}

/// Sprinkles salt-and-pepper noise over [image] (returns a copy).
img.Image addNoise(img.Image image, {double amount = 0.01, int seed = 1}) {
  final img.Image out = img.Image.from(image);
  final math.Random rng = math.Random(seed);
  final int total = out.width * out.height;
  final int count = (total * amount).round();
  for (int i = 0; i < count; i++) {
    final int x = rng.nextInt(out.width);
    final int y = rng.nextInt(out.height);
    final int value = rng.nextBool() ? 0 : 255;
    final img.Pixel p = out.getPixel(x, y);
    p.r = value;
    p.g = value;
    p.b = value;
  }
  return out;
}

/// Writes one tight + one on-desk sample per palette, plus their binarised
/// versions, into [outDir]. Returns the written file paths.
Future<List<String>> writeSamples(
  Directory outDir, {
  bool blur = true,
  double noise = 0.004,
}) async {
  outDir.createSync(recursive: true);
  final List<String> written = <String>[];

  for (final ReceiptPalette palette in kReceiptPalettes) {
    final img.Image tight = syntheticReceiptTight(
      palette: palette,
      noise: noise,
      blurRadius: blur ? 1 : 0,
      seed: 10,
    );
    final img.Image desk = syntheticReceiptOnDesk(
      palette: palette,
      noise: noise,
      blurRadius: blur ? 1 : 0,
      seed: 20,
    );

    final File tightFile = File('${outDir.path}/${palette.name}_tight.jpg');
    await tightFile.writeAsBytes(img.encodeJpg(tight, quality: 92));
    written.add(tightFile.path);

    final File deskFile = File('${outDir.path}/${palette.name}_desk.jpg');
    await deskFile.writeAsBytes(img.encodeJpg(desk, quality: 92));
    written.add(deskFile.path);

    // Run the real preprocessing + colour-aware binarisation so the samples
    // show what OCR actually receives.
    final ImagePreprocessor pre = ImagePreprocessor();
    final String prepared = '${outDir.path}/${palette.name}_prepared.jpg';
    final ImageQualityReport report = await pre.prepare(
      sourcePath: tightFile.path,
      outputPath: prepared,
    );
    written.add(prepared);

    final String binary = '${outDir.path}/${palette.name}_binary.jpg';
    await pre.prepareBinarized(
      preparedPath: report.preparedPath,
      outputPath: binary,
    );
    written.add(binary);
  }
  return written;
}

Future<void> main() async {
  final Directory out = Directory('tool/out/synthetic_receipts');
  final List<String> files = await writeSamples(out);
  stdout.writeln('Wrote ${files.length} sample(s) to ${out.path}:');
  for (final String path in files) {
    stdout.writeln('  $path');
  }
}
