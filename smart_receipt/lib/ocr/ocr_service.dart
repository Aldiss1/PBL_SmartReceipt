import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import 'image_quality.dart';
import 'ocr_engine.dart';
import 'ocr_raw_text.dart';
import 'ocr_text_corrector.dart';
import 'ocr_voting.dart';
import 'receipt_parser.dart';

/// Everything produced by scanning one receipt.
class OcrScanResult {
  const OcrScanResult({
    required this.sourcePath,
    required this.quality,
    required this.raw,
    required this.parsed,
  });

  /// Original captured/gallery image.
  final String sourcePath;

  /// Preprocessing report + path of the image that was actually OCR'd.
  final ImageQualityReport quality;

  final OcrRawResult raw;
  final ParsedReceipt parsed;

  bool get hasRecognizedText => !raw.isEmpty;
}

/// Raised for user-facing OCR failures (empty result, unreadable image, ...).
class OcrFailure implements Exception {
  OcrFailure(this.message, {this.hint});

  final String message;
  final String? hint;

  @override
  String toString() => message;
}

/// Pipeline stages, surfaced so the UI can show real progress.
enum OcrStage { preprocessing, recognizing, parsing, done }

/// Orchestrates the full pipeline:
/// capture → preprocess (rotation/blur/low-light) → ML Kit OCR → parse.
class OcrService {
  OcrService({OcrEngine? engine, ImagePreprocessor? preprocessor})
      : _engine = engine ?? MlKitOcrEngine(),
        _preprocessor = preprocessor ?? ImagePreprocessor();

  final OcrEngine _engine;
  final ImagePreprocessor _preprocessor;
  final ReceiptParser _parser = ReceiptParser();

  Future<OcrScanResult> process(
    String sourcePath, {
    void Function(OcrStage stage)? onStage,
  }) async {
    final Directory dir = await getTemporaryDirectory();
    final String preparedPath =
        '${dir.path}/ocr_prepared_${DateTime.now().millisecondsSinceEpoch}.jpg';
    // Every intermediate JPEG this scan writes, removed again in `finally` so
    // repeated scans do not accumulate in the OS temp directory.
    final List<String> tempFiles = <String>[preparedPath];

    try {
      onStage?.call(OcrStage.preprocessing);
      final ImageQualityReport quality;
      try {
        quality = await _preprocessor.prepare(
          sourcePath: sourcePath,
          outputPath: preparedPath,
        );
      } catch (e, st) {
        // Keep the cause in the device log: the user-facing message is
        // deliberately generic, but without this line a gallery failure is
        // undiagnosable from the field.
        developer.log(
          'Preprocessing failed for $sourcePath',
          name: 'OcrService',
          error: e,
          stackTrace: st,
        );
        throw OcrFailure(
          'Gambar tidak dapat diproses.',
          hint: 'Pastikan file gambar valid lalu coba lagi.',
        );
      }
      // The geometry copy preserves the original tones; it is only written when
      // a photometric stage ran, and it is ours to clean up.
      if (quality.geometryPath != null) {
        tempFiles.add(quality.geometryPath!);
      }

      onStage?.call(OcrStage.recognizing);
      OcrRawResult raw;
      ParsedReceipt parsed;
      try {
        final OcrRawResult rawFromEngine = await _engine.recognize(quality.preparedPath);
        raw = correctOcrText(rawFromEngine);
        parsed = _parser.parse(raw);
      } on OcrEngineException catch (e) {
        throw OcrFailure('OCR gagal dijalankan.', hint: e.message);
      }

      // Gallery photos in particular often fade unevenly or arrive at a different
      // scale than an in-app capture, which can cost the recognizer most of the
      // digits. When the first pass looks weak, try up to two alternatives and
      // keep whichever reading the parser trusts more.
      if (_isWeak(parsed)) {
        parsed = await _retryOcr(
          quality: quality,
          dir: dir,
          raw: raw,
          parsed: parsed,
          tempFiles: tempFiles,
          onRaw: (OcrRawResult value) => raw = value,
        );
      }

      if (raw.isEmpty) {
        bool paperFound = true;
        try {
          paperFound = await _preprocessor.containsReceiptPaper(
            quality.detectionPath,
          );
        } catch (_) {
          paperFound = true;
        }
        if (!paperFound) {
          throw OcrFailure(
            'Struk tidak terdeteksi pada foto.',
            hint: 'Pastikan struk terlihat utuh dan mengisi sebagian besar '
                'bingkai, lalu hindari latar gelap seperti keyboard.',
          );
        }
        throw OcrFailure(
          'Tidak ada teks yang terbaca pada struk.',
          hint: 'Coba foto ulang dengan pencahayaan lebih terang dan '
              'posisikan struk memenuhi bingkai.',
        );
      }

      // Last resort for gallery imports that are stored sideways: ML Kit does not
      // auto-rotate, so a receipt lying on its side yields a couple of stray
      // lines. Try a quarter turn and keep the better reading.
      if (raw.lineCount < 5) {
        try {
          final String rotatedPath = '${dir.path}/ocr_rotated_'
              '${DateTime.now().millisecondsSinceEpoch}.jpg';
          await _preprocessor.prepareRotated(
            preparedPath: quality.preparedPath,
            outputPath: rotatedPath,
            degrees: 90,
          );
          tempFiles.add(rotatedPath);
          final OcrRawResult rotatedRaw =
              correctOcrText(await _engine.recognize(rotatedPath));
          final ParsedReceipt rotatedParsed = _parser.parse(rotatedRaw);
          if (ReceiptParser.scoreOf(rotatedParsed) >
              ReceiptParser.scoreOf(parsed)) {
            raw = rotatedRaw;
            parsed = rotatedParsed;
          }
        } catch (_) {
          // Keep the original result.
        }
      }

      onStage?.call(OcrStage.parsing);
      onStage?.call(OcrStage.done);

      developer.log(
        'OCR selesai: ${raw.lineCount} baris, '
        'store="${parsed.store}", items=${parsed.items.length}, '
        'total=${parsed.total}, sumber=${parsed.source}, '
        'brightness=${quality.brightness.toStringAsFixed(0)}, '
        'blur=${quality.blurScore.toStringAsFixed(1)}, '
        'noise=${quality.noiseScore.toStringAsFixed(1)}, '
        'rotated=${quality.rotationDegrees}°, '
        'stages=${quality.appliedStages.join(",")}',
        name: 'SmartReceipt.OCR',
      );

      return OcrScanResult(
        sourcePath: sourcePath,
        quality: quality,
        raw: raw,
        parsed: parsed,
      );
    } finally {
      for (final String path in tempFiles) {
        try {
          File(path).deleteSync();
        } catch (_) {
          // Missing or already gone — nothing to clean up.
        }
      }
    }
  }

  Future<void> dispose() => _engine.dispose();

  /// True when the first pass clearly lost the receipt structure.
  bool _isWeak(ParsedReceipt parsed) {
    if (parsed.items.isEmpty) {
      return true;
    }
    // A receipt without a printed total, or one whose items do not reconcile
    // with it, is a good candidate for a second look. The check is shared with
    // the parser so tax and discounts are handled the same way in both places.
    return !ReceiptParser.reconciles(parsed);
  }

  /// Retries OCR on better-prepared variants of the image and keeps the best
  /// reading. Each attempt is best-effort: a failure leaves the previous result
  /// in place rather than failing the scan.
  Future<ParsedReceipt> _retryOcr({
    required ImageQualityReport quality,
    required Directory dir,
    required OcrRawResult raw,
    required ParsedReceipt parsed,
    required List<String> tempFiles,
    required void Function(OcrRawResult) onRaw,
  }) async {
    final int stamp = DateTime.now().millisecondsSinceEpoch;
    ParsedReceipt best = parsed;
    OcrRawResult bestRaw = raw;

    // Reads [path], keeps the reading when it beats the current best, and
    // returns the raw result so callers can reuse it (ML Kit is
    // deterministic per image, so the same file is never read twice).
    Future<OcrRawResult> attempt(String path) async {
      final OcrRawResult retryRaw =
          correctOcrText(await _engine.recognize(path));
      final ParsedReceipt retryParsed = _parser.parse(retryRaw);
      if (candidateBeats(
        candidateScore: ReceiptParser.scoreOf(retryParsed),
        candidateConfidence: retryRaw.averageConfidence,
        bestScore: ReceiptParser.scoreOf(best),
        bestConfidence: bestRaw.averageConfidence,
      )) {
        best = retryParsed;
        bestRaw = retryRaw;
      }
      return retryRaw;
    }

    // 1. Perspective correction — crop the receipt out of the surrounding frame
    //    and correct any projective distortion. This runs first so subsequent
    //    strategies operate on the tightest possible content region.
    try {
      final String perspPath = '${dir.path}/ocr_persp_$stamp.jpg';
      final String result = await _preprocessor.preparePerspectiveCorrected(
        preparedPath: quality.detectionPath,
        outputPath: perspPath,
      );
      tempFiles.add(perspPath);
      if (result == perspPath) {
        await attempt(perspPath);
      }
    } catch (_) {
      // Ignore and continue.
    }

    // 2. Crop to the region that actually contains content. This is what fixes
    //    a gallery photo where the receipt occupies a corner of the frame: the
    //    crop is scaled up, so the characters get more pixels than a re-read of
    //    the full frame could ever give them.
    //
    //    Paper bounds are preferred over ink bounds: on a photo taken on a desk
    //    the keyboard is darker and larger than the print, so an ink-based box
    //    swallows it. Ink bounds remain the fallback for tightly framed shots
    //    where the paper fills the frame. OCR text bounds are the last resort,
    //    since the first pass is exactly what failed.
    ImageRegion? region;
    try {
      region = await _preprocessor.detectPaperBounds(quality.detectionPath);
    } catch (_) {
      region = null;
    }
    if (region == null) {
      try {
        region = await _preprocessor.detectInkBounds(quality.detectionPath);
      } catch (_) {
        region = null;
      }
    }
    region ??= _textBounds(raw);

    if (region != null) {
      final double imageArea = quality.width * quality.height.toDouble();
      final double regionArea = region.width * region.height;
      if (imageArea > 0 && regionArea / imageArea < 0.9) {
        try {
          final String cropPath = '${dir.path}/ocr_crop_$stamp.jpg';
          await _preprocessor.prepareCrop(
            preparedPath: quality.preparedPath,
            outputPath: cropPath,
            left: region.left,
            top: region.top,
            right: region.right,
            bottom: region.bottom,
          );
          tempFiles.add(cropPath);
          await attempt(cropPath);

          // Deskew after the crop: on the full frame the projection profile is
          // contaminated by table edges and the frame border. On the cropped
          // receipt only text lines contribute, so the estimate is cleaner.
          if (_preprocessor.config.deskewAfterCrop) {
            try {
              final String deskewPath = '${dir.path}/ocr_deskew_$stamp.jpg';
              final String result = await _preprocessor.prepareDeskewed(
                preparedPath: cropPath,
                outputPath: deskewPath,
              );
              if (result == deskewPath) {
                tempFiles.add(deskewPath);
                await attempt(deskewPath);
              }
            } catch (_) {
              // Best effort: keep the cropped reading.
            }
          }
        } catch (_) {
          // Ignore and continue with the other strategies.
        }
      }
    }

    // 3. Local binarisation, for faded thermal print and uneven lighting.
    OcrRawResult? binaryRaw;
    if (_isWeak(best)) {
      try {
        final String binaryPath = '${dir.path}/ocr_binary_$stamp.jpg';
        await _preprocessor.prepareBinarized(
          preparedPath: quality.preparedPath,
          outputPath: binaryPath,
        );
        tempFiles.add(binaryPath);
        // Kept for the amount vote below, not only for the score competition.
        binaryRaw = await attempt(binaryPath);
      } catch (_) {
        // Ignore.
      }
    }

    // 4. Amount voting across same-resolution variants (original + binarized
    //    + sharpened). A digit read consistently by >=2 variants is stronger
    //    evidence than any single pass, so a faded amount that one variant
    //    drops is recovered from the others. The combined result competes
    //    like any other candidate -- it can never force a worse reading.
    try {
      final String sharpenedPath = '${dir.path}/ocr_sharpened_$stamp.jpg';
      final String sharpenedResult = await _preprocessor.prepareSharpened(
        preparedPath: quality.preparedPath,
        outputPath: sharpenedPath,
      );
      tempFiles.add(sharpenedPath);

      final List<OcrRawResult> variants = <OcrRawResult>[];
      if (sharpenedResult == sharpenedPath) {
        variants.add(correctOcrText(await _engine.recognize(sharpenedPath)));
      }
      OcrRawResult? binarized = binaryRaw;
      if (binarized == null) {
        // Strategy 3 skipped it (a prior candidate already looked strong):
        // run it here so the vote still has three same-resolution readings.
        final String binaryPath = '${dir.path}/ocr_binary_vote_$stamp.jpg';
        await _preprocessor.prepareBinarized(
          preparedPath: quality.preparedPath,
          outputPath: binaryPath,
        );
        tempFiles.add(binaryPath);
        binarized = correctOcrText(await _engine.recognize(binaryPath));
      }
      variants.add(binarized);

      final OcrRawResult voted = combineAmountVotes(raw, variants);
      final ParsedReceipt votedParsed = _parser.parse(voted);
      if (candidateBeats(
        candidateScore: ReceiptParser.scoreOf(votedParsed),
        candidateConfidence: voted.averageConfidence,
        bestScore: ReceiptParser.scoreOf(best),
        bestConfidence: bestRaw.averageConfidence,
      )) {
        best = votedParsed;
        bestRaw = voted;
      }
    } catch (_) {
      // Voting is best-effort: keep the best reading found so far.
    }

    onRaw(bestRaw);
    return best;
  }

  /// Bounding box of the recognized text. Used only as a fallback when pixel
  /// based ink detection cannot produce a region.
  ImageRegion? _textBounds(OcrRawResult raw) {
    if (raw.lines.isEmpty) {
      return null;
    }
    double left = double.infinity;
    double top = double.infinity;
    double right = 0;
    double bottom = 0;
    for (final OcrLine line in raw.lines) {
      left = math.min(left, line.left);
      top = math.min(top, line.top);
      right = math.max(right, line.right);
      bottom = math.max(bottom, line.bottom);
    }
    if (right <= left || bottom <= top) {
      return null;
    }
    return ImageRegion(left, top, right, bottom);
  }
}
