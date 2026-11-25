// Generates a "crumpled receipt" test set from clean photos, so the flattened
// preprocessing variant can be measured against the pipeline that shipped.
//
// Usage:
//   dart run tool/make_wrinkle_fixtures.dart <inputDir> <outputDir>
//
// The degradation is deterministic per file name so before/after numbers stay
// comparable between runs.

import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

/// Applies a diagonal shadow gradient, a sinusoidal surface warp, and a thin
/// fold line: the three things that make a creased receipt hard to read.
img.Image degradeReceipt(
  img.Image source, {
  required int seed,
  double shadowStrength = 0.55,
  double waveAmplitude = 6,
}) {
  final int w = source.width;
  final int h = source.height;
  final img.Image warped = img.Image(width: w, height: h);
  img.fill(warped, color: img.ColorRgb8(255, 255, 255));

  // 1. Sinusoidal warp: rows drift horizontally, as on a bent surface.
  final double phase = (seed % 360) * math.pi / 180;
  for (int y = 0; y < h; y++) {
    final int shift =
        (waveAmplitude * math.sin(y * 2 * math.pi / (h / 3) + phase)).round();
    for (int x = 0; x < w; x++) {
      final int sx = (x + shift).clamp(0, w - 1);
      final img.Pixel p = source.getPixel(sx, y);
      warped.setPixelRgb(x, y, p.r.toInt(), p.g.toInt(), p.b.toInt());
    }
  }

  // 2. Diagonal shadow gradient, plus a bright specular streak on the fold.
  final double foldX = 0.35 + (seed % 30) / 100;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final double t = (x / w) * 0.6 + (y / h) * 0.4;
      double factor = 1 - shadowStrength * t;
      final double dist = (x / w - foldX).abs();
      if (dist < 0.02) {
        factor = math.min(1.0, factor + 0.25); // specular highlight
      }
      final img.Pixel p = warped.getPixel(x, y);
      warped.setPixelRgb(
        x,
        y,
        (p.r * factor).clamp(0, 255).round(),
        (p.g * factor).clamp(0, 255).round(),
        (p.b * factor).clamp(0, 255).round(),
      );
    }
  }

  // 3. Thin crease line: a few dark columns, the way a fold cuts print.
  final int creaseX = (foldX * w).round();
  for (int y = 0; y < h; y++) {
    for (int dx = -1; dx <= 1; dx++) {
      final int x = (creaseX + dx).clamp(0, w - 1);
      final img.Pixel p = warped.getPixel(x, y);
      warped.setPixelRgb(x, y, (p.r * 0.7).round(), (p.g * 0.7).round(),
          (p.b * 0.7).round());
    }
  }
  return warped;
}

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln(
        'Usage: dart run tool/make_wrinkle_fixtures.dart <in> <out> '
        '[shadowStrength] [waveAmplitude]');
    exitCode = 64;
    return;
  }
  final double shadowStrength =
      args.length > 2 ? double.parse(args[2]) : 0.55;
  final double waveAmplitude = args.length > 3 ? double.parse(args[3]) : 6;
  final Directory input = Directory(args[0]);
  final Directory output = Directory(args[1])..createSync(recursive: true);
  if (!input.existsSync()) {
    stderr.writeln('Input directory not found: ${input.path}');
    exitCode = 66;
    return;
  }

  final List<File> sources = input
      .listSync()
      .whereType<File>()
      .where((File f) =>
          f.path.toLowerCase().endsWith('.jpg') ||
          f.path.toLowerCase().endsWith('.jpeg') ||
          f.path.toLowerCase().endsWith('.png'))
      .toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));

  int written = 0;
  for (final File file in sources) {
    final img.Image? decoded = img.decodeImage(await file.readAsBytes());
    if (decoded == null) continue;
    final int seed = file.path.hashCode & 0x7fffffff;
    final img.Image degraded = degradeReceipt(
      decoded,
      seed: seed,
      shadowStrength: shadowStrength,
      waveAmplitude: waveAmplitude,
    );
    final String name = file.uri.pathSegments.last;
    // Same basename as the source: the set lives in its own directory, and
    // reusing the name lets the source's ground_truth.json be copied verbatim.
    final File out = File('${output.path}/$name');
    await out.writeAsBytes(img.encodeJpg(degraded, quality: 92));
    written++;
  }
  stdout.writeln('Wrote $written degraded images to ${output.path}');
}
