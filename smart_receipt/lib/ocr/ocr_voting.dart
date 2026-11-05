// Per-line amount voting across OCR readings of the same image.
//
// When a scan looks weak, the pipeline re-reads the prepared image in
// same-resolution variants (binarised, sharpened). The variants disagree on
// exactly the characters that are hard to read — the digits of faded thermal
// print. A digit that is read the same way by two or more readings is far
// more trustworthy than one reading's guess, so for amount lines we keep the
// majority reading and fall back to the primary reading whenever the variants
// do not agree.
//
// Voting is deliberately narrow:
//
//   - It only ever touches lines whose digit-bearing tokens look like amounts
//     (label words such as `TOTAL` or product names are never rewritten).
//   - The primary reading always wins ties and unanimous reads, so voting can
//     never produce a reading that is worse than the one the pipeline already
//     had.
//   - It works on normalised values: ML Kit mangles digits into lookalike
//     letters (`O`, `l`), and `29.0OO` is the same amount as `29.000`. The
//     corrector has already run on every variant before the vote, so any
//     adopted line is corrected text — voting only swaps between readings
//     that are each already corrected.
import 'dart:math' as math;

import 'ocr_raw_text.dart';

/// IOU of two bounding boxes.
///
/// Lines from the same receipt image at the same resolution sit at almost the
/// same place, so overlap is the reliable link between one variant's line and
/// the primary's. `0.6` tolerates a few pixels of detector jitter without
/// merging two different rows (a 10 px row shifted by 6 px already scores
/// 0.25).
bool linesOverlap(OcrLine a, OcrLine b, {double threshold = 0.6}) {
  final double iw =
      math.max(0.0, math.min(a.right, b.right) - math.max(a.left, b.left));
  final double ih =
      math.max(0.0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top));
  final double inter = iw * ih;
  final double areaA = (a.right - a.left) * (a.bottom - a.top);
  final double areaB = (b.right - b.left) * (b.bottom - b.top);
  final double union = areaA + areaB - inter;
  if (union <= 0) {
    return false;
  }
  return inter / union >= threshold;
}

/// Letters that OCR substitutes for digits in amount fields. Mirrors the
/// corrector's map so both layers agree on what `29.0OO` means.
const Map<String, String> _letterToDigit = <String, String>{
  'O': '0',
  'o': '0',
  'l': '1',
  'I': '1',
  'i': '1',
  'S': '5',
  's': '5',
  'B': '8',
  'Z': '2',
  'z': '2',
  'G': '6',
  'g': '6',
};

/// Normalised value of the digit-bearing part of a line, or `''` when the
/// line carries no amount.
///
/// Tokens without a digit (`TOTAL`, `INDOMIE`) are labels and skipped; every
/// token that does contain a digit must reduce to a clean `[\d.,]+` string or
/// the line is not an amount line at all. Pack-size tokens are *not* rejected
/// the way the corrector's `_isPackSize` does: `600ML` reduces to `600`
/// (letters are substituted then stripped), so a line with a pack size still
/// counts as an amount line and the pack digits join the vote key. That is
/// deliberately conservative — it can only veto a change, never adopt a wrong
/// one, because the same token is read the same way in every variant.
String _amountKey(OcrLine line) {
  final List<String> tokens = line.text.trim().split(RegExp(r'\s+'));
  final List<String> keys = <String>[];
  for (final String token in tokens) {
    if (!RegExp(r'[0-9]').hasMatch(token)) {
      continue;
    }
    String t = token
        .replaceAll(RegExp(r'^[Rr][Pp]\.?\s*'), '')
        .replaceAll(RegExp(r'^[(]'), '')
        .replaceAll(RegExp(r'[)]+$'), '');
    t = t.split('').map((String ch) => _letterToDigit[ch] ?? ch).join();
    final String digits = t.toLowerCase().replaceAll(RegExp(r'[^0-9.,]'), '');
    if (digits.isEmpty || !RegExp(r'^[\d.,]+$').hasMatch(digits)) {
      return '';
    }
    keys.add(digits);
  }
  return keys.join('_');
}

bool _isAmountLine(OcrLine line) => _amountKey(line).isNotEmpty;

/// Votes per amount line across [variants]; the first variant is the primary
/// reading and wins every tie.
///
/// Returns a new [OcrRawResult] whose lines are either the primary lines
/// (unchanged) or, for an amount line where a strict majority of the readings
/// agree on a different value, the matched line from the variant holding that
/// majority — geometry and confidence included, since all variants share the
/// primary's resolution and coordinate space.
OcrRawResult voteAmounts(List<OcrRawResult> variants) {
  if (variants.isEmpty) {
    return const OcrRawResult.empty();
  }
  final OcrRawResult primary = variants.first;
  if (variants.length == 1) {
    return primary;
  }

  // matches[i][v] = the line of variant v that overlaps primary line i, or
  // null. One match per variant is enough: same image, same resolution.
  final List<List<OcrLine?>> matches = <List<OcrLine?>>[
    for (int i = 0; i < primary.lines.length; i++)
      <OcrLine?>[
        null,
        for (int v = 1; v < variants.length; v++)
          _firstOverlap(primary.lines[i], variants[v].lines),
      ],
  ];

  final List<OcrLine> out = <OcrLine>[];
  for (int i = 0; i < primary.lines.length; i++) {
    OcrLine chosen = primary.lines[i];
    final String primaryKey = _amountKey(chosen);
    if (primaryKey.isNotEmpty) {
      final Map<String, int> votes = <String, int>{primaryKey: 1};
      for (int v = 1; v < variants.length; v++) {
        final OcrLine? match = matches[i][v];
        if (match == null) {
          continue;
        }
        final String key = _amountKey(match);
        if (key.isNotEmpty) {
          votes[key] = (votes[key] ?? 0) + 1;
        }
      }
      // Strictly-more wins; a tie keeps the primary reading.
      String bestKey = primaryKey;
      int bestCount = votes[primaryKey]!;
      for (final MapEntry<String, int> entry in votes.entries) {
        if (entry.key == primaryKey) {
          continue;
        }
        if (entry.value > bestCount) {
          bestKey = entry.key;
          bestCount = entry.value;
        }
      }
      if (bestKey != primaryKey) {
        for (int v = 1; v < variants.length; v++) {
          final OcrLine? match = matches[i][v];
          if (match != null && _amountKey(match) == bestKey) {
            chosen = match;
            break;
          }
        }
      }
    }
    out.add(chosen);
  }

  return OcrRawResult(
    lines: out,
    fullText: out.map((OcrLine l) => l.text).join('\n'),
  );
}

OcrLine? _firstOverlap(OcrLine anchor, List<OcrLine> candidates) {
  for (final OcrLine candidate in candidates) {
    if (linesOverlap(anchor, candidate)) {
      return candidate;
    }
  }
  return null;
}
