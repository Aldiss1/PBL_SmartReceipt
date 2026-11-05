/// Raw OCR output: the recognised lines with their on-image geometry plus the
/// concatenated text. Kept free of any plugin types so it can be parsed and
/// unit-tested without a device.
class OcrRawResult {
  const OcrRawResult({required this.lines, required this.fullText});

  const OcrRawResult.empty()
      : lines = const <OcrLine>[],
        fullText = '';

  final List<OcrLine> lines;
  final String fullText;

  bool get isEmpty => lines.isEmpty || fullText.trim().isEmpty;

  /// Number of recognised lines. Text quality is approximated from this when
  /// the engine does not report per-line confidence (see [averageConfidence]).
  int get lineCount => lines.length;

  /// Mean of the per-line confidences ML Kit reports (Android only; iOS
  /// yields `null`), over the lines that actually carry one. `null` when no
  /// line does, so callers must treat its absence as "no signal" rather than
  /// zero — a zero would look like "the engine is sure this is garbage".
  double? get averageConfidence {
    double sum = 0;
    int count = 0;
    for (final OcrLine line in lines) {
      final double? c = line.confidence;
      if (c == null) {
        continue;
      }
      sum += c;
      count++;
    }
    return count == 0 ? null : sum / count;
  }
}

/// One recognised line of text and its bounding box in image pixels.
class OcrLine {
  const OcrLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.confidence,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  /// ML Kit's per-line recognition confidence, `0..1`. `null` on iOS and
  /// wherever the engine does not report it; consumers must degrade to the
  /// confidence-free path when it is absent.
  final double? confidence;

  double get centerY => (top + bottom) / 2;

  @override
  String toString() => 'OcrLine("$text")';
}
