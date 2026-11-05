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

/// Chooses the better of two OCR candidate parses.
///
/// The parser's structural score ([ReceiptParser.scoreOf]) is authoritative;
/// per-line confidence from ML Kit only breaks an exact tie, and only when
/// both readings actually report it. iOS never reports confidence (it comes
/// back `null`), so on that platform this reduces to the plain score
/// comparison — the confidence layer can only help, never hurt, and the
/// existing reading always wins a dead heat.
///
/// Returns `1` when [a] is at least as good as [b], `2` when [b] is.
int pickBetterResult(
  ParsedReceipt a,
  double? confidenceA,
  ParsedReceipt b,
  double? confidenceB,
) {
  final int scoreA = ReceiptParser.scoreOf(a);
  final int scoreB = ReceiptParser.scoreOf(b);
  if (scoreA != scoreB) {
    return scoreA > scoreB ? 1 : 2;
  }
  if (confidenceA != null &&
      confidenceB != null &&
      confidenceB > confidenceA) {
    return 2;
  }
  return 1;
}

/// Pipeline stages, surfaced so the UI can show real progress.
enum OcrStage { preprocessing, recognizing, parsing, done }

/// Orchestrates the full pipeline:
/// capture → preprocess (rotation/blur/low-light) → ML Kit OCR → parse.
class OcrService {
  OcrService({OcrEngine? engine, ImagePreprocessor? preprocessor, ReceiptParser? parser})
      : _engine = engine ?? MlKitOcrEngine(),
        _preprocessor = preprocessor ?? ImagePreprocessor(),
        _parser = parser ?? ReceiptParser();

  final OcrEngine _engine;
  final ImagePreprocessor _preprocessor;
  final ReceiptParser _parser;

  Future<OcrScanResult> process(
    String sourcePath, {
    void Function(OcrStage stage)? onStage,
  }) async {
    final Directory dir = await getTemporaryDirectory();
    final String preparedPath =
        '${dir.path}/ocr_prepared_${DateTime.now().millisecondsSinceEpoch}.jpg';

    onStage?.call(OcrStage.preprocessing);
    final ImageQualityReport quality;
    try {
      quality = await _preprocessor.prepare(
        sourcePath: sourcePath,
        outputPath: preparedPath,
      );
    } catch (e) {
      throw OcrFailure(
        'Gambar tidak dapat diproses.',
        hint: 'Pastikan file gambar valid lalu coba lagi.',
      );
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
        onRaw: (OcrRawResult value) => raw = value,
      );
    }

    if (raw.isEmpty) {
      bool paperFound = true;
      try {
        paperFound = await _preprocessor.containsReceiptPaper(quality.preparedPath);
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
      'rotated=${quality.rotationDegrees}°',
      name: 'SmartReceipt.OCR',
    );

    return OcrScanResult(
      sourcePath: sourcePath,
      quality: quality,
      raw: raw,
      parsed: parsed,
    );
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
    required void Function(OcrRawResult) onRaw,
  }) async {
    final int stamp = DateTime.now().millisecondsSinceEpoch;
    ParsedReceipt best = parsed;
    OcrRawResult bestRaw = raw;
    double? bestConf = raw.averageConfidence;

    /// Runs one retry on [path]. Returns the corrected raw so callers that
    /// need it later (amount voting reuses the binarised reading) can keep
    /// it instead of re-reading the same image.
    Future<OcrRawResult?> attempt(String path) async {
      final OcrRawResult retryRaw =
          correctOcrText(await _engine.recognize(path));
      final ParsedReceipt retryParsed = _parser.parse(retryRaw);
      if (pickBetterResult(
        best,
        bestConf,
        retryParsed,
        retryRaw.averageConfidence,
      ) == 2) {
        best = retryParsed;
        bestRaw = retryRaw;
        bestConf = retryRaw.averageConfidence;
      }
      return retryRaw;
    }

    // 1. Perspective correction — crop the receipt out of the surrounding frame
    //    and correct any projective distortion. This runs first so subsequent
    //    strategies operate on the tightest possible content region.
    try {
      final String perspPath = '${dir.path}/ocr_persp_$stamp.jpg';
      final String result = await _preprocessor.preparePerspectiveCorrected(
        preparedPath: quality.preparedPath,
        outputPath: perspPath,
      );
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
      region = await _preprocessor.detectPaperBounds(quality.preparedPath);
    } catch (_) {
      region = null;
    }
    if (region == null) {
      try {
        region = await _preprocessor.detectInkBounds(quality.preparedPath);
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
          await attempt(cropPath);
        } catch (_) {
          // Ignore and continue with the other strategies.
        }
      }
    }

    // 3. Local binarisation, for faded thermal print and uneven lighting.
    //    The corrected raw is kept: strategy 4 votes with it instead of
    //    preparing and re-reading the same image a second time.
    OcrRawResult? binaryRaw;
    if (_isWeak(best)) {
      try {
        final String binaryPath = '${dir.path}/ocr_binary_$stamp.jpg';
        final String written = await _preprocessor.prepareBinarized(
          preparedPath: quality.preparedPath,
          outputPath: binaryPath,
        );
        if (written == binaryPath) {
          binaryRaw = await attempt(binaryPath);
        }
      } catch (_) {
        // Ignore.
      }
    }

    // 4. Amount voting — re-read the prepared image in two more same-resolution
    //    variants (sharpened, binarised) and let a strict majority decide each
    //    amount line. This is the last strategy because it costs an extra OCR
    //    pass, so it only runs when the scan is still weak.
    //
    //    The vote is anchored on the FIRST-PASS reading, not on `best`: a crop
    //    or perspective winner lives in a different coordinate space that IoU
    //    matching cannot map, and a binarised winner would give the vote a
    //    built-in 2-of-3 majority for itself. All three readers below share
    //    the prepared image's resolution and coordinate space by construction.
    //
    //    A changed vote wins a score tie: a strict majority of readings backs
    //    the change, which the lone first-pass reading cannot claim. An
    //    unchanged vote or a worse-scoring vote leaves the existing best in
    //    place, so voting can never force a bad result.
    if (_isWeak(best)) {
      final List<OcrRawResult> votedVariants = <OcrRawResult>[raw];
      final String sharpenedPath = '${dir.path}/ocr_sharpened_$stamp.jpg';
      OcrRawResult? sharpenedRaw;
      try {
        final String written = await _preprocessor.prepareSharpened(
          preparedPath: quality.preparedPath,
          outputPath: sharpenedPath,
        );
        if (written == sharpenedPath) {
          sharpenedRaw = correctOcrText(await _engine.recognize(sharpenedPath));
        }
      } catch (_) {
        // Ignore; the vote simply has fewer readers.
      }
      if (sharpenedRaw != null) {
        votedVariants.add(sharpenedRaw);
      }
      OcrRawResult? voteBinaryRaw = binaryRaw;
      if (voteBinaryRaw == null) {
        // Strategy 3 did not run or produced nothing: read the binarised
        // variant the usual way rather than voting with two readers (a vote
        // that cannot possibly change anything).
        final String binaryPath = '${dir.path}/ocr_binary_$stamp.jpg';
        try {
          final String written = await _preprocessor.prepareBinarized(
            preparedPath: quality.preparedPath,
            outputPath: binaryPath,
          );
          if (written == binaryPath) {
            voteBinaryRaw = correctOcrText(await _engine.recognize(binaryPath));
          }
        } catch (_) {
          // Ignore; the vote simply has fewer readers.
        }
      }
      if (voteBinaryRaw != null) {
        votedVariants.add(voteBinaryRaw);
      }

      if (votedVariants.length >= 2) {
        try {
          final OcrRawResult votedRaw = voteAmounts(votedVariants);
          // voteAmounts preserves the primary's line count and order, so the
          // texts can be compared position by position.
          final bool changed = votedRaw.lines.asMap().entries
              .any((MapEntry<int, OcrLine> e) =>
                  e.value.text != raw.lines[e.key].text);
          final ParsedReceipt votedParsed = _parser.parse(votedRaw);
          final int votedScore = ReceiptParser.scoreOf(votedParsed);
          if (votedScore > ReceiptParser.scoreOf(best) ||
              (votedScore == ReceiptParser.scoreOf(best) && changed)) {
            best = votedParsed;
            bestRaw = votedRaw;
            bestConf = votedRaw.averageConfidence;
          }
        } catch (_) {
          // A failure here must not take down a scan that already has a valid
          // result — the same best-effort contract as every other strategy.
        }
      }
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
