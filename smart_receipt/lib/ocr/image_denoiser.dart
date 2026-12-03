import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Result of a denoise pass: the cleaned image plus the noise signal measured
/// before and after, so callers (and tests) can prove the pass did something.
class DenoiseResult {
  const DenoiseResult({
    required this.image,
    required this.noiseRatioBefore,
    required this.noiseRatioAfter,
    required this.applied,
  });

  final img.Image image;

  /// Fraction of pixels that differ strongly from their 3x3 neighbourhood
  /// median before denoising (salt-and-pepper / speckle estimate).
  final double noiseRatioBefore;

  /// The same fraction after denoising.
  final double noiseRatioAfter;

  /// True when the noise ratio crossed [ImageDenoiser.triggerRatio].
  final bool applied;
}

/// Computer-vision denoising for receipt photos.
///
/// Thermal receipts photographed with a phone pick up two kinds of noise that
/// hurt OCR: isolated speckles (salt-and-pepper from sensor/dust) and tiny print
/// gaps. Both are removed with a median-based despeckle:
///
/// 1. Build a luminance plane.
/// 2. For every pixel, take the 3x3 median luminance.
/// 3. When the pixel is an outlier vs. that median, replace it with the
///    neighbouring pixel whose luminance is closest to the median.
///
/// Median filtering is the standard tool for impulse noise because it removes a
/// single bad pixel without smearing edges, unlike a Gaussian blur. The outlier
/// gate means clean pixels (including text strokes) are left untouched, so OCR
/// detail survives.
class ImageDenoiser {
  /// A pixel counts as noise when it deviates from its 3x3 median by more than
  /// this luminance value. Tuned to separate speckles from real stroke edges.
  static const int pixelThreshold = 60;

  /// Denoise runs when at least this fraction of pixels look like noise.
  static const double triggerRatio = 0.01;

  /// Measures the noisy-pixel fraction of [image] on a downscaled copy.
  static double noiseRatio(img.Image image, {int threshold = pixelThreshold}) {
    final img.Image gray = img.grayscale(
      image.width > 400 ? img.copyResize(image, width: 400) : image,
    );
    final int w = gray.width;
    final int h = gray.height;
    if (w < 3 || h < 3) {
      return 0;
    }
    final Uint8List lum = _luminancePlane(gray);
    final List<int> window = List<int>.filled(9, 0);
    int noisy = 0;
    int total = 0;
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        int k = 0;
        for (int dy = -1; dy <= 1; dy++) {
          final int row = (y + dy) * w;
          for (int dx = -1; dx <= 1; dx++) {
            window[k++] = lum[row + x + dx];
          }
        }
        window.sort();
        final int center = lum[y * w + x];
        if ((center - window[4]).abs() > threshold) {
          noisy++;
        }
        total++;
      }
    }
    return total == 0 ? 0 : noisy / total;
  }

  /// Applies the median despeckle to [image] and reports the before/after
  /// noise ratio.
  static DenoiseResult clean(
    img.Image image, {
    int threshold = pixelThreshold,
    double triggerRatio = ImageDenoiser.triggerRatio,
  }) {
    final double before = noiseRatio(image, threshold: threshold);
    if (before < triggerRatio || image.width < 3 || image.height < 3) {
      return DenoiseResult(
        image: image,
        noiseRatioBefore: before,
        noiseRatioAfter: before,
        applied: false,
      );
    }
    final img.Image cleaned = _despeckle(image, threshold);
    final double after = noiseRatio(cleaned, threshold: threshold);
    return DenoiseResult(
      image: cleaned,
      noiseRatioBefore: before,
      noiseRatioAfter: after,
      applied: true,
    );
  }

  static img.Image _despeckle(img.Image image, int threshold) {
    final int w = image.width;
    final int h = image.height;
    final Uint8List src = image.getBytes(order: img.ChannelOrder.rgba);
    final Uint8List out = Uint8List.fromList(src);
    final Uint8List lum = _luminancePlane(image);
    final List<int> window = List<int>.filled(9, 0);

    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        int k = 0;
        for (int dy = -1; dy <= 1; dy++) {
          final int row = (y + dy) * w;
          for (int dx = -1; dx <= 1; dx++) {
            window[k++] = lum[row + x + dx];
          }
        }
        window.sort();
        final int median = window[4];
        final int index = y * w + x;
        if ((lum[index] - median).abs() <= threshold) {
          continue; // real detail, keep it
        }
        int best = index;
        int bestDiff = 1 << 30;
        for (int dy = -1; dy <= 1; dy++) {
          final int row = (y + dy) * w;
          for (int dx = -1; dx <= 1; dx++) {
            final int j = row + x + dx;
            final int diff = (lum[j] - median).abs();
            if (diff < bestDiff) {
              bestDiff = diff;
              best = j;
            }
          }
        }
        out[index * 4] = src[best * 4];
        out[index * 4 + 1] = src[best * 4 + 1];
        out[index * 4 + 2] = src[best * 4 + 2];
        out[index * 4 + 3] = src[best * 4 + 3];
      }
    }
    return img.Image.fromBytes(
      width: w,
      height: h,
      bytes: out.buffer,
      order: img.ChannelOrder.rgba,
    );
  }

  static Uint8List _luminancePlane(img.Image image) {
    final int w = image.width;
    final int h = image.height;
    final Uint8List rgba = image.getBytes(order: img.ChannelOrder.rgba);
    final Uint8List lum = Uint8List(w * h);
    for (int i = 0; i < w * h; i++) {
      lum[i] = (rgba[i * 4] * 299 + rgba[i * 4 + 1] * 587 + rgba[i * 4 + 2] * 114) ~/ 1000;
    }
    return lum;
  }
}
