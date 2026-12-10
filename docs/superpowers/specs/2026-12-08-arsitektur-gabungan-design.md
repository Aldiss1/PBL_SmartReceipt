# Arsitektur Gabungan (Merge) Tiga Branch — Design

**Tanggal:** 2026-12-08
**Branch:** `merge/arsitektur-gabungan` (dibuat dari `ml/tflite-classifier` @ `2ae545f`)
**Ukuran:** proyek menengah

## Intent

Rilis final SmartReceipt mengambil kekuatan utama tiga branch revisi sekaligus
menutup keterbatasan masing-masing:

| Sumber | Yang diambil |
|---|---|
| `main` (Rijal) — sudah ada di HEAD | Pipeline CV 12 tahap, model `lr_union`, catalog lookup |
| `raka` (Raka) | Median despeckle terukur, perbaikan parser, kontrak aset biner |
| `ml/tflite-classifier` (Aldi) — HEAD | TFLite `Dense(15, softmax)`, `flutter_litert`, paritas terbukti |

Hasil akhirnya: **foto struk → CV 12 tahap + uji noise → OCR & parser bersih →
`lr_union` lewat TFLite → kategori + review gate**, dengan aset model
**0 JSON** (`.bin` + `.tflite`, ±2,25 MB).

## Goals

1. `ImageDenoiser` (median despeckle ber-gate outlier) masuk ke pipeline HEAD
   dan dipakai di `prepareBinarized`, plus `_removeSmallDarkBlobs` untuk
   membersihkan bintik sisa binarisasi.

   > **Direvisi saat implementasi:** `ImageDenoiser` dibatalkan. Uji perangkat
   > membuktikan median 3x3 pra-binarisasi menghapus stroke teks 1-2 px pada
   > struk pudar - persis kasus yang ingin diselamatkan jalur retry. Yang
   > dikirim hanya `_removeSmallDarkBlobs` pasca-binarisasi, ditambah
   > pelewatan morphological *opening* saat despeckle aktif.
2. Perbaikan parser & corrector dari `raka` masuk **secara aditif**: toleransi
   salah baca `tota[li]`, `disc/0isc`, `kerbali an`, `itern/iter`, prioritas
   stem `alfami` > `alfam`, batas footer setelah item pertama, dan pemisahan
   token label+nominal menempel (`Disc.-4,800`). Fitur HEAD (shift kolom,
   fuzzy total, pack-size) tetap utuh.
3. Artefak model jadi **dua berkas biner**: `model_kategori_linear.tflite`
   (bobot, sudah ada) + `model_kategori_linear.bin` (kontrak vektorisasi,
   kelas, peta label, ambang review). `model_kategori_linear.json` **dihapus
   dari `assets/`**.
4. `ItemClassifier` membaca kontrak `.bin`, menghitung fitur dengan
   `FeatureExtractor` yang sama, dan berinferensi **hanya** lewat TFLite.
   Tidak ada lagi jalur skor pure-Dart untuk produksi.
5. Semua gate akurasi/cakupan/paritas/latensi yang ada tetap hijau dengan
   angka yang sama (toleransi paritas lama).

## Non-goals

- Tidak mengganti model `lr_union` dengan Naive Bayes atau SVM RBF.
- Tidak mem-port `tfidf_classifier.dart`, `tflite_nb_runner.dart`, atau
  `SRNB1` milik `raka` — stack model itu tidak dipakai.
- Tidak mengubah UI, skema database, atau alur review.
- `ML/` hanya disentuh untuk: (a) skrip ekspor `.bin` baru, (b) **repoint
  4 skrip** yang membaca `smart_receipt/assets/model_kategori_linear.json`
  ke `ML/model_kategori_linear.json` (kedua berkas **identik byte-per-byte**,
  SHA-256 `e8c0b27a…`, sehingga hash fixture dan angka gate tidak berubah),
  (c) dokumentasi.
- Tidak mem-port seluruh `image_quality.dart` versi `raka` (turunan lama,
  tanpa 12 tahap). Hanya dua komponen denoise yang dipindahkan.
- **Semua port dari `raka` bersifat aditif.** Diff `2ae545f..a072489` di sisi
  parser/corrector sebagian besar berupa *penghapusan* pekerjaan HEAD
  (`_alignColumnsToRows`, fuzzy total, `_splitGluedAmounts`, jendela 3 baris,
  pack-size, −1261 baris test). Yang diambil **hanya hunk penambahan** yang
  disebut di §2; perilaku, test, dan fungsi HEAD yang ada dipertahankan.

## Anti-goals

- Tidak boleh ada dua sumber kebenaran bobot model (JSON dan TFLite).
- Tidak boleh menurunkan gate akurasi demi "menghapus JSON".
- Tidak boleh menyembunyikan kegagalan muat aset: bila `.bin`/`.tflite` gagal,
  `classify()` mengembalikan fallback review (bukan crash, bukan tebakan).
- Tidak boleh mengklaim peningkatan akurasi model — modelnya identik.

## Constraints

- **`flutter_litert` jalan di host test** (sudah diverifikasi: probe test
  macOS mengembalikan 15 probabilitas). Karena itu test wajib memanggil
  `TestWidgetsFlutterBinding.ensureInitialized()` sebelum memuat aset, dan
  gate akurasi boleh memakai `.tflite` asli.
- `.bin` hanya berisi kamus + metadata (keputusan pemilik): tanpa
  `coef`/`intercept`. Fallback pure-Dart tidak mungkin; itu diterima.
- Format `.bin` harus deterministik dan bisa ditulis ulang dari
  `ML/model_kategori_linear.json` (artefak sumber tetap tinggal di `ML/`,
  tidak dikirim ke aplikasi).
- `flutter_litert` butuh Android `minSdk 24` — sudah disetel di HEAD.
- Katalog produk (`katalog_produk.json`) dan tabel aturan normalisasi
  (`text_normalization_id.json`) **tetap JSON**: keduanya tabel data, bukan
  bobot model. Klaim "0 JSON" berlaku untuk artefak model.

## Pendekatan yang dipertimbangkan

1. **Port selektif ke HEAD + kontrak biner baru (dipilih).** Basis HEAD
   (CV 12 tahap + `lr_union`), port denoise/parser dari `raka`, ganti kontrak
   aset. Risiko konflik rendah, satu stack model, memenuhi seluruh target.
2. **`git merge raka` literal.** Cepat di atas kertas, tetapi merge-base
   masih `82af837` (sebelum rebuild OCR): 1831 baris `image_quality.dart`
   berbeda, plus dua stack model (NB `.bin` vs LR TFLite) yang harus
   direkonsiliasi manual setelah merge.
3. **Minimal: JSON tetap sebagai fallback.** Hanya menambah denoise + `.bin`
   sebagai pelengkap. Paling kecil risikonya, tapi tidak memenuhi target
   "0 JSON" dan menyisakan 5,1 MB aset mati.

## Keputusan yang sudah disetujui

- Branch kerja: **`merge/arsitektur-gabungan`**, bukan `main`.
- Isi `.bin`: **kamus vektorisasi + metadata saja**; bobot hanya di `.tflite`.

## Keputusan yang saya ambil (silakan koreksi)

- **Katalog tetap JSON.** Memindahkannya ke `.bin` menambah parser biner baru
  untuk pencocokan fuzzy tanpa manfaat ukuran berarti (29 KB).
- **`linear_classifier.dart` dihapus** beserta test-nya: setelah JSON hilang,
  ia tidak punya bobot untuk dijalankan dan menjadi kode mati.
- **Test `synthetic_colored_receipt_test.dart` milik `raka` tidak di-port
  apa adanya** (bergantung pada binarisasi paper-colour versi lama). Sebagai
  gantinya: `image_denoise_test.dart` di-port, plus satu test fokus untuk
  `_removeSmallDarkBlobs` lewat `prepareBinarized`.
- **`eval_dataset_dummy.json` tetap** sebagai fixture evaluasi di `assets/`.

## Rancangan Teknis

### 1. Computer Vision (`lib/ocr/`)

- Baru: `lib/ocr/image_denoiser.dart` — port apa adanya dari `raka`
  (`DenoiseResult`, `noiseRatio`, `clean`, `_despeckle`).
- Ubah: `lib/ocr/image_quality.dart`
  - `prepareBinarized`: jalankan
    `ImageDenoiser.clean(decoded, threshold: 35, triggerRatio: 0.001)`
    sebelum grayscale (jalur ini upaya terakhir, boleh agresif).
  - Setelah `_clearBorderConnectedDark(binary)`: panggil
    `_removeSmallDarkBlobs(binary)` (komponen gelap dengan bounding box
    ≤6×6 dan area ≤24 dihapus; stroke teks lebih panjang/pipih sehingga aman).
  - Pertahankan binarisasi adaptive-mean HEAD (12 tahap) — bukan versi
    paper-colour `raka`.
- Pipeline 12 tahap yang ada (`prepare`, `ImagePipelineConfig`) tidak berubah.

### 2. Parser & corrector (`lib/ocr/`)

Port **hanya hunk penambahan** dari `raka` (`a072489`) di atas HEAD, tanpa
menghapus perilaku HEAD:

**`receipt_parser.dart`** (aditif):

- `_totalWords`, `_subtotalWords`, `_noiseWords`, `_savingsSummary`,
  `_itemCountWords`, `_changeWords`: tambahkan toleransi `tota[li]`, `disc`,
  `0isc`, `kerbali an`, `itern/iter/iten`, `dpp` **ke pola yang sudah ada**
  (jangan ganti seluruh pola).
- `_merchantStems`: sisipkan `alfami` sebelum `alfam` (Alfamidi vs Alfamart).
- Tambah `_isFooterBoundary` + pemutusan loop item saat baris visual sudah
  masuk footer setelah item pertama.
- Tambah `_attachedLabelAmount`: pisahkan `Disc.-4,800` / `Diskon:(1,300)`.

Yang **tidak** diambil dari `raka` (karena menghapus fitur HEAD):
`_alignColumnsToRows`/`_measureColumnShift`, fuzzy `_isTotalLabel`,
`_splitGluedAmounts`, jendela 3 baris, pack-size folding, dan pelebaran
`_paymentWords` yang menghapus `tendered|tender|kartu|card|edc|other`.

**`ocr_text_corrector.dart`** (aditif, masuk scope):

- Perluas regex `_keywordFixes` yang ada ke `TA[LI1i]`, tambah entri
  `TOTAL ITEM`, `KE(?:M|R)[B8]A[LI1i]{2}\s*AN` → `KEMBALIAN`,
  `[D0O][lI1i]SC\.?` → `DISC `.
- Tambah dukungan nominal bertanda minus di `_looksLikeAmount` /
  `_fixAmountToken` (`Disc.-4,800`).
- **Pertahankan** logika pack-size HEAD (`_joinSplitPackSizes`,
  `_isPackSize`, `_packSizeMask`, `_repairUnitLetters`) beserta test-nya.

**Test**: port **hanya test baru** dari `raka` (kasus `TOTAL 0isC`,
`KEMBALI AN`, footer, Alfamidi) sebagai tambahan; test HEAD yang ada
(`receipt_parser_shift_test`, pack-size, dll.) tetap dan harus hijau.

### 3. Kontrak biner `SRLR1` (`assets/model_kategori_linear.bin`)

Little-endian, tanpa padding, urutan tetap:

```
magic       5 byte  "SRLR1"
version     u16     1
flags       u8      bit0 = preprocessing flutter_id_v1 diterapkan
nBlocks     u16     harus 2
per blok (urutan: "word", lalu "char_wb"):
  nameLen       u8   + byte nama
  analyzerLen   u8   + byte analyzer ("word" | "char_wb")
  minN          u16
  maxN          u16
  flags         u8   bit0 sublinearTf, bit1 lowercase
  weight        f64
  tokenPatternLen u16 + byte (0 = tidak ada; hanya blok word)
  vocabSize     u32
  idfCount      u32  (harus == vocabSize)
  idf           f32 × idfCount
  entri vocab   × vocabSize: { index u32, termLen u16, term byte[...] }
nClasses    u16
kelas       × nClasses: { len u8, byte[...] }
nLabelMap   u16
labelMap    × nLabelMap: { len u8, label byte[...], categoryId u8 }
reviewThreshold f32
fallbackLen u8 + byte[...]
```

Validasi Dart saat muat: magic, versi, `nBlocks == 2`, `idfCount == vocabSize`
per blok, `nClasses > 0`, `sum(vocabSize) == dimensi input tensor TFLite`,
setiap `categoryId` di 1..9, `reviewThreshold` di 0..1. Kegagalan apa pun →
`debugPrint` + status tidak siap (fallback review), tidak pernah melempar.

Ukuran terukur dari artefak sekarang: string vocab ±152 KB, idf 120 KB,
indeks 120 KB → **±0,4 MB**.

### 4. Ekspor (`ML/export_binary.py` — baru)

- Membaca `ML/model_kategori_linear.json` (sumber kebenaran tetap di `ML/`).
- Menulis `smart_receipt/assets/model_kategori_linear.bin` sesuai format di
  atas, deterministik (vocabulary diurutkan berdasarkan indeks).
- `--verify`: mem-parse ulang `.bin` dengan parser Python independen, lalu
  merekonstruksi vektor fitur untuk 300 sampel fixture dan membandingkan
  argmax + probabilitas terhadap `ML/model_kategori_linear.json` (ambang
  `1e-4`).
- Bobot TFLite tetap diekspor `ML/export_tflite.py` (tidak berubah).

**Repoint skrip ML yang membaca aset aplikasi.** Empat skrip menunjuk
`smart_receipt/assets/model_kategori_linear.json` yang akan dihapus; ketujuhnya
diarahkan ke `ML/model_kategori_linear.json` (identik byte-per-byte):

| Berkas | Baris |
|---|---|
| `ML/gate_akhir.py` | `MODEL_JSON` |
| `ML/make_fixtures.py` | `MODEL_JSON` |
| `ML/uji_sinyal_nama.py` | `MODEL_JSON` |
| `ML/export_tflite.py` | `ASSET_JSON` |

Karena isinya identik, `artifact_sha256` di fixture dan seluruh angka gate
tidak berubah. `CATALOG_JSON`/`EVAL_ASSET` tetap menunjuk `assets/` karena
keduanya masih dikirim ke aplikasi.

### 5. `ItemClassifier` (`lib/ml/item_classifier.dart`)

- Aset: `weightsAsset = 'assets/model_kategori_linear.tflite'`,
  `contractAsset = 'assets/model_kategori_linear.bin'`,
  `catalogAsset`, `rulesAsset` tetap.
- Baru: `lib/ml/model_contract.dart` — parser `SRLR1` → `ModelContract`
  (dua `FeatureBlock`, `classes`, `labelToCategoryId`, `reviewThreshold`,
  `fallbackLabel`, `preprocessing`).
- `load()`: baca `.bin` (bytes) → `ModelContract` → `FeatureExtractor` →
  `LiteRtRunner.fromAsset` → `TfliteClassifier`. `isReady` hanya true bila
  kontrak **dan** TFLite siap.
- `loadFromBytes({required Uint8List contractBytes, required Map catalogJson,
  required Map rulesJson, TfliteRunner? runner})` untuk test. `runner` **wajib
  disuntik** pemanggil: test host memakai `LiteRtRunner.fromBuffer(tfliteBytes)`
  dengan isi `assets/model_kategori_linear.tflite`, atau `FakeRunner` untuk
  test logika murni. Kontrak `.bin` **tidak** bisa menjadi runner — keduanya
  berkas berbeda.
- `classify()`: normalisasi → katalog → dense `Float32List` → TFLite →
  `ItemPrediction` (confidence = probabilitas top-1, `needsReview` =
  `confidence < reviewThreshold`, vektor kosong selalu review).
- Hapus: jalur JSON, `_classifyWithTflite` fallback JSON, `LinearClassifier`,
  `_readAsset(modelAsset)`.
- `dispose()` menutup interpreter.

### 6. Test

Migrasi semua test yang membaca `ItemClassifier.modelAsset`:

| Test | Perubahan |
|---|---|
| `ml_shipped_model_test.dart` | muat lewat `loadFromBytes` + `LiteRtRunner.fromBuffer`; angka gate tidak berubah |
| `ml_parity_test.dart` | idem; tetap membandingkan fixture `model_parity_predictions.json` |
| `ml_item_classifier_test.dart` | ganti skenario "JSON gagal" → "TFLite gagal" (fallback review) |
| `ml_review_integration_test.dart` | idem |
| `category_regression_test.dart` | idem |
| `category_classification_scan_test.dart` | idem |
| `ml_feature_extractor_test.dart` | blok fitur dibaca dari `ModelContract`, bukan JSON |
| `ml_linear_classifier_test.dart` | **dihapus** bersama `linear_classifier.dart` |
| `ocr_text_corrector_test.dart` | tetap hijau (pack-size) + tambah kasus `0isC`/`KEMBALI AN` |
| `receipt_parser_test.dart` | tetap hijau + tambah kasus footer/Alfamidi |
| baru `model_contract_test.dart` | magic/versi/validasi/round-trip `.bin` |
| baru `ml_tflite_host_test.dart` | bukti `LiteRtRunner` memuat aset di host |

Gate yang harus tetap hijau: validasi coverage ≥0,60 & accepted ≥0,92; test
split; CORD 182 item (akurasi ≥0,78); paritas vs fixture; latensi <10 ms/item.

### 7. Dokumentasi

- `DOKUMENTASI.md` bagian ML: `.bin` + `.tflite`, tanpa JSON model.
- `ML/README.md`: cara ekspor + verifikasi `.bin`.
- `pubspec.yaml`: hapus aset JSON model, tambah `.bin`.

## Yang diserahkan ke builder

- Urutan penulisan field `.bin` di Dart vs Python harus persis; tambahkan
  test round-trip lintas-implementasi (Python menulis, Dart mem-parse) lewat
  fixture kecil yang di-commit.
- Cara menyuntik runner di test tanpa memuat native libs ganda.
- Penamaan field/kelas yang konsisten dengan gaya kode sekitar.
