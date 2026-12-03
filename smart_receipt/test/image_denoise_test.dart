import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:smart_receipt/ocr/image_denoiser.dart';

/// Builds a white canvas with a black "text" block, then sprinkles
/// salt-and-pepper noise over the whole image.
img.Image _noisyReceipt({double noise = 0.06, int seed = 7}) {
  const int size = 120;
  final img.Image image = img.Image(width: size, height: size);
  img.fill(image, color: img.ColorRgb8(255, 255, 255));

  // A solid dark block stands in for a printed line of text.
  for (int y = 45; y < 75; y++) {
    for (int x = 20; x < 100; x++) {
      image.setPixelRgb(x, y, 0, 0, 0);
    }
  }

  final Random rng = Random(seed);
  final int total = size * size;
  for (int i = 0; i < (total * noise).round(); i++) {
    final int x = rng.nextInt(size);
    final int y = rng.nextInt(size);
    final int value = rng.nextBool() ? 0 : 255;
    image.setPixelRgb(x, y, value, value, value);
  }
  return image;
}

int _luminanceAt(img.Image image, int x, int y) {
  final img.Pixel p = image.getPixel(x, y);
  return (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;
}

void main() {
  group('ImageDenoiser', () {
    test('detects and reduces salt-and-pepper noise', () {
      final img.Image noisy = _noisyReceipt();

      final double before = ImageDenoiser.noiseRatio(noisy);
      expect(before, greaterThan(ImageDenoiser.triggerRatio));

      final DenoiseResult result = ImageDenoiser.clean(noisy);
      // ignore: avoid_print
      print(
        '[denoise] noiseRatio before=${before.toStringAsFixed(4)} '
        'after=${result.noiseRatioAfter.toStringAsFixed(4)} '
        'applied=${result.applied}',
      );
      expect(result.applied, isTrue);
      expect(result.noiseRatioAfter, lessThan(before * 0.5));
    });

    test('keeps the printed text block intact', () {
      final DenoiseResult result = ImageDenoiser.clean(_noisyReceipt());

      // Center of the text block must still be dark after denoising.
      expect(_luminanceAt(result.image, 60, 60), lessThan(80));
      // Blank paper around it must stay bright.
      expect(_luminanceAt(result.image, 10, 10), greaterThan(180));
    });

    test('leaves a clean image untouched', () {
      final img.Image clean = img.Image(width: 60, height: 60);
      img.fill(clean, color: img.ColorRgb8(255, 255, 255));

      final DenoiseResult result = ImageDenoiser.clean(clean);
      expect(result.applied, isFalse);
      expect(result.noiseRatioBefore, 0);
    });
  });
}
