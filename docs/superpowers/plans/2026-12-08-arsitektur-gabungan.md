# Arsitektur Gabungan (Merge) Tiga Branch — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Menggabungkan pipeline CV `main`, model `lr_union` TFLite, dan kontrak aset biner tanpa-JSON `raka` menjadi satu rilis yang lebih akurat, bersih, dan ringan.

**Architecture:** `ItemClassifier` membaca kontrak vektorisasi dari `assets/model_kategori_linear.bin` (`SRLR1`), menghitung fitur dengan `FeatureExtractor` yang ada, lalu berinferensi **hanya** lewat `flutter_litert`. Jalur skor pure-Dart (`LinearClassifier`) dihapus. Denoiser median dari `raka` dipasang di `prepareBinarized`, dan perbaikan parser/corrector dipasang secara aditif tanpa menghapus fitur HEAD.

**Tech Stack:** Flutter 3.47 / Dart 3.13, `flutter_litert` 4.2, `image` 4.2, Python 3 + numpy (ekspor `.bin`), `sqflite`.

**Spec:** `docs/superpowers/specs/2026-12-08-arsitektur-gabungan-design.md`

## Global Constraints

- Branch kerja `merge/arsitektur-gabungan`; jangan commit ke `main`.
- Artefak model = `model_kategori_linear.bin` + `model_kategori_linear.tflite`. `model_kategori_linear.json` **tidak** ada di `assets/`.
- Semua port dari `raka` bersifat **aditif**; jangan hapus `_alignColumnsToRows`, fuzzy total, `_splitGluedAmounts`, pack-size, atau test HEAD.
- `flutter_litert` butuh `TestWidgetsFlutterBinding.ensureInitialized()` di setiap test yang memuat aset.
- Android `minSdk = maxOf(flutter.minSdkVersion, 24)` — jangan diturunkan.
- Gate yang wajib tetap hijau: validasi coverage ≥ 0,60 & accepted ≥ 0,92; CORD akurasi ≥ 0,78; latensi < 10 ms/item; paritas fixture ≤ 1e-4.
- Katalog (`katalog_produk.json`) dan aturan normalisasi tetap JSON.
- `ML/` hanya disentuh untuk skrip ekspor `.bin` dan repoint 4 path model.

## Review Focus

1. **Artefak `.bin` rusak/terpotong** saat aplikasi dibuka — pengguna harus melihat item berlabel "Perlu Review", bukan crash. Ditangani Task 2 & 3.
2. **`.tflite` gagal dimuat di perangkat** (native lib absen) — `classify()` mengembalikan fallback review, bukan exception. Task 3.
3. **Foto struk ber-noise/berwarna** — binarisasi tidak boleh menghapus stroke teks. Task 4.
4. **Salah baca OCR `TOTAL`/`KEMBALIAN`/`DISC`** — baris footer tidak boleh masuk sebagai item. Task 5.
5. **Paritas Dart↔Python** pada confidence float32 — toleransi 1e-4, bukan 1e-9. Task 3.

---

### Task 1: Ekspor kontrak biner `SRLR1` dari Python

**Files:**
- Create: `ML/export_binary.py`
- Create: `smart_receipt/assets/model_kategori_linear.bin` (dihasilkan)
- Modify: `ML/gate_akhir.py:58`, `ML/make_fixtures.py:85`, `ML/uji_sinyal_nama.py:48`, `ML/export_tflite.py:33`

**Interfaces:**
- Produces: `write_contract(json_path: Path, bin_path: Path) -> Path` dan `read_contract(bin_path: Path) -> dict` di `ML/export_binary.py`.
- Produces: berkas `assets/model_kategori_linear.bin` yang dikonsumsi Task 2.

**Format `SRLR1` (little-endian, tanpa padding):**

```
magic            5 byte  "SRLR1"
version          u16     1
flags            u8      bit0 = preprocessing flutter_id_v1
nBlocks          u16     harus 2
per blok (urutan "word" lalu "char_wb"):
  nameLen        u8  + utf8
  analyzerLen    u8  + utf8 ("word" | "char_wb")
  minN           u16
  maxN           u16
  flags          u8      bit0 sublinearTf, bit1 lowercase
  weight         f64
  tokenPatternLen u16 + utf8 (0 = tidak ada)
  vocabSize      u32
  idfCount       u32     harus == vocabSize
  idf            f32 × idfCount
  entri vocab    × vocabSize: { index u32, termLen u16, term utf8 }
nClasses         u16
kelas            × nClasses: { len u8, utf8 }
nLabelMap        u16
labelMap         × nLabelMap: { len u8, label utf8, categoryId u8 }
reviewThreshold  f32
fallbackLen      u8 + utf8
```

- [ ] **Step 1: Tulis skrip ekspor + parser verifikasi**

`ML/export_binary.py` membaca `ML/model_kategori_linear.json`, menulis `.bin` deterministik (vocab diurutkan menurut `index`), dan `read_contract` mem-parse ulang dengan `struct`. `--verify` merekonstruksi vektor fitur 300 sampel dari `ML/eval_dataset_dummy.json` lewat `ML/export_linear.py::replay`-style dan membandingkan argmax+probabilitas terhadap `ML/model_kategori_linear.json` (ambang `1e-4`).

- [ ] **Step 2: Jalankan ekspor + verifikasi**

Run: `ML/.venv/bin/python ML/export_binary.py --verify`
Expected: `ditulis .../model_kategori_linear.bin` lalu `paritas biner vs JSON OK`, exit 0.

- [ ] **Step 3: Repoint 4 skrip ML ke `ML/model_kategori_linear.json`**

Ubah konstanta `MODEL_JSON`/`ASSET_JSON` di keempat berkas ke `ML/model_kategori_linear.json` (jalur relatif `HERE / "model_kategori_linear.json"`). Jangan ubah `CATALOG_JSON`/`EVAL_ASSET`.

- [ ] **Step 4: Buktikan angka gate tidak berubah**

Run: `ML/.venv/bin/python ML/gate_akhir.py` (atau perintah gate yang ada di README).
Expected: metrik sama dengan `ML/hasil_gate_akhir.json` (hash sumber identik `e8c0b27a…`).

- [ ] **Step 5: Commit**

```bash
git add ML/export_binary.py ML/gate_akhir.py ML/make_fixtures.py ML/uji_sinyal_nama.py ML/export_tflite.py smart_receipt/assets/model_kategori_linear.bin
git commit -m "feat(ml): ekspor kontrak biner SRLR1 dan repoint skrip ke sumber ML/"
```

---

### Task 2: Parser `ModelContract` di Dart

**Files:**
- Create: `smart_receipt/lib/ml/model_contract.dart`
- Test: `smart_receipt/test/model_contract_test.dart`

**Interfaces:**
- Consumes: format `SRLR1` dari Task 1.
- Produces: `class ModelContract` dengan anggota `FeatureExtractor features`, `List<String> classes`, `Map<String,int> labelToCategoryId`, `double reviewThreshold`, `String fallbackLabel`, `bool appliesPreprocessing`, `int get dimension`, dan `factory ModelContract.fromBytes(Uint8List bytes)` (melempar `FormatException` untuk magic/versi/panjang tidak valid).

- [ ] **Step 1: Tulis test yang gagal**

`test/model_contract_test.dart`:

```dart
void main() {
  late Uint8List bytes;
  setUpAll(() => bytes = File('assets/model_kategori_linear.bin').readAsBytesSync());

  test('parse dua blok dengan dimensi 30000', () {
    final ModelContract c = ModelContract.fromBytes(bytes);
    expect(c.features.word.analyzer, 'word');
    expect(c.features.charWb.analyzer, 'char_wb');
    expect(c.dimension, 30000);
    expect(c.features.word.dimension, 10000);
    expect(c.features.charWb.dimension, 20000);
  });

  test('metadata cocok dengan artefak sumber', () {
    final ModelContract c = ModelContract.fromBytes(bytes);
    expect(c.classes.length, 15);
    expect(c.reviewThreshold, closeTo(0.37, 1e-6));
    expect(c.fallbackLabel, 'Perlu Review');
    expect(c.appliesPreprocessing, isTrue);
    expect(c.labelToCategoryId['Makanan'], 1);
    expect(c.labelToCategoryId['Pakaian & Fashion'], 8);
    expect(c.labelToCategoryId.values.every((int v) => v >= 1 && v <= 9), isTrue);
  });

  test('magic salah ditolak', () {
    final Uint8List bad = Uint8List.fromList(bytes)..[0] = 0x58;
    expect(() => ModelContract.fromBytes(bad), throwsFormatException);
  });

  test('berkas terpotong ditolak', () {
    final Uint8List truncated = Uint8List.sublistView(bytes, 0, 40);
    expect(() => ModelContract.fromBytes(truncated), throwsFormatException);
  });
}
```

- [ ] **Step 2: Jalankan test, pastikan gagal**

Run: `cd smart_receipt && flutter test test/model_contract_test.dart`
Expected: FAIL — `model_contract.dart` belum ada.

- [ ] **Step 3: Implementasikan `ModelContract.fromBytes`**

Baca dengan `ByteData.sublistView(bytes)`; helper privat `_Reader` dengan `u8/u16/u32/f32/f64/utf8`; setiap pembacaan melewati batas → `throw const FormatException(...)`. Bangun `FeatureBlock` (word & charWb) dengan parameter dari berkas. Validasi `nBlocks == 2`, `idfCount == vocabSize`, `nClasses > 0`, `reviewThreshold` 0..1.

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter test test/model_contract_test.dart`
Expected: PASS (4 test).

- [ ] **Step 5: Commit**

```bash
git add smart_receipt/lib/ml/model_contract.dart smart_receipt/test/model_contract_test.dart
git commit -m "feat(ml): parser kontrak biner SRLR1 di Dart"
```

---

### Task 3: `ItemClassifier` hanya TFLite + migrasi suite ML

**Files:**
- Modify: `smart_receipt/lib/ml/tflite_classifier.dart` (tambah `fromBuffer`)
- Modify: `smart_receipt/lib/ml/item_classifier.dart`
- Create: `smart_receipt/test/support/model_assets.dart`
- Create: `smart_receipt/test/ml_tflite_host_test.dart`
- Modify: `smart_receipt/test/ml_item_classifier_test.dart`, `ml_shipped_model_test.dart`, `ml_parity_test.dart`, `ml_review_integration_test.dart`, `category_regression_test.dart`, `category_classification_scan_test.dart`, `ml_feature_extractor_test.dart`
- Delete: `smart_receipt/lib/ml/linear_classifier.dart`, `smart_receipt/test/ml_linear_classifier_test.dart`, `smart_receipt/assets/model_kategori_linear.json`
- Modify: `smart_receipt/pubspec.yaml:103-104`

**Interfaces:**
- Consumes: `ModelContract.fromBytes` (Task 2), `TfliteClassifier`, `LiteRtRunner`.
- Produces:
  - `LiteRtRunner.fromBuffer(Uint8List bytes)` → `LiteRtRunner`
  - `ItemClassifier.loadFromBytes({required Uint8List contractBytes, Uint8List? tfliteBytes, TfliteRunner? runner, Map<String,dynamic>? catalogJson, Map<String,dynamic>? rulesJson}) -> Future<bool>`
  - Konstanta: `ItemClassifier.contractAsset = 'assets/model_kategori_linear.bin'`, `tfliteAsset`, `catalogAsset`, `rulesAsset`; `modelAsset` **dihapus**.
  - `test/support/model_assets.dart`: `Uint8List shippedContractBytes()`, `Uint8List shippedTfliteBytes()`, `Future<ItemClassifier> loadShippedClassifier({Map<String,dynamic>? catalogJson, Map<String,dynamic>? rulesJson})`.

- [ ] **Step 1: Tulis test host TFLite**

`test/ml_tflite_host_test.dart`:

```dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('LiteRtRunner memuat .tflite dan mengeluarkan 15 probabilitas', () async {
    final Uint8List bytes =
        File('assets/model_kategori_linear.tflite').readAsBytesSync();
    final LiteRtRunner runner = LiteRtRunner.fromBuffer(bytes);
    final Float32List out = await runner.run(Float32List(30000));
    expect(out.length, 15);
    expect(out.reduce((a, b) => a + b), closeTo(1.0, 1e-4));
    runner.close();
  });
}
```

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `cd smart_receipt && flutter test test/ml_tflite_host_test.dart`
Expected: FAIL — `fromBuffer` belum ada.

- [ ] **Step 3: Tambah `LiteRtRunner.fromBuffer`**

Di `tflite_classifier.dart`: `static LiteRtRunner fromBuffer(Uint8List bytes) => LiteRtRunner._(Interpreter.fromBuffer(bytes));`

- [ ] **Step 4: Jalankan, pastikan lulus**

Run: `cd smart_receipt && flutter test test/ml_tflite_host_test.dart`
Expected: PASS.

- [ ] **Step 5: Tulis helper aset test**

`test/support/model_assets.dart` membaca `assets/model_kategori_linear.bin` & `.tflite` dari disk, plus `loadShippedClassifier` yang memanggil `loadFromBytes` dengan `tfliteBytes: shippedTfliteBytes()` dan katalog/aturan dari `assets/`.

- [ ] **Step 6: Tulis ulang `ItemClassifier`**

- `load()`: `rootBundle.load(contractAsset)` → `ModelContract.fromBytes`; `LiteRtRunner.fromAsset(tfliteAsset)`; katalog & aturan seperti sekarang.
- `loadFromBytes(...)`: parse kontrak; runner = `runner ?? LiteRtRunner.fromBuffer(tfliteBytes!)` (lempar `ArgumentError` bila keduanya null); muat katalog/aturan.
- `classify()`: normalisasi → katalog → `Float32List(dimension)` dari `SparseVector` → `tflite.predictDense` → `ItemPrediction` (`confidence` = top-1, `needsReview` = `vector.isEmpty || confidence < contract.reviewThreshold`).
- Hapus `LinearClassifier`, `_classifyWithTflite` jalur JSON, dan `_readAsset(modelAsset)`.
- `dispose()` menutup interpreter.

- [ ] **Step 7: Migrasi test ML**

Ganti setiap `loadFromJson(modelJson: _readJson(ItemClassifier.modelAsset), ...)` menjadi `loadShippedClassifier()` (atau `loadFromBytes` untuk kasus rusak). Khusus:

- `ml_item_classifier_test.dart`: skenario "model gagal dimuat" → kirim `contractBytes` rusak (`Uint8List.fromList(<int>[0])`) dan pastikan `isReady == false` serta `classify()` fallback. Ganti grup "paritas TFLite vs LinearClassifier" menjadi "paritas TFLite vs fixture" yang membandingkan argmax pada `test/fixtures/tflite_parity.json`.
- `ml_shipped_model_test.dart`: `_model['review_threshold']` → `ModelContract.fromBytes(shippedContractBytes()).reviewThreshold`; `loadFromJson` → `loadShippedClassifier()`.
- `ml_parity_test.dart`: `loadFromJson` → `loadShippedClassifier()`; **ubah toleransi `sameConfidence` dari `1e-9` menjadi `1e-4`** dengan komentar bahwa TFLite memakai float32.
- `ml_review_integration_test.dart`, `category_regression_test.dart`, `category_classification_scan_test.dart`: `loadFromJson` → `loadShippedClassifier()`.
- `ml_feature_extractor_test.dart`: baca blok dari `ModelContract.fromBytes(shippedContractBytes()).features`, bukan `model['blocks']`.

- [ ] **Step 8: Hapus jalur mati dan aset JSON**

```bash
git rm smart_receipt/lib/ml/linear_classifier.dart smart_receipt/test/ml_linear_classifier_test.dart smart_receipt/assets/model_kategori_linear.json
```

Di `pubspec.yaml`: hapus baris `- assets/model_kategori_linear.json`, tambah `- assets/model_kategori_linear.bin`.

- [ ] **Step 9: Jalankan seluruh suite ML**

Run: `cd smart_receipt && flutter test test/model_contract_test.dart test/ml_tflite_host_test.dart test/ml_item_classifier_test.dart test/ml_shipped_model_test.dart test/ml_parity_test.dart test/ml_review_integration_test.dart test/category_regression_test.dart test/category_classification_scan_test.dart test/ml_feature_extractor_test.dart`
Expected: semua PASS; angka gate identik dengan sebelum perubahan.

- [ ] **Step 10: Commit**

```bash
git add -A smart_receipt
git commit -m "feat(ml): inferensi kategori hanya lewat TFLite + kontrak biner, hapus JSON model"
```

---

### Task 4: Denoiser median + pembersih bintik di binarisasi

> **Status akhir (11 Des 2026): sebagian dibatalkan.** `image_denoiser.dart`
> dan `image_denoise_test.dart` dihapus lagi setelah uji perangkat menunjukkan
> median pra-binarisasi menghapus stroke teks setebal 1-2 px. Yang dipertahankan
> adalah `_removeSmallDarkBlobs` (despeckle pasca-binarisasi) dan pelewatan
> morphological *opening* saat despeckle aktif. Detail ada di DOKUMENTASI.md
> bagian 4.2. Langkah di bawah dibiarkan sebagai catatan sejarah.

**Files:**
- Create: `smart_receipt/lib/ocr/image_denoiser.dart`
- Modify: `smart_receipt/lib/ocr/image_quality.dart:663-740` (`prepareBinarized`)
- Test: `smart_receipt/test/image_denoise_test.dart`
- Test: `smart_receipt/test/binarize_despeckle_test.dart`

**Interfaces:**
- Produces: `class ImageDenoiser` dengan `static double noiseRatio(img.Image, {int threshold})`, `static DenoiseResult clean(img.Image, {int threshold, double triggerRatio})`, dan `DenoiseResult{image, noiseRatioBefore, noiseRatioAfter, applied}`.

- [ ] **Step 1: Tulis test denoiser**

Port `raka` `test/image_denoise_test.dart`: noise salt-and-pepper 6% pada blok teks 120×120 → `noiseRatioAfter < noiseRatioBefore`, blok teks tetap gelap (luminansi < 80), kertas tetap terang (> 180).

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `cd smart_receipt && flutter test test/image_denoise_test.dart`
Expected: FAIL — `image_denoiser.dart` belum ada.

- [ ] **Step 3: Port `image_denoiser.dart` apa adanya dari `raka`**

`git show origin/raka:smart_receipt/lib/ocr/image_denoiser.dart` → tulis ke berkas baru. Tidak ada perubahan perilaku.

- [ ] **Step 4: Jalankan, pastikan lulus**

Run: `cd smart_receipt && flutter test test/image_denoise_test.dart`
Expected: PASS.

- [ ] **Step 5: Tulis test binarisasi**

`test/binarize_despeckle_test.dart`: buat citra 200×80 putih dengan satu baris teks hitam 6 px dan 40 bintik 2×2; jalankan `ImagePreprocessor().prepareBinarized`; pastikan (a) piksel tengah baris teks tetap hitam, (b) bintik terisolasi hilang (piksel bintik menjadi putih), (c) `ImageDenoiser.noiseRatio` turun.

- [ ] **Step 6: Jalankan, pastikan gagal**

Run: `cd smart_receipt && flutter test test/binarize_despeckle_test.dart`
Expected: FAIL — bintik masih ada.

- [ ] **Step 7: Pasang denoise + `_removeSmallDarkBlobs`**

Di `prepareBinarized`: setelah `_decode`, `final img.Image decoded = ImageDenoiser.clean(raw, threshold: 35, triggerRatio: 0.001).image;`. Setelah `_clearBorderConnectedDark(binary)`, panggil `_removeSmallDarkBlobs(binary)` (komponen gelap dengan bounding box ≤ 6×6 dan area ≤ 24 → putih). Pertahankan binarisasi adaptive-mean HEAD; jangan port versi paper-colour `raka`.

- [ ] **Step 8: Jalankan kedua test + test CV lama**

Run: `cd smart_receipt && flutter test test/image_denoise_test.dart test/binarize_despeckle_test.dart test/ocr_pipeline_test.dart test/image_pipeline_revision_test.dart`
Expected: semua PASS.

- [ ] **Step 9: Commit**

```bash
git add smart_receipt/lib/ocr/image_denoiser.dart smart_receipt/lib/ocr/image_quality.dart smart_receipt/test/image_denoise_test.dart smart_receipt/test/binarize_despeckle_test.dart
git commit -m "feat(ocr): median despeckle + pembersih bintik di binarisasi struk"
```

---

### Task 5: Port aditif parser & corrector

**Files:**
- Modify: `smart_receipt/lib/ocr/receipt_parser.dart`
- Modify: `smart_receipt/lib/ocr/ocr_text_corrector.dart`
- Test: `smart_receipt/test/receipt_parser_test.dart`
- Test: `smart_receipt/test/ocr_text_corrector_test.dart`

**Interfaces:**
- Consumes: `ReceiptParser.parse(...)` dan `correctOcrText(String)` yang sudah ada; signature tidak berubah.

- [ ] **Step 1: Tambah test parser**

Tambahkan kasus ke `receipt_parser_test.dart` (jangan hapus kasus lama): baris `T0TAl 50.700`, `KEMBALI AN 12.000`, `Disc.-4,800`, `TOTAL Iter 2`, dan struk Alfamidi yang namanya mengandung `alfami` harus terbaca `Alfamidi` (bukan `Alfamart`). Assert jumlah item, total, dan merchant.

- [ ] **Step 2: Tambah test corrector**

Tambahkan ke `ocr_text_corrector_test.dart` (jangan hapus kasus pack-size): `_fix('TOTAL 0isC.') == 'TOTAL DISC'`, `_fix('KEMBALI AN') == 'KEMBALIAN'`, `_fix('TOTAL Iter') == 'TOTAL ITEM'`.

- [ ] **Step 3: Jalankan, pastikan gagal**

Run: `cd smart_receipt && flutter test test/receipt_parser_test.dart test/ocr_text_corrector_test.dart`
Expected: FAIL pada kasus baru.

- [ ] **Step 4: Perluas pola parser (aditif)**

Sisipkan alternatif `tota[li]`, `disc`, `0isc`, `kerbali\s*an`, `itern|iter|iten`, `dpp` ke regex yang sudah ada. Sisipkan `'alfami': 'Alfamidi'` sebelum `'alfam'`. Tambah `_isFooterBoundary(row.text)` + `break` saat `hasVisualOrder && drafts.isNotEmpty`. Tambah `_attachedLabelAmount` untuk memisah `Disc.-4,800`.

- [ ] **Step 5: Perluas corrector (aditif)**

Perluas `_keywordFixes` ke `TA[LI1i]`; tambah entri `TOTAL ITEM`, `KE(?:M|R)[B8]A[LI1i]{2}\s*AN` → `KEMBALIAN`, `[D0O][lI1i]SC\.?` → `DISC `. Tambah dukungan minus di `_looksLikeAmount`/`_fixAmountToken`. Pertahankan `_joinSplitPackSizes`, `_isPackSize`, `_packSizeMask`, `_repairUnitLetters`.

- [ ] **Step 6: Jalankan seluruh test OCR**

Run: `cd smart_receipt && flutter test test/receipt_parser_test.dart test/ocr_text_corrector_test.dart test/receipt_parser_shift_test.dart test/receipt_parser_join_test.dart test/receipt_parser_diagnostics_test.dart test/ocr_abbreviations_test.dart`
Expected: semua PASS (test HEAD lama tetap hijau).

- [ ] **Step 7: Commit**

```bash
git add smart_receipt/lib/ocr/receipt_parser.dart smart_receipt/lib/ocr/ocr_text_corrector.dart smart_receipt/test/receipt_parser_test.dart smart_receipt/test/ocr_text_corrector_test.dart
git commit -m "feat(ocr): toleransi salah baca TOTAL/DISC/KEMBALIAN dan batas footer struk"
```

---

### Task 6: Dokumentasi dan verifikasi akhir

**Files:**
- Modify: `DOKUMENTASI.md`
- Modify: `ML/README.md`

- [ ] **Step 1: Perbarui `DOKUMENTASI.md`**

Ganti bagian artefak model: `.bin` (kontrak `SRLR1`) + `.tflite` (bobot), tanpa JSON; sebutkan denoiser + `_removeSmallDarkBlobs` di pipeline CV; sebutkan parser toleran.

- [ ] **Step 2: Perbarui `ML/README.md`**

Dokumentasikan `export_binary.py` (ekspor + `--verify`) dan bahwa sumber model ada di `ML/model_kategori_linear.json`.

- [ ] **Step 3: Verifikasi akhir seluruh suite**

Run: `cd smart_receipt && flutter analyze && flutter test`
Expected: `No issues found!` dan semua test PASS.

- [ ] **Step 4: Commit**

```bash
git add DOKUMENTASI.md ML/README.md
git commit -m "docs: arsitektur gabungan, kontrak biner, dan pipeline CV terbaru"
```
