# OCR Confidence Voting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pulihkan jumlah uang (amount) yang hilang/salah di foto pudar lewat voting antar 3 varian gambar resolusi-sama (asli + binarisasi + sharpened), dengan confidence ML Kit sebagai tie-breaker — tanpa pernah lebih buruk dari perilaku sekarang.

**Architecture:** Fungsi voting murni (`ocr_voting.dart`, tanpa dependensi plugin) memadukan `OcrRawResult` dari beberapa pass OCR: baris dipasangkan per posisi (IoU box ≥ 0.6), dan amount yang dibaca konsisten oleh ≥2 dari 3 varian dikunci ke hasil utama. `OcrService._retryOcr` menjalankan pass tambahan (sharpened; binarized di-reuse) hanya saat parse lemah, lalu hasil voting ikut kompetisi `scoreOf` seperti kandidat lain — jadi voting tak pernah memaksa hasil yang lebih buruk.

**Tech Stack:** Flutter/Dart, `google_mlkit_text_recognition` 0.14.0, `package:google_mlkit_text_recognition` (sudah ada), `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-11-05-ocr-confidence-voting-design.md`

## Global Constraints

- Flutter/Dart, paket `google_mlkit_text_recognition` 0.14.0 (**tidak dinaikkan**).
- `confidence` & `angle` **null di iOS** → semua jalur baru harus no-op di sana (jangan pernah melempar, jangan mengubah pilihan saat confidence null).
- Waktu tambahan **hanya saat struk lemah** (`_isWeak`): maks **+2 pass OCR** pada kasus itu saja; struk yang sudah terbaca baik tidak boleh bertambah lambat.
- Voting **tidak menyentuh nama produk** — hanya amount (korektor teks sudah menangani nama).
- Perilaku **tidak pernah lebih buruk dari sekarang**: hasil voting hanya menang lewat `scoreOf` (atau tie-break confidence saat skor persis sama).
- Gaya kode mengikuti file yang ada: komentar bahasa Inggris, doc-comment menjelaskan *kenapa*, `final` di mana-mana, constructor `const` bila memungkinkan.
- Sifat deterministik: ML Kit on-device deterministik per gambar — jangan pernah meng-OCR dua kali gambar yang sama.
- Setiap file JPEG baru yang ditulis `OcrService.process` **wajib** didaftarkan ke daftar `tempFiles` (dihapus di `finally` — lihat commit 1be8022).

## Review Focus

1. **iOS (confidence null di semua baris)** → tie-break tak pernah menang; pipeline identik dengan hari ini. — Dipin di Task 1 (test `averageConfidence` semua null) dan Task 3 (test `candidateBeats` dengan confidence null).
2. **Pass sharpened gagal** (decode gagal / file hilang) → scan tetap jalan dengan 2 varian, tidak crash. — Dipin di Task 3 (test voting dengan 2 varian). try/catch orkestrasinya di Task 4 (device-only).
3. **Amount beda pemisah antar varian** (`154.000` vs `154,000` vs `154000`) → dianggap nilai sama; string persis primary dipertahankan saat primary termasuk yang setuju. — Dipin di Task 3.
4. **Baris varian tanpa amount terbaca** (amount hilang, atau suffix seperti `85G`) → dihitung "tak ada bacaan", bukan beda bacaan. — Dipin di Task 3.
5. **Struk kuat (non-lemah)** → nol pass tambahan, nol perubahan perilaku. — Device-only: set dev di harness (Task 5) berisi struk yang sudah terbaca baik; unit: `_isWeak` tidak diubah.

## File Structure

| File | Tanggung jawab | Aksi |
|---|---|---|
| `smart_receipt/lib/ocr/ocr_raw_text.dart` | Tipe data raw OCR bebas plugin | Modify: `OcrLine.confidence`, `OcrRawResult.averageConfidence` |
| `smart_receipt/lib/ocr/ocr_engine.dart` | Wrapper ML Kit | Modify: teruskan `line.confidence` |
| `smart_receipt/lib/ocr/image_quality.dart` | Pra-pemrosesan gambar | Modify: kembalikan `prepareSharpened` (dihapus di d76be49, menunggu fitur ini) |
| `smart_receipt/lib/ocr/ocr_voting.dart` | **Baru.** Voting amount murni + pembanding kandidat | Create |
| `smart_receipt/lib/ocr/ocr_service.dart` | Orkestrasi pipeline | Modify: kaitkan voting di `_retryOcr` |
| `smart_receipt/test/ocr_voting_test.dart` | Unit test voting + `candidateBeats` + `averageConfidence` | Create |
| `smart_receipt/OCR_TESTING.md` | Dokumen hasil pengukuran | Modify: hasil before/after (Task 5) |

---

### Task 1: Field `confidence` + `averageConfidence`

**Files:**
- Modify: `smart_receipt/lib/ocr/ocr_raw_text.dart`
- Modify: `smart_receipt/lib/ocr/ocr_engine.dart` (`_toRawResult`, ±baris 70-78)
- Test: `smart_receipt/test/ocr_voting_test.dart` (dibuat di sini, dikembangkan di Task 3)

**Interfaces:**
- Produces:
  - `OcrLine({required String text, required double left, required double top, required double right, required double bottom, double? confidence})` — parameter baru **opsional** (default null), jadi semua call site lama tak berubah.
  - `OcrRawResult.averageConfidence` → `double?` — rata-rata confidence baris yang non-null; `null` bila tak satu pun yang punya.

- [ ] **Step 1: Tulis test yang gagal** di `test/ocr_voting_test.dart`

```dart
test('averageConfidence averages only non-null lines', () {
  final r = OcrRawResult(lines: <OcrLine>[
    OcrLine(text: 'a', left: 0, top: 0, right: 1, bottom: 1, confidence: 0.9),
    OcrLine(text: 'b', left: 0, top: 2, right: 1, bottom: 3), // null (iOS-style)
    OcrLine(text: 'c', left: 0, top: 4, right: 1, bottom: 5, confidence: 0.7),
  ], fullText: 'a b c');
  expect(r.averageConfidence, 0.8);
});

test('averageConfidence is null when no line has confidence', () {
  final r = OcrRawResult(lines: <OcrLine>[
    OcrLine(text: 'a', left: 0, top: 0, right: 1, bottom: 1),
  ], fullText: 'a');
  expect(r.averageConfidence, isNull);
  expect(const OcrRawResult.empty().averageConfidence, isNull);
});
```

- [ ] **Step 2: Jalankan test, pastikan gagal**

Run: `cd smart_receipt && flutter test test/ocr_voting_test.dart`
Expected: FAIL — `confidence` bukan parameter / `averageConfidence` belum ada (compile error).

- [ ] **Step 3: Implementasi**

Di `ocr_raw_text.dart`:
- `OcrLine`: tambah `final double? confidence;` + `this.confidence` (opsional) di constructor; doc: "Per-line ML Kit confidence (0.0–1.0). Null on iOS and for lines ML Kit does not score."
- `OcrRawResult`: ganti doc-comment `lineCount` yang usang ("ML Kit does not expose per-line confidence...") dengan getter baru; biarkan `lineCount` sendiri tetap ada (masih dipakai `OcrService` dan harness).
- `averageConfidence`: loop baris, jumlahkan yang non-null, bagi jumlahnya; `null` bila tak ada.

Di `ocr_engine.dart` `_toRawResult`: saat membuat `OcrLine`, tambah `confidence: line.confidence` (property `double?` di `TextLine`, terverifikasi di sumber paket 0.14.0 `text_recognizer.dart:136`).

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter test test/ocr_voting_test.dart && flutter analyze`
Expected: PASS + 0 issues.

- [ ] **Step 5: Commit**

```bash
git add smart_receipt/lib/ocr/ocr_raw_text.dart smart_receipt/lib/ocr/ocr_engine.dart smart_receipt/test/ocr_voting_test.dart
git commit -m "feat(ocr): teruskan confidence per-baris ML Kit + averageConfidence

Persiapan confidence voting (spec 2026-11-05): TextLine.confidence
(double?, null di iOS) kini masuk OcrLine; OcrRawResult.averageConfidence
menyiapkan tie-breaker di _retryOcr."
```

---

### Task 2: Kembalikan `prepareSharpened`

Metode ini (49 baris) dihapus di commit `d76be49` sebagai dead code — satu-satunya calon pemakainya adalah fitur ini yang belum disetujui. Spec membutuhkan pass sharpened untuk voting.

**Files:**
- Modify: `smart_receipt/lib/ocr/image_quality.dart` (sisipkan sebelum `preparePerspectiveCorrected`, posisi aslinya)

**Interfaces:**
- Produces: `Future<String> prepareSharpened({required String preparedPath, required String outputPath, double amount = 1.2})` — tulis hasil sharpening ke `outputPath`, return `outputPath`; return `preparedPath` (tanpa menulis) bila decode gagal.

- [ ] **Step 1: Ekstrak kode persis dari git history**

Run: `git show d76be49^:smart_receipt/lib/ocr/image_quality.dart | grep -n "prepareSharpened"`
Lalu lihat rentang lengkapnya (docstring `/// Applies unsharp mask sharpening...` sampai penutup method) dan tempel kembali di `image_quality.dart`, tepat sebelum docstring `/// Corrects perspective distortion...`.

- [ ] **Step 2: Verifikasi identik dan hijau**

Run: `cd smart_receipt && git show d76be49^:smart_receipt/lib/ocr/image_quality.dart > /tmp/old_iq.dart && diff <(sed -n '/Applies unsharp mask/,/^  }/p' /tmp/old_iq.dart) <(sed -n '/Applies unsharp mask/,/^  }/p' lib/ocr/image_quality.dart) && flutter analyze && flutter test 2>&1 | tail -2`
Expected: diff kosong (identik) + analyze 0 issues + semua test pass (jumlah tak berubah — test lama sengaja tidak dikembalikan; sharpening tervalidasi lewat harness Task 5).

- [ ] **Step 3: Commit**

```bash
git add smart_receipt/lib/ocr/image_quality.dart
git commit -m "feat(ocr): kembalikan prepareSharpened untuk pass voting

Dihapus di d76be49 sebagai dead code; satu-satunya calon pemakainya adalah
confidence voting (spec 2026-11-05) yang kini disetujui."
```

---

### Task 3: `ocr_voting.dart` — voting amount murni + `candidateBeats`

**Files:**
- Create: `smart_receipt/lib/ocr/ocr_voting.dart`
- Test: `smart_receipt/test/ocr_voting_test.dart` (lanjutkan file dari Task 1)

**Interfaces:**
- Consumes: `OcrRawResult`, `OcrLine` (Task 1), `OcrRawResult.averageConfidence` (Task 1)
- Produces (pakai nama persis ini di Task 4):
  ```dart
  /// Hasil voting: [primary] dengan amount yang dikonfirmasi ≥2 varian
  /// dikunci. Baris tanpa amount tak berubah.
  OcrRawResult combineAmountVotes(OcrRawResult primary, List<OcrRawResult> variants)
  ```
  ```dart
  /// True bila kandidat harus menggantikan reading terbaik: score parse
  /// lebih tinggi, atau — HANYA bila skor persis sama — confidence rata-rata
  /// lebih tinggi. Confidence null tak pernah menang tie (jalur lama dipertahankan).
  bool candidateBeats({
    required int candidateScore,
    required double? candidateConfidence,
    required int bestScore,
    required double? bestConfidence,
  })
  ```

**Aturan algoritma (diputuskan di plan ini, di-pin test):**
1. **Amount terbaca** dari sebuah baris = match terakhir `RegExp(r'\d[\d.,]*')` yang **berakhir di akhir teks baris** (setelah trim kanan). Bila tak ada → baris itu "tanpa bacaan" (Rule: `85G` tak dihitung amount karena match `85` tak berakhir di akhir baris).
2. **Nilai amount** = string match dengan seluruh karakter non-digit dibuang (`154.000` ≡ `154,000` ≡ `154000`).
3. **Pasangan baris** antar hasil = box IoU ≥ 0.6. Bila satu varian punya >1 baris ber-IoU dengan baris primary, ambil yang IoU-nya terbesar.
4. Untuk tiap baris primary yang punya amount: kumpulkan bacaan amount dari pasangan di tiap varian.
   - Bila jumlah bacaan (termasuk primary) bernilai sama dengan primary **≥ 2** → primary dikonfirmasi, teks tak berubah.
   - Bila tidak, cari nilai lain yang muncul **≥ 2** kali di antara semua bacaan → ganti token amount primary dengan **string persis** dari varian pertama (urutan daftar) yang membaca nilai itu.
   - Semua nilai berbeda → primary dipertahankan.
5. Hanya amount yang diganti; geometry, urutan baris, dan bagian teks lain utuh. `fullText` = join baris dengan `\n`.
6. `variants` boleh berisi 2 (pass sharpened gagal) — aturan "≥2" tetap berlaku (2 dari 2 = setuju).

- [ ] **Step 1: Tulis test yang gagal** (semua kasus di bawah, satu file)

```dart
OcrLine _l(String text, double left, double top, double right, double bottom) =>
    OcrLine(text: text, left: left, top: top, right: right, bottom: bottom);

OcrRawResult _r(List<OcrLine> lines) => OcrRawResult(
      lines: lines,
      fullText: lines.map((OcrLine l) => l.text).join('\n'),
    );

group('combineAmountVotes', () {
  // Box: baris 1 di y=10..30, baris 2 di y=50..70; lebar ~300, tinggi 20.
  final OcrRawResult primary = _r(<OcrLine>[
    _l('SABUN LIFEBUOY 856', 10, 10, 310, 30),
    _l('TOTAL 856', 10, 50, 310, 70),
  ]);

  test('amount disepakati 2 dari 3 -> teks primary utuh', () {
    // '85G' = tanpa bacaan amount (Rule 1). v2 membaca 856 -> 2 setuju.
    final v1 = _r(<OcrLine>[
      _l('SABUN LIFEBUOY 85G', 10, 10, 310, 30),
      _l('TOTAL 850', 10, 50, 310, 70),
    ]);
    final v2 = _r(<OcrLine>[
      _l('SABUN LIFEBUOY 856', 12, 12, 308, 28),
      _l('TOTAL 85.00', 10, 52, 310, 72),
    ]);
    final out = combineAmountVotes(primary, <OcrRawResult>[v1, v2]);
    expect(out.lines[0].text, 'SABUN LIFEBUOY 856'); // dikonfirmasi (primary+v2)
    expect(out.lines[1].text, 'TOTAL 856'); // semua beda -> primary
  });

  test('amount mayoritas beda -> token primary diganti string varian pertama', () {
    final p = _r(<OcrLine>[_l('TOTAL 856', 10, 10, 310, 30)]);
    final v1 = _r(<OcrLine>[_l('TOTAL 85,000', 10, 10, 310, 30)]);
    final v2 = _r(<OcrLine>[_l('TOTAL 85000', 10, 10, 310, 30)]);
    final out = combineAmountVotes(p, <OcrRawResult>[v1, v2]);
    expect(out.lines.single.text, 'TOTAL 85,000');
  });

  test('beda pemisah = nilai sama; primary yang dikonfirmasi tidak diubah', () {
    final p = _r(<OcrLine>[_l('TOTAL 154.000', 10, 10, 310, 30)]);
    final v1 = _r(<OcrLine>[_l('TOTAL 154,000', 10, 10, 310, 30)]);
    final v2 = _r(<OcrLine>[_l('TOTAL 154000', 10, 10, 310, 30)]);
    final out = combineAmountVotes(p, <OcrRawResult>[v1, v2]);
    expect(out.lines.single.text, 'TOTAL 154.000');
  });

  test('baris tanpa amount tidak disentuh', () {
    final p = _r(<OcrLine>[_l('SUSU ULTRA', 10, 10, 310, 30)]);
    final v1 = _r(<OcrLine>[_l('SUSU ULTRA 7500', 10, 10, 310, 30)]);
    final out = combineAmountVotes(p, <OcrRawResult>[v1]);
    expect(out.lines.single.text, 'SUSU ULTRA');
  });

  test('IoU < 0.6 tidak dipasangkan -> varian tidak ikut vote', () {
    final p = _r(<OcrLine>[_l('TOTAL 856', 10, 10, 310, 30)]);
    // Box jauh (y=500) -> tak berpasangan, meski isinya "menghakimi" primary.
    final v1 = _r(<OcrLine>[_l('TOTAL 999', 10, 500, 310, 520)]);
    final v2 = _r(<OcrLine>[_l('TOTAL 999', 10, 502, 310, 522)]);
    final out = combineAmountVotes(p, <OcrRawResult>[v1, v2]);
    expect(out.lines.single.text, 'TOTAL 856');
  });

  test('2 varian (sharpened gagal) -> 2 dari 2 masih mengunci', () {
    final p = _r(<OcrLine>[_l('TOTAL 856', 10, 10, 310, 30)]);
    final v1 = _r(<OcrLine>[_l('TOTAL 85,000', 10, 10, 310, 30)]);
    final v2 = _r(<OcrLine>[_l('TOTAL 85000', 10, 10, 310, 30)]);
    final out = combineAmountVotes(p, <OcrRawResult>[v1, v2]);
    expect(out.lines.single.text, 'TOTAL 85,000');
  });

  test('geometry dan urutan baris utuh; fullText mengikuti teks baris', () {
    final p = _r(<OcrLine>[
      _l('A 100', 1, 2, 3, 4),
      _l('TOTAL 200', 1, 10, 3, 12),
    ]);
    final v1 = _r(<OcrLine>[
      _l('A 100', 1, 2, 3, 4),
      _l('TOTAL 2.000', 1, 10, 3, 12),
    ]);
    final v2 = _r(<OcrLine>[
      _l('A 100', 1, 2, 3, 4),
      _l('TOTAL 2.000', 1, 10, 3, 12),
    ]);
    final out = combineAmountVotes(p, <OcrRawResult>[v1, v2]);
    expect(out.lines[1].top, 10);
    expect(out.lines.length, 2);
    expect(out.fullText, 'A 100\nTOTAL 2.000');
  });
});

group('candidateBeats', () {
  test('score lebih tinggi selalu menang', () {
    expect(candidateBeats(candidateScore: 5, candidateConfidence: 0.1,
        bestScore: 4, bestConfidence: 0.9), isTrue);
  });

  test('skor sama + confidence lebih tinggi menang', () {
    expect(candidateBeats(candidateScore: 4, candidateConfidence: 0.8,
        bestScore: 4, bestConfidence: 0.6), isTrue);
  });

  test('skor sama + confidence null -> tidak menang (jalur lama)', () {
    expect(candidateBeats(candidateScore: 4, candidateConfidence: null,
        bestScore: 4, bestConfidence: 0.6), isFalse);
    expect(candidateBeats(candidateScore: 4, candidateConfidence: 0.8,
        bestScore: 4, bestConfidence: null), isFalse);
  });

  test('skor sama + confidence sama -> tidak menang', () {
    expect(candidateBeats(candidateScore: 4, candidateConfidence: 0.7,
        bestScore: 4, bestConfidence: 0.7), isFalse);
  });
});
```

- [ ] **Step 2: Jalankan test, pastikan gagal**

Run: `cd smart_receipt && flutter test test/ocr_voting_test.dart`
Expected: FAIL — `ocr_voting.dart` belum ada (compile error).

- [ ] **Step 3: Implementasi `lib/ocr/ocr_voting.dart`**

Import hanya `ocr_raw_text.dart` (jangan import plugin, jangan import `receipt_parser.dart` — skor masuk sebagai `int`). Struktur:
- `double _iou(OcrLine a, OcrLine b)` — area irisan / area gabungan; 0 bila tak irisan.
- `String? _amountMatch(String text)` — sesuai Rule 1: `trimRight`, cari semua match `RegExp(r'\d[\d.,]*')`, ambil yang `end == text.length`; return match-nya atau null.
- `String _amountValue(String match)` — buang non-digit (Rule 2).
- `OcrRawResult combineAmountVotes(...)` — sesuai Rule 3–6; buat `OcrLine` baru hanya untuk baris yang amount-nya terganti (sisa referensi objek lama).
- `bool candidateBeats(...)` — `candidateScore > bestScore` → true; bila skor beda → false; tie → keduanya non-null DAN `candidateConfidence > bestConfidence`.

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter test test/ocr_voting_test.dart && flutter analyze`
Expected: PASS (semua grup) + 0 issues.

- [ ] **Step 5: Commit**

```bash
git add smart_receipt/lib/ocr/ocr_voting.dart smart_receipt/test/ocr_voting_test.dart
git commit -m "feat(ocr): voting amount antar varian + tie-breaker confidence

Fungsi murni, bebas plugin, di-pin 11 unit test: pasangan baris IoU>=0.6,
amount disepakati >=2 dari 3 dikunci, beda pemisah = nilai sama, baris
tanpa amount utuh, variants boleh 2, candidateBeats no-op saat confidence
null (iOS)."
```

---

### Task 4: Kaitkan voting di `_retryOcr`

**Files:**
- Modify: `smart_receipt/lib/ocr/ocr_service.dart` (`_retryOcr` ±baris 216-300; `attempt` di dalamnya)

**Interfaces:**
- Consumes: `combineAmountVotes`, `candidateBeats` (Task 3), `prepareSharpened` (Task 2), `OcrRawResult.averageConfidence` (Task 1)
- Produces: perilaku `OcrService.process` yang sama (signature tak berubah) — sekarang dengan voting di mode lemah.

**Perubahan (3 blok, tidak ada yang lain):**

1. `attempt(String path)` — ganti syarat `ReceiptParser.scoreOf(retryParsed) > ReceiptParser.scoreOf(best)` dengan `candidateBeats(candidateScore: ..., candidateConfidence: retryRaw.averageConfidence, bestScore: ..., bestConfidence: bestRaw.averageConfidence)`.

2. Simpan raw pass binarized: strategi 3 kini menyimpan `OcrRawResult? binaryRaw` (hasil `correctOcrText(...)` sebelum di-parse) ke variabel luar `try`, selain tetap `attempt(binaryPath)`.

3. Bagian voting di akhir `_retryOcr` (sebelum `onRaw(bestRaw); return best;`):

```dart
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
```

Catatan: `raw` (parameter) adalah bacaan asli resolusi-sama — primary voting. Bila sharpened gagal decode, `prepareSharpened` return `preparedPath` ≠ `sharpenedPath` → varian tak ditambah (2 varian tetap sah). Semua path baru terdaftar di `tempFiles` (Global Constraints).

- [ ] **Step 1: Verifikasi prasyarat (Task 1-3 sudah di-commit)**

Run: `git log --oneline -3 | cat`
Expected: 3 commit fitur voting terlihat.

- [ ] **Step 2: Terapkan 3 blok perubahan di atas**

Tidak ada unit test baru (orkestrasi butuh ML Kit device — gap ini terdokumentasi; perilaku di-pin oleh harness Task 5 dan unit test Task 3 untuk logikanya).

- [ ] **Step 3: Verifikasi hijau**

Run: `cd smart_receipt && flutter analyze && flutter test 2>&1 | tail -2`
Expected: 0 issues + semua test pass.

- [ ] **Step 4: Commit**

```bash
git add smart_receipt/lib/ocr/ocr_service.dart
git commit -m "feat(ocr): voting amount di _retryOcr + tie-breaker confidence

Hanya saat parse lemah: pass sharpened ditambah, raw binarized di-reuse
(dijalankan bila strategy 3 melewatkannya), hasil voting ikut kompetisi
scoreOf. Confidence ML Kit memutus tie skor-sama; null (iOS) = jalur lama.
Pass baru maksimal +2 dan hanya pada struk lemah."
```

---

### Task 5: Ukur di harness + perbarui `OCR_TESTING.md`

**Files:**
- Modify: `smart_receipt/OCR_TESTING.md` (section "Hasil")

**Interfaces:**
- Consumes: semua task sebelumnya; `tool/ocr_assets.sh`

- [ ] **Step 1: Cek device tersedia**

Run: `cd smart_receipt && flutter devices`
Expected: ada device/emulator. **Bila tidak ada**: hentikan di sini, laporkan ke user bahwa unit test + analyze sudah hijau dan pengukuran harness menunggu device — jangan commit angka.

- [ ] **Step 2: Jalankan harness pada set yang sudah terpakai (jangan D — masih bersih)**

Run:
```bash
cd smart_receipt
bash tool/ocr_assets.sh run dev
bash tool/ocr_assets.sh run heldout_c
```
Catat baris ringkasan (CER/WER/item/total) dari output kedua run.

- [ ] **Step 3: Bandingkan dengan tabel "Sebelum dan sesudah" di `OCR_TESTING.md`**

Kolom "Sesudah" saat ini adalah baseline "sebelum" voting. Kriteria lulus (spec): **CER turun atau minimal setara, total exact tidak turun, WER tidak naik drastis (catat bila naik).**

- [ ] **Step 4: Perbarui `OCR_TESTING.md`**

Tambahkan kolom/paragraf hasil voting (catatan singkat: kapan diukur, set apa, apa yang berubah). Jangan menghapus angka lama — sejarah before/after adalah nilai dokumen ini.

- [ ] **Step 5: Commit**

```bash
git add smart_receipt/OCR_TESTING.md
git commit -m "docs(ocr): hasil pengukuran confidence voting (dev + held-out C)"
```

---

## Self-Review (sudah dijalankan saat penulisan)

- **Spec coverage:** confidence tie-breaker → Task 1+3+4; voting amount 3 varian resolusi-sama → Task 2+3+4; non-goals (tak menyentuh nama, tak memfilter baris, tak menambah varian selain yang dirancang) → dipatuhi di Task 3-4; "tidak pernah lebih buruk" → kompetisi `candidateBeats` di Task 4; verifikasi unit + integration → Task 3 + Task 5.
- **Type consistency:** `combineAmountVotes(OcrRawResult, List<OcrRawResult>)` dan `candidateBeats({candidateScore, candidateConfidence, bestScore, bestConfidence})` sama di Task 3 (definisi) dan Task 4 (pemakaian). `averageConfidence` sama di Task 1/3/4.
- **Review Focus:** baris 1-4 di-pin test di Task 1/3; baris 5 device-only (harness dev, Task 5) — dicatat eksplisit.
- **Proporsi:** plan 5 task ≈ 1 spec; body hanya untuk algoritma voting (ditentukan plan) dan blok wiring (restrukturisasi orkestrasi).
