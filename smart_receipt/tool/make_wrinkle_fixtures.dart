// Generates a "crumpled receipt" test set from clean photos, so preprocessing
// changes for creased receipts can be measured against the pipeline that
// shipped.
//
// Usage:
//   dart run tool/make_wrinkle_fixtures.dart <inputDir> <outputDir> \
//     [shadowStrength] [waveAmplitude]
//
// shadowStrength defaults to 0.55 and waveAmplitude to 6. Raise them when the
// default degradation is too mild to make the first OCR pass weak; the measured
// runs in OCR_TESTING.md used 0.85 and 14.
//
// The degradation is deterministic per *file name*: the seed is a fixed hash of
// the basename, so the same image yields the same output no matter which
// directory it is read from or which directory the tool is run in.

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
  if (w < 2 || h < 2) return warped;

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
      // The highlight sits beside the fold, not on it: a real crease throws a
      // bright edge next to a shadow. Putting both on the same column would
      // cancel the crease out.
      final double dist = (x / w - (foldX + 0.035)).abs();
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

/// Seed for a file name. FNV-1a rather than [String.hashCode]: the latter is not
/// guaranteed stable across Dart versions or platforms, and the whole point of
/// this generator is that the same input reproduces the same test set.
int seedForName(String name) {
  int hash = 0x811c9dc5;
  for (final int unit in name.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

const String _usage = 'Usage: dart run tool/make_wrinkle_fixtures.dart <in> <out> '
    '[shadowStrength] [waveAmplitude]';

void _fail(String message, int code) {
  stderr.writeln(message);
  exitCode = code;
}

double? _parseFactor(String raw, String label) {
  final double? value = double.tryParse(raw);
  if (value == null || !value.isFinite) {
    _fail('$label must be a finite number, got "$raw".\n$_usage', 64);
    return null;
  }
  return value;
}

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    _fail(_usage, 64);
    return;
  }
  final double shadowStrength =
      args.length > 2 ? (_parseFactor(args[2], 'shadowStrength') ?? -1) : 0.55;
  final double waveAmplitude =
      args.length > 3 ? (_parseFactor(args[3], 'waveAmplitude') ?? -1) : 6;
  if (shadowStrength < 0 || waveAmplitude < 0) return;
  if (shadowStrength > 1) {
    _fail('shadowStrength must be between 0 and 1, got $shadowStrength.',
        64);
    return;
  }

  final Directory input = Directory(args[0]);
  if (!input.existsSync()) {
    _fail('Input directory not found: ${input.path}', 66);
    return;
  }
  final Directory output = Directory(args[1]);
  if (output.absolute.path == input.absolute.path) {
    _fail('Output directory must differ from the input directory.', 64);
    return;
  }
  output.createSync(recursive: true);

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
    final String name = file.uri.pathSegments.last;
    final img.Image? decoded = img.decodeImage(await file.readAsBytes());
    if (decoded == null) {
      // Fail loudly: the caller copies the source's ground_truth.json verbatim,
      // and a silently missing image turns into a 404 mid harness run.
      _fail('Could not decode $name; the set would not match its '
          'ground_truth.json.', 65);
      return;
    }
    final img.Image degraded = degradeReceipt(
      decoded,
      seed: seedForName(name),
      shadowStrength: shadowStrength,
      waveAmplitude: waveAmplitude,
    );
    // Same basename as the source: the set lives in its own directory, and
    // reusing the name lets the source's ground_truth.json be copied verbatim.
    final File out = File('${output.path}/$name');
    await out.writeAsBytes(img.encodeJpg(degraded, quality: 92));
    written++;
  }
  stdout.writeln('Wrote $written degraded images to ${output.path}');
}
