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

/// Mean brightness of a vertical strip, over rows that contain no text.
double _paperMean(img.Image image, int x0, int x1) {
  double sum = 0;
  int count = 0;
  for (int y = 20; y < 580; y++) {
    if ((y - 40) % 30 < 8) continue; // skip the ink rows
    for (int x = x0; x < x1; x++) {
      sum += image.getPixel(x, y).r;
      count++;
    }
  }
  return sum / count;
}

void main() {
  test('degraded copy keeps the source dimensions', () {
    final img.Image out = degradeReceipt(_clean(), seed: 7);
    expect(out.width, 400);
    expect(out.height, 600);
  });

  test('degraded copy darkens one region more than the other', () {
    final img.Image out = degradeReceipt(_clean(), seed: 7);
    final double left = _paperMean(out, 20, 120);
    final double right = _paperMean(out, 280, 380);
    expect((left - right).abs(), greaterThan(10));
  });

  test('a stronger shadow darkens the dim side further', () {
    final img.Image mild = degradeReceipt(_clean(), seed: 7);
    final img.Image strong =
        degradeReceipt(_clean(), seed: 7, shadowStrength: 0.85);
    expect(_paperMean(strong, 280, 380), lessThan(_paperMean(mild, 280, 380)));
  });

  test('degradation is deterministic for a given seed', () {
    final img.Image a = degradeReceipt(_clean(), seed: 42);
    final img.Image b = degradeReceipt(_clean(), seed: 42);
    // Whole-image comparison: a single-pixel probe would miss a gradient or
    // crease that is only non-deterministic elsewhere.
    for (int y = 0; y < a.height; y += 7) {
      for (int x = 0; x < a.width; x += 7) {
        expect(a.getPixel(x, y).r, b.getPixel(x, y).r,
            reason: 'pixel ($x,$y) differs between two runs of seed 42');
      }
    }
  });

  test('different seeds produce different degradations', () {
    final img.Image a = degradeReceipt(_clean(), seed: 1);
    final img.Image b = degradeReceipt(_clean(), seed: 200);
    int differing = 0;
    for (int y = 0; y < a.height; y += 5) {
      for (int x = 0; x < a.width; x += 5) {
        if (a.getPixel(x, y).r != b.getPixel(x, y).r) differing++;
      }
    }
    // A hardcoded seed would pass the determinism test but must fail this one.
    expect(differing, greaterThan(100));
  });

  test('a crease line is darker than the paper beside it', () {
    final img.Image clean = _clean();
    final img.Image out = degradeReceipt(clean, seed: 7);
    final double foldX = 0.35 + (7 % 30) / 100;
    final int creaseX = (foldX * out.width).round();
    final double onCrease = _paperMean(out, creaseX, creaseX + 1);
    final double beside = _paperMean(out, creaseX + 40, creaseX + 41);
    expect(onCrease, lessThan(beside * 0.9));
  });

  test('seed depends on the file name, not on the directory it sits in', () {
    // The generator must reproduce the same set no matter where it is run from,
    // otherwise the before/after numbers are not comparable.
    expect(seedForName('vald_01.jpg'), seedForName('vald_01.jpg'));
    expect(seedForName('vald_01.jpg'), isNot(seedForName('vald_02.jpg')));
  });

  test('seed is stable against a known value', () {
    // Pinned so a change of hash function is caught: it would silently
    // regenerate every fixture and invalidate recorded measurements.
    expect(seedForName('vald_01.jpg'), 1421888947);
  });
}
