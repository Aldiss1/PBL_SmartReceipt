// Post-OCR text correction for Indonesian receipt lines.
//
// OCR engines frequently confuse visually similar characters, especially on
// small thermal-receipt fonts. This corrector applies context-aware fixes
// AFTER ML Kit has produced its raw text and BEFORE the receipt parser runs:
//
//   - In **price / amount positions** (right-side numbers): letters that look
//     like digits are replaced by the digit they resemble — `O`→`0`, `l`→`1`,
//     `I`→`1`, `S`→`5`, `B`→`8`, `Z`→`2`, `G`→`6`.
//
//   - In **quantity multiplier tokens** (`1x`, `2x`, `Ix`, `lx`): OCR misreads
//     of `1x` as `Ix` or `lx` are restored to `1 x` so they are never mistaken
//     for a short product name.
//
//   - In **product-name positions** (left-side text): digits that look like
//     letters are replaced by the letter they resemble — `0`→`O`, `1`→`I`,
//     `5`→`S`, `8`→`B` — but only when the surrounding characters are letters,
//     so actual numbers embedded in product codes (`MILD 16`, `AQUA 600`) are
//     left alone.
//
//   - **Known receipt keywords** (`TOTAL`, `TUNAI`, `SUBTOTAL`, etc.) are
//     corrected via a lookup table regardless of position, because the parser
//     relies on them to find totals and payment methods.
//
//   - **Amount formatting** is normalised: comma-as-decimal is converted to
//     comma-as-thousands-separator so the parser's amount regex matches
//     consistently.
import 'ocr_raw_text.dart';

/// Applies post-OCR character correction to every line in [raw] and returns a
/// new [OcrRawResult] with the corrected text.
///
/// The original geometry (bounding boxes) is preserved unchanged; only the
/// text content is altered.
OcrRawResult correctOcrText(OcrRawResult raw) {
  if (raw.isEmpty) {
    return raw;
  }

  final List<OcrLine> corrected = <OcrLine>[
    for (final OcrLine line in raw.lines)
      OcrLine(
        text: _correctLine(line.text),
        left: line.left,
        top: line.top,
        right: line.right,
        bottom: line.bottom,
        // The confidence belongs to the source line, not to its spelling:
        // correcting characters does not make the read any more reliable, and
        // dropping the score would silently disable every confidence-based
        // review flag downstream.
        confidence: line.confidence,
      ),
  ];

  final String correctedFull =
      corrected.map((OcrLine l) => l.text).join('\n');

  return OcrRawResult(lines: corrected, fullText: correctedFull);
}

// ---------------------------------------------------------------------------
// Per-line correction
// ---------------------------------------------------------------------------

String _correctLine(String line) {
  String t = line.trim();
  if (t.isEmpty) {
    return line;
  }

  // 1. Fix known receipt keywords first — these are unambiguous regardless of
  //    position and help the parser find totals and payment labels.
  t = _fixKeywords(t);

  // 1b. Rejoin a pack size that OCR split across tokens (`17 OML` for `170ML`,
  //     `600 ML` for `600ML`). This must happen before the line is split into a
  //     name and a numbers column: `S` and `G` on their own count as amounts,
  //     so `250 S` would otherwise land in the numbers and lose its unit.
  t = _joinSplitPackSizes(t);

  // 2. Split the line into a leading text part and a trailing numeric part.
  //    The split must happen AFTER keyword fixes so that `T0TAL` → `TOTAL`
  //    before we decide whether `TOTAL` is a name or a label.
  final _LineParts parts = _splitLine(t);
  final String name = _fixNamePart(parts.name);
  final String numbers = _fixAmountPart(parts.numbers);

  if (numbers.isEmpty) {
    return name.trimRight();
  }
  if (name.trim().isEmpty) {
    return numbers.trim();
  }
  return '$name  ${numbers.trim()}'.trimRight();
}

// ---------------------------------------------------------------------------
// Keyword correction
// ---------------------------------------------------------------------------

/// Common receipt keywords that OCR mangles.  The keys use a regex so one
/// entry covers several OCR variants (`T0TAL`, `T0TAl`, `T0lAL`, …).
final List<_KeywordFix> _keywordFixes = <_KeywordFix>[
  // Longer patterns first so they are not partially consumed by shorter ones.
  _KeywordFix(RegExp(r'\bGRAND\s*T[O0]TA[LI1i]\b', caseSensitive: false), 'GRAND TOTAL'),
  // `SUB TOTAL` is often split by the recognizer into `Sub Tota l`, so the
  // spaces are allowed between every letter of the last word.
  _KeywordFix(RegExp(r'\bSUB\s*T[O0]T\s*A\s*L\b', caseSensitive: false), 'SUB TOTAL'),
  // `TOTAL` loses its final letter to the period on faded receipts: `TOTA.`
  _KeywordFix(RegExp(r'\bT[O0]TA\b', caseSensitive: false), 'TOTAL'),
  // `TOTAL ITEM` whose last word is mangled (`Iter`, `Itern`, `Iten`); the
  // longer pattern must come before the bare `TOTAL` fix.
  _KeywordFix(
    RegExp(r'\bT[O0]TA[LI1i]\s+[I1l]te(?:m|rn|r|n)\b', caseSensitive: false),
    'TOTAL ITEM',
  ),
  // `PB1` (pajak restoran) is printed tight, but OCR separates the digits.
  _KeywordFix(RegExp(r'\bPB\s*1\b', caseSensitive: false), 'PB1'),
  _KeywordFix(RegExp(r'\bSUBT[O0]TA[LI1i]\b', caseSensitive: false), 'SUBTOTAL'),
  _KeywordFix(RegExp(r'\bSUB\s*T[O0]TA[LI1i]\b', caseSensitive: false), 'SUB TOTAL'),
  _KeywordFix(RegExp(r'\bT[O0]TA[LI1i]\b', caseSensitive: false), 'TOTAL'),
  _KeywordFix(RegExp(r'\bTUNA[lI1]\b', caseSensitive: false), 'TUNAI'),
  // `KEMBALIAN` split by the recognizer (`KEMBALI AN`) and `M` misread as `R`.
  // The split form must be fixed before the bare `KEMBALI` one.
  _KeywordFix(
    RegExp(r'\bKE(?:M|R)[B8]A[LI1i]{2}\s*AN\b', caseSensitive: false),
    'KEMBALIAN',
  ),
  _KeywordFix(RegExp(r'\bKE(?:M|R)[B8]A[LI1i]{2}\b', caseSensitive: false), 'KEMBALI'),
  _KeywordFix(RegExp(r'\bD[lI1]SK[O0]N\b', caseSensitive: false), 'DISKON'),
  // `DISC` whose I is misread as 0/1 or O misread as 0 (`0isC`, `DlSC`).
  // Trailing space keeps the amount that follows separated.
  _KeywordFix(
    RegExp(r'\b[D0O][lI1i]SC\.?(?=\s|$|[-+(]|\d)', caseSensitive: false),
    'DISC ',
  ),
  _KeywordFix(RegExp(r'\bJUMLAH\b', caseSensitive: false), 'JUMLAH'),
  _KeywordFix(RegExp(r'\bPEMBAYARAN\b', caseSensitive: false), 'PEMBAYARAN'),
  _KeywordFix(RegExp(r'\bBELANJA\b', caseSensitive: false), 'BELANJA'),
  _KeywordFix(RegExp(r'\bSTRUK\b', caseSensitive: false), 'STRUK'),
  _KeywordFix(RegExp(r'\bKAS[lI1]R\b', caseSensitive: false), 'KASIR'),
  _KeywordFix(RegExp(r'\bTANGGAL\b', caseSensitive: false), 'TANGGAL'),
  _KeywordFix(RegExp(r'\bQR[lI1]S\b', caseSensitive: false), 'QRIS'),
  _KeywordFix(RegExp(r'\bINV[O0][lI1]CE\b', caseSensitive: false), 'INVOICE'),
  _KeywordFix(RegExp(r'\bN[O0]TA\b', caseSensitive: false), 'NOTA'),
  // Currency prefix normalisation.
  _KeywordFix(RegExp(r'\bRp\.?\s*', caseSensitive: false), 'Rp '),
];

String _fixKeywords(String text) {
  String t = text;
  for (final _KeywordFix fix in _keywordFixes) {
    t = t.replaceAll(fix.pattern, fix.replacement);
  }
  return t;
}

class _KeywordFix {
  const _KeywordFix(this.pattern, this.replacement);
  final Pattern pattern;
  final String replacement;
}

// ---------------------------------------------------------------------------
// Line splitting
// ---------------------------------------------------------------------------

/// Matches attached quantity+multiplier tokens such as `1x`, `2x`, `10x`,
/// `x1`, `@8.500`, and OCR misreads like `Ix`, `lx`, `lX`, `IX`.
final RegExp _qtyMultiplierSuffix =
    RegExp(r'^([0-9IlOoSsBbZzGg]{1,3})[xX*]$');
final RegExp _qtyMultiplierPrefix =
    RegExp(r'^[xX*]([0-9IlOoSsBbZzGg]{1,3})$');
final RegExp _attachedUnitPrice =
    RegExp(r'^@([0-9IlOoSsBbZzGg.,]+)$');

bool _isQuantityMultiplier(String token) {
  final String t = token.trim();
  return _qtyMultiplierSuffix.hasMatch(t) ||
      _qtyMultiplierPrefix.hasMatch(t) ||
      _attachedUnitPrice.hasMatch(t);
}

/// Splits a receipt line into its left (name/label) part and its right
/// (numeric) part.
///
/// Strategy: scan tokens from the RIGHT. While the rightmost token looks like
/// a printed amount, a multiplier (`x`, `@`), or an attached quantity
/// multiplier (`1x`, `Ix`, `lx`, `@2.000`), it belongs to the numeric block.
/// Everything to the left is the name.
_LineParts _splitLine(String line) {
  final List<String> tokens = line.split(RegExp(r'\s+'));
  if (tokens.isEmpty) {
    return _LineParts(name: line, numbers: '');
  }

  int cut = tokens.length;
  while (cut > 0) {
    final String tok = tokens[cut - 1];
    if (_looksLikeAmount(tok) ||
        _isMultiplier(tok) ||
        _isQuantityMultiplier(tok)) {
      cut--;
    } else {
      break;
    }
  }

  // If EVERYTHING looks like numbers, treat the whole thing as numbers.
  if (cut == 0) {
    return _LineParts(name: '', numbers: line);
  }

  final String name = tokens.sublist(0, cut).join(' ');
  final String numbers =
      cut < tokens.length ? tokens.sublist(cut).join(' ') : '';
  return _LineParts(name: name, numbers: numbers);
}

/// A pack size such as `85G`, `250S`, `1L` or `600ML` sits at the end of a
/// product name and must never be mistaken for an amount.
///
/// `_looksLikeAmount` substitutes OCR letter-for-digit lookalikes, which turns
/// `85G` into `856` and `250S` into `2505`. That is where the mangled product
/// names on real receipts came from — not from the recogniser.
final RegExp _packSize = RegExp(
  r'^\d+(?:[.,]\d+)?(?:g|gr|kg|ml|l|s|pcs|lbr|lembar|sheet)$',
  caseSensitive: false,
);

bool _isPackSize(String token) => _packSize.hasMatch(token.trim());

/// Returns true when [token] is a printed amount — possibly containing OCR
/// letter-substitutions like `O` for `0` or `l` for `1`.
///
/// Accepts:
///   - Pure digit strings: `3500`, `15000`
///   - Thousands-separated: `3.500`, `15,000`, `3.S00`, `1O.OOO`
///   - With `Rp` prefix: `Rp3.500`, `Rp 10.000`
///   - With parentheses: `(1.300)`
///   - Tokens where the majority of non-separator characters are digits or
///     common OCR letter-substitutes for digits (O, l, I, S, B, Z, G).
///
/// Rejects pack sizes: `85G` and `250S` are part of a product name.
bool _looksLikeAmount(String token) {
  if (_isPackSize(token)) {
    return false;
  }
  String t = token
      .replaceAll(RegExp(r'^[Rr][Pp]\.?\s*'), '')
      .replaceAll(RegExp(r'^[(]'), '')
      // Discount amounts arrive glued to their label with a minus sign
      // (`Disc.-4,800`), so a leading `-` is part of the amount.
      .replaceAll(RegExp(r'^[-]'), '')
      .replaceAll(RegExp(r'[),;:]+$'), '');

  if (t.isEmpty) {
    return false;
  }

  // Replace known OCR digit-substitutes before checking pattern.
  final String normalized = t
      .replaceAll('O', '0')
      .replaceAll('o', '0')
      .replaceAll('l', '1')
      .replaceAll('I', '1')
      .replaceAll('S', '5')
      .replaceAll('B', '8')
      .replaceAll('Z', '2')
      .replaceAll('G', '6');

  return RegExp(r'^\d[\d.,]*$').hasMatch(normalized) && normalized.isNotEmpty;
}

bool _isMultiplier(String token) {
  return token == 'x' || token == 'X' || token == '*' || token == '@';
}

class _LineParts {
  const _LineParts({required this.name, required this.numbers});
  final String name;
  final String numbers;
}

// ---------------------------------------------------------------------------
// Name-part correction  (digits → letters when surrounded by letters)
// ---------------------------------------------------------------------------

/// In a product name, a digit that sits BETWEEN two letters is very likely an
/// OCR error (e.g. `SAB0N` → `SABON`, `1NDOMIE` → `INDOMIE`).
///
/// The rule: substitute only when BOTH neighbours are letters, OR the digit is
/// at a word boundary (start/end of a word, including next to a space) and the
/// adjacent character is a letter. This keeps `600ML` intact (`6` and `M` flank
/// the `0` but `6` is a digit so no substitution on that position) and it also
/// repairs `SOT0 MEDAN` → `SOTO MEDAN`, which the string-edge-only rule missed.
///
/// Digits inside a pack size (`1L`, `1KG`, `2PCS`, `170ML`) are exempt: there
/// the number is part of the printed size, not a misread letter. Without that
/// exemption `1L` became `IL`, `1KG` became `IKG`, and `2PCS` became `ZPCS`,
/// which lost real item names on every receipt that printed them.
String _fixNamePart(String name) {
  if (name.isEmpty) {
    return name;
  }
  bool isLetter(int i) =>
      i >= 0 && i < name.length && RegExp(r'[A-Za-z]').hasMatch(name[i]);
  bool isBoundary(int i) => i < 0 || i >= name.length || name[i] == ' ';

  // Never turn a standalone `1x` / `2x` token into `Ix` / `Zx`.
  if (_isQuantityMultiplier(name.trim())) {
    return _fixAmountPart(name);
  }
  final List<bool> inPackSize = _packSizeMask(name);
  final StringBuffer buf = StringBuffer();
  for (int i = 0; i < name.length; i++) {
    final String ch = name[i];
    final String? fix = _digitToLetter[ch];
    if (fix != null && !inPackSize[i]) {
      final bool prevLetter = isLetter(i - 1);
      final bool nextLetter = isLetter(i + 1);
      // Do not turn `1x` at the start of a string into `Ix`.
      if (i == 0 &&
          i + 1 < name.length &&
          (name[i + 1] == 'x' || name[i + 1] == 'X') &&
          (i + 2 == name.length || name[i + 2] == ' ')) {
        buf.write(ch);
        continue;
      }
      // Require both sides to be letters unless the digit touches a word
      // edge, where the missing side cannot be a letter.
      final bool shouldFix = (prevLetter && nextLetter) ||
          (isBoundary(i - 1) && nextLetter) ||
          (isBoundary(i + 1) && prevLetter);
      if (shouldFix) {
        buf.write(fix);
        continue;
      }
    }
    buf.write(ch);
  }
  return _repairUnitLetters(buf.toString());
}

/// Marks every character that belongs to a pack-size token such as `1L`, `1KG`,
/// `2PCS`, `170ML`, `250S` or `85G`.
///
/// The unit list mirrors [_packSize] so a token means the same thing here as it
/// does when deciding whether something is an amount.
List<bool> _packSizeMask(String name) {
  final List<bool> mask = List<bool>.filled(name.length, false);
  for (final RegExpMatch match in _packSizeToken.allMatches(name)) {
    for (int i = match.start; i < match.end; i++) {
      mask[i] = true;
    }
  }
  return mask;
}

/// A whole pack-size token, anchored on word boundaries so `1L` matches inside
/// `SUSU UHT ULTRA 1L` but `1NDOMIE` does not.
final RegExp _packSizeToken = RegExp(
  r'\b\d+(?:[.,]\d+)?(?:g|gr|kg|ml|l|s|pcs|lbr|lembar|sheet)\b',
  caseSensitive: false,
);

/// Repairs a unit letter that OCR read as a lookalike: `65C` → `65G`.
///
/// Only a single-letter unit is considered, and only when the replacement is a
/// unit this pipeline recognises. Two-letter units are left alone because `cc`
/// is a legitimate unit and guessing at `600CC` would corrupt a correct reading.
String _repairUnitLetters(String name) {
  return name.replaceAllMapped(
    RegExp(r'\b(\d+)([A-Za-z])\b'),
    (Match match) {
      final String unit = match.group(2)!;
      final String? repaired = _unitLookalikes[unit.toUpperCase()];
      if (repaired == null) {
        return match.group(0)!;
      }
      final String candidate = '${match.group(1)}$repaired';
      return _isPackSize(candidate) ? candidate : match.group(0)!;
    },
  );
}

/// Unit letters that OCR confuses, mapped to the unit they stand for.
const Map<String, String> _unitLookalikes = <String, String>{
  'C': 'G', // `65C` for `65G`
};

/// Rejoins a pack size that OCR split across tokens: `17 OML` → `170ML`,
/// `600 ML` → `600ML`, `2 PCS` → `2PCS`.
///
/// Two things make a join safe. The unit must be a compact symbol (`g`, `ml`,
/// `pcs`, …) — `lembar` and `sheet` are words and keep their space. And any
/// leading letter in the unit token is turned back into the digit it resembles
/// (`OML` → `0ml`) before the whole token is re-checked as a pack size, so a
/// join never invents a size that was not printed.
///
/// Only the letter that sits before the unit is converted: running the whole
/// token through the amount corrector would turn `ML` into `M1`.
String _joinSplitPackSizes(String line) {
  return line.replaceAllMapped(_splitPackSize, (Match match) {
    final String number = match.group(1)!;
    final String? lookalike = match.group(2);
    final String unit = match.group(3)!;
    final String digits = lookalike == null ? '' : _lettersToDigits(lookalike);
    final String joined = '$number$digits$unit';
    return _isPackSize(joined) ? joined : match.group(0)!;
  });
}

/// A number, an optional OCR-misread digit, and a compact unit — separated by
/// spaces. Longer alternations come first so `ml` is not eaten by `m`-less `l`.
final RegExp _splitPackSize = RegExp(
  r'\b(\d{1,5})\s+([0OoIlSsBbZzGg])?((?:gr|kg|ml|pcs|lbr|g|l|s))\b',
  caseSensitive: false,
);

/// Digits that are visually similar to letters and frequently appear in
/// product names due to OCR misreads.
const Map<String, String> _digitToLetter = <String, String>{
  '0': 'O',
  '1': 'I',
  '5': 'S',
  '8': 'B',
  '6': 'G',
  '2': 'Z',
};

// ---------------------------------------------------------------------------
// Amount-part correction  (letters → digits in numeric fields)
// ---------------------------------------------------------------------------

/// In an amount token, any letter that looks like a digit is replaced by that
/// digit.  For example `1O.OOO` → `10.000`, `l5.000` → `15.000`, and attached
/// quantity multipliers like `1x` or `Ix` become `1 x`.
String _fixAmountPart(String numbers) {
  if (numbers.isEmpty) {
    return numbers;
  }
  final List<String> tokens = numbers.trim().split(RegExp(r'\s+'));
  final List<String> fixed = <String>[];
  for (final String token in tokens) {
    if (token.isEmpty) continue;
    if (_isMultiplier(token)) {
      fixed.add(token);
      continue;
    }
    final RegExpMatch? suffixMatch = _qtyMultiplierSuffix.firstMatch(token);
    if (suffixMatch != null) {
      final String qtyDigits = _lettersToDigits(suffixMatch.group(1)!);
      fixed.add('$qtyDigits x');
      continue;
    }
    final RegExpMatch? prefixMatch = _qtyMultiplierPrefix.firstMatch(token);
    if (prefixMatch != null) {
      final String qtyDigits = _lettersToDigits(prefixMatch.group(1)!);
      fixed.add('$qtyDigits x');
      continue;
    }
    final RegExpMatch? atMatch = _attachedUnitPrice.firstMatch(token);
    if (atMatch != null) {
      fixed.add('@ ${_fixAmountToken(atMatch.group(1)!)}');
      continue;
    }
    fixed.add(_fixAmountToken(token));
  }
  return fixed.isEmpty ? '' : fixed.join(' ');
}

String _lettersToDigits(String input) {
  final StringBuffer buf = StringBuffer();
  for (int i = 0; i < input.length; i++) {
    final String ch = input[i];
    buf.write(_letterToDigit[ch] ?? ch);
  }
  return buf.toString();
}

String _fixAmountToken(String token) {
  // Strip leading Rp prefix, minus sign, and surrounding punctuation before
  // checking. A leading `-` marks a discount amount and must survive.
  final bool hasRp = RegExp(r'^[Rr][Pp]\.?\s*').hasMatch(token);
  String inner = token.replaceAll(RegExp(r'^[Rr][Pp]\.?\s*'), '');
  final bool hasParen = inner.startsWith('(') && inner.endsWith(')');
  if (hasParen) {
    inner = inner.substring(1, inner.length - 1);
  }
  final bool hasMinus = inner.startsWith('-');
  if (hasMinus) {
    inner = inner.substring(1);
  }
  inner = inner.replaceAll(RegExp(r'[)]+$'), '');

  // If the inner part has no digit at all, it is not an amount — skip.
  if (!RegExp(r'\d').hasMatch(inner)) {
    return token;
  }

  String result = _normalizeThousandsSep(_lettersToDigits(inner));
  if (hasMinus) {
    result = '-$result';
  }

  if (hasRp) {
    return 'Rp $result';
  }
  return result;
}

/// Letters visually similar to digits, common in OCR output from amount fields.
const Map<String, String> _letterToDigit = <String, String>{
  'O': '0',
  'o': '0',
  'l': '1',
  'I': '1',
  'i': '1', // lowercase i in some fonts
  'S': '5',
  's': '5',
  'B': '8',
  'Z': '2',
  'z': '2',
  'G': '6',
  'g': '6',
  'T': '1', // rare but seen: capital T misread as 1 on faded receipts
};

/// Converts a comma-separated decimal (`10,000`) to a dot-separated one
/// (`10.000`) when the pattern clearly represents an Indonesian thousands
/// amount, not a decimal fraction.
///
/// Rule: if the string ends with `,NNN` or `,NN` where NNN ≥ 100, it is a
/// thousands separator, not a decimal point — replace the comma with a dot.
String _normalizeThousandsSep(String amount) {
  // `10,000` → `10.000`;  `10,500` → `10.500`
  // But `10,50` is ambiguous — leave it alone (the parser handles both).
  return amount.replaceAllMapped(
    RegExp(r'(\d),(\d{3})'),
    (Match m) => '${m.group(1)}.${m.group(2)}',
  );
}
