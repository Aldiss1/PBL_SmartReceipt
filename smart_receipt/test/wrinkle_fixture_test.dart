import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../tool/make_wrinkle_fixtures.dart';

img.Image _clean() {
  final img.Image im = img.Image(width: 400, height: 600);
  img.fill(im, color: img.ColorRgb8(245, 245, 245));
  for (int y = 40; y < 560; y += 30) {
    img.fillRect(im,
        x1: 40,
        y1: y,
        x2: 360,
        y2: y + 8,
        color: img.ColorRgb8(25, 25, 25));
  }
  return im;
}

void main() {
  test('degraded copy keeps the source dimensions', () {
    final img.Image out = degradeReceipt(_clean(), seed: 7);
    expect(out.width, 400);
    expect(out.height, 600);
  });

  test('degraded copy darkens one region more than the other', () {
    final img.Image out = degradeReceipt(_clean(), seed: 7);
    double meanOf(int x0, int x1) {
      double sum = 0;
      int count = 0;
      for (int y = 20; y < 580; y++) {
        for (int x = x0; x < x1; x++) {
          sum += out.getPixel(x, y).r;
          count++;
        }
      }
      return sum / count;
    }

    final double left = meanOf(20, 120);
    final double right = meanOf(280, 380);
    expect((left - right).abs(), greaterThan(10));
  });

  test('degradation is deterministic for a given seed', () {
    final img.Image a = degradeReceipt(_clean(), seed: 42);
    final img.Image b = degradeReceipt(_clean(), seed: 42);
    expect(a.getPixel(200, 300).r, b.getPixel(200, 300).r);
  });
}
