# SmartReceipt — Dokumentasi Proyek Lengkap

> **SmartReceipt** adalah aplikasi pemindai struk belanja berbasis Flutter (Android/iOS) yang secara **offline di perangkat** membaca foto struk (OCR), mengekstrak item, jumlah, dan harga, mengklasifikasikan kategori setiap item dengan model Machine Learning, lalu menyimpannya ke database lokal untuk dianalisis (tren pengeluaran, breakdown kategori, dan prediksi pengeluaran bulanan).

---

## Daftar Isi

1. [Gambaran Umum](#1-gambaran-umum)
2. [Teknologi yang Digunakan](#2-teknologi-yang-digunakan)
3. [Struktur Direktori Proyek](#3-struktur-direktori-proyek)
4. [Penjelasan OCR Secara Lengkap](#4-penjelasan-ocr-secara-lengkap)
5. [Machine Learning: Pipeline & Klasifikasi Kategori](#5-machine-learning-pipeline--klasifikasi-kategori)
6. [Penjelasan Per File Kode](#6-penjelasan-per-file-kode)
7. [Lapisan Data & Arsitektur State](#7-lapisan-data--arsitektur-state)
8. [Layar (Screens)](#8-layar-screens)
9. [Pengujian](#9-pengujian)
10. [Dokumentasi Terkait](#10-dokumentasi-terkait)

---

## 1. Gambaran Umum

### Alur besar aplikasi

```
Foto Struk (kamera/galeri)
      |
      v
Preprocessing Citra (rotation, crop/homography, deskew, gamma,
                     shadow removal, denoise, CLAHE, unsharp mask)
      |
      v
OCR (Google ML Kit Text Recognition, offline on-device)
      |
      v
Koreksi Teks + Parsing Struk (keyword fuzzy, kandidat harga, rekonsiliasi TOTAL)
      |  -- jika lemah: retry varian gambar + voting nominal
      v
Klasifikasi Kategori per Item
  (normalisasi teks -> katalog produk -> TF-IDF + TFLite + gerbang review)
      |
      v
Layar Review & Edit (badge "Perlu Review", saran kategori)
      |
      v
Simpan ke SQLite -> Riwayat / Dashboard / Analisis / Prediksi / Ekspor CSV
```

### Fitur utama

- **Scan struk** dari kamera atau galeri, sepenuhnya offline.
- **Ekstraksi terstruktur**: nama toko, tanggal, nomor struk, item (nama, qty, harga satuan, total), pajak, subtotal, total, metode bayar.
- **Klasifikasi kategori otomatis** per item (15 label model -> 9 kategori aplikasi) dengan **TFLite** sebagai satu-satunya jalur inferensi model.
- **Gerbang review**: item dengan keyakinan rendah ditandai "Perlu Review".
- **Riwayat transaksi** dengan pencarian, filter kategori/tanggal/nominal, dan detail lengkap.
- **Analisis pengeluaran**: total per periode, breakdown kategori, tren bulanan.
- **Prediksi pengeluaran** bulan berikutnya dengan regresi linear OLS + metrik MAE/RMSE/R2.
- **Ekspor CSV** (satu baris per item).
- **Tema gelap/terang** dan **pilihan mata uang** (tampilan, tanpa konversi nilai).

---

## 2. Teknologi yang Digunakan

### Aplikasi (Flutter - `smart_receipt/`)

| Teknologi | Versi | Fungsi |
|---|---|---|
| **Flutter / Dart SDK** | SDK ^3.13.2 | Framework UI utama |
| **google_mlkit_text_recognition** | ^0.14.0 | OCR latin **offline on-device** (ML Kit) |
| **flutter_litert** | ^4.2.0 | Runtime **TFLite (LiteRT)** untuk inferensi model kategori on-device |
| **sqflite** | ^2.3.0 | Database SQLite lokal (`smart_receipt.db`) |
| **path / path_provider** | ^1.8.3 / ^2.1.0 | Path database & direktori dokumen |
| **image_picker** | ^1.0.4 | Ambil foto dari kamera/galeri |
| **image** | ^4.2.0 | Manipulasi piksel untuk pipeline computer vision |
| **provider** | ^6.1.0 | State management (`ReceiptProvider`, `ItemClassifier`) |
| **fl_chart** | ^0.66.0 | Grafik (sebagian chart juga dibuat CustomPainter sendiri) |
| **shared_preferences** | ^2.3.2 | Persistensi tema & mata uang |
| **intl** | ^0.19.0 | Format tanggal & angka |
| **uuid** | ^4.0.0 | ID unik |
| **share_plus** | ^13.3.1 | Berbagi hasil ekspor CSV |
| **flutter_lints** | ^6.0.0 | Lint (dev) |
| **sqflite_common_ffi** | ^2.4.3 | SQLite untuk unit test di desktop (dev) |
| **integration_test** | SDK | Integration test (dev) |

### Pipeline Machine Learning (`ML/` - Python)

| Teknologi | Fungsi |
|---|---|
| **Python 3** + **scikit-learn** | Pelatihan model (TF-IDF + regresi logistik softmax; eksperimen Naive Bayes, SVM linear/RBF, KNN, Random Forest) |
| **TensorFlow Lite / LiteRT** | Konversi model ke `.tflite` (`export_tflite.py`) |
| **joblib** | Artefak `.joblib` (eksperimen/historis) |
| **Dataset CORD v2** (CC-BY-4.0) | Struk asli untuk pelatihan/evaluasi (`import_cord.py`) |
| **Dataset sintetis Indonesia** | `Dataset_SmartReceipt_Sintetis.csv`, `Dataset_Katalog_Indonesia_Sintetis_v1.csv` |

### Aset model yang dibundel ke aplikasi

| Aset | Keterangan |
|---|---|
| `assets/model_kategori_linear.tflite` | **Bobot model** (graf Dense softmax 15 kelas) - satu-satunya jalur inferensi |
| `assets/model_kategori_linear.bin` | **Kontrak vektorisasi** biner `SRLR1`: kosakata, IDF, rentang n-gram, bobot blok, kelas, peta label, ambang review |
| `assets/text_normalization_id.json` | Aturan preprocessing teks Indonesia (`flutter_id_v1`) |
| `assets/katalog_produk.json` | Katalog produk untuk pencocokan exact/token-set/fuzzy |
| `assets/eval_dataset_dummy.json` | Dataset evaluasi gate akurasi |

---

## 3. Struktur Direktori Proyek

```
PBL_SmartReceipt/
|-- smart_receipt/              # Aplikasi Flutter
|   |-- lib/
|   |   |-- main.dart           # Entry point, provider, tema
|   |   |-- data/               # Adapter model DB -> model UI
|   |   |-- helpers/            # DatabaseHelper (SQLite)
|   |   |-- ml/                 # Klasifikasi kategori on-device
|   |   |-- models/             # Model data, kategori, filter, formatter
|   |   |-- navigation/         # Bottom nav & route util
|   |   |-- ocr/                # Seluruh pipeline OCR & parsing
|   |   |-- providers/          # ReceiptProvider (state global)
|   |   |-- screens/            # 13 layar aplikasi
|   |   |-- services/           # Ekspor CSV, penyimpanan gambar, analytics, forecast
|   |   |-- theme/              # Palet warna, tema, mata uang
|   |   `-- widgets/            # Widget UI dasar & chart
|   |-- assets/                 # Kontrak biner + TFLite, katalog, aturan normalisasi
|   |-- test/                   # Unit & widget test Dart
|   |-- integration_test/       # Harness akurasi OCR (emulator)
|   `-- OCR_TESTING.md          # Panduan pengukuran akurasi OCR
|-- ML/                         # Pipeline machine learning (Python)
|   |-- training.py, features.py, preprocessing.py, export_linear.py, export_tflite.py
|   |-- train_real_model.py, model_loader.py, catalog_lookup.py, import_cord.py
|   |-- report_*.py, gate_akhir.py, compare_models.py
|   |-- model_kategori_linear.json (sumber) -> .bin + .tflite (dikirim)
|   |-- export_binary.py         # ekspor kontrak SRLR1 -> .bin
|   |-- README.md, TFLITE_GUIDE.md
|   `-- uts/                    # Notebook eksperimen historis (per anggota)
|-- java-unit-test/             # Suite unit test Java (logika inti, Maven)
|-- androidTest/                # Suite UI test Espresso (Android)
`-- Document/                   # Laporan (Pengujian Espresso, Revisi, dll.)
```

---

## 4. Penjelasan OCR Secara Lengkap

OCR (Optical Character Recognition) adalah jantung aplikasi. Seluruh prosesnya **berjalan offline di perangkat** dan diorkestrasi oleh `OcrService` (`lib/ocr/ocr_service.dart`).

### 4.1 Tahap 1 - Pengambilan gambar

- `ScanReceiptScreen` menyediakan kamera/galeri via `image_picker`.
- `ReceiptImageStore.persist()` menyalin file dari direktori temporer ke `receipt_images/` di documents, agar foto tidak hilang dibersihkan sistem (terutama di iOS).

### 4.2 Tahap 2 - Preprocessing citra (`image_quality.dart`)

`ImagePreprocessor` menjalankan pipeline computer vision. **Urutan tahap fotometrik sengaja ditetapkan**, karena denoise *harus* mendahului sharpen:

| # | Tahap | Metode | Pemicu | Fungsi |
|---|---|---|---|---|
| 0 | Orientasi | EXIF `bakeOrientation` | selalu | foto tegak |
| 1 | Skala | cap 3000 px / upscale short edge 900 px | selalu | cukup piksel per karakter |
| 2 | Deskew | projection profile 2 tahap | selalu | teks kembali horizontal |
| 3 | Gamma | gamma dari mean -> 128 | mean < 82 | perbaiki eksposur gelap |
| 4 | Shadow removal | bagi dengan box-blur iluminasi | spread p95-p5 >= 40 | ratakan bayangan |
| 5 | Median 3x3 | median per kanal | sigma noise >= 4 | buang noise sensor |
| 6 | Local contrast (CLAHE) | 8x8 tile, clip 2.5 | selalu (bisa dimatikan) | kontras lokal |
| 7 | Unsharp mask | `orig + 1.2*(orig - blur)` | blur < 45 | pertajam tepi |
| 8 | Homography | 4 sudut kertas -> proyektif | jalur retry | koreksi perspektif |
| 9 | Morphology | closing 3x3 selalu; opening 3x3 hanya bila despeckle mati | jalur binarisasi | isi lubang; opening dilewati karena erosi 3x3 menghapus stroke 1-2 px |
| 10 | Despeckle binarisasi | hapus komponen gelap kecil | jalur binarisasi | bersihkan bintik sensor/JPEG yang lolos ambang |

Komponen penting lain di file ini:

- **`detectInkBounds` / `detectPaperBounds` / `containsReceiptPaper`** - deteksi tepi tinta/kertas untuk crop otomatis dan validasi bahwa struk benar-benar mengisi frame.
- **`ImagePipelineConfig`** - saklar per tahap; `ImagePipelineConfig.legacy` mematikan semua tahap revisi (dipakai untuk tabel ablasi). Tahap `despeckle` menjalankan `_removeSmallDarkBlobs` **sesudah** binarisasi: komponen gelap dengan bounding box <= 6 px dan area <= 24 px dihapus, sedangkan goresan huruf yang panjang tetap dipertahankan. Tidak ada median pra-binarisasi di jalur ini - median 3x3 mengganti tiap piksel stroke 1 px dengan tetangganya yang putih, sehingga menghapus justru teks tipis yang ingin diselamatkan. Saat `despeckle` aktif, morphological *opening* juga dilewati dan hanya *closing* yang jalan.
- **`ImageQualityReport`** - hasil pengukuran: brightness, blurScore (varians Laplacian), rotasi, `appliedStages`, dan daftar `issues` berbahasa Indonesia yang ditampilkan ke UI.
- **Penting**: `gaussianBlur` dan `grayscale` bekerja **in-place** - setiap pemakaian harus menyalin dulu via `img.Image.from(...)`, kalau tidak pembandingan "sebelum/sesudah" membandingkan gambar dengan dirinya sendiri.

### 4.3 Tahap 3 - OCR dengan ML Kit (`ocr_engine.dart`)

- `MlKitOcrEngine` membungkus **Google ML Kit Text Recognition (latin)** - model OCR berjalan penuh di perangkat, tanpa internet.
- Hasilnya `OcrRawResult`: daftar `OcrLine` (teks + **bounding box** piksel) + `fullText`. Struktur ini bebas tipe plugin supaya mudah di-unit-test.

### 4.4 Tahap 4 - Koreksi teks (`ocr_text_corrector.dart`)

`correctOcrText()` memperbaiki karakter pasca-OCR **per baris, dengan geometri dipertahankan**:

- Tabel regex keyword struk yang sering salah baca: `T0TAL`/`TOTAl` -> `TOTAL`, `0isC` -> `DISC`, `KEMBALI AN` -> `KEMBALIAN`, `TOTAL Iter` -> `TOTAL ITEM`.
- Deteksi token kuantitas x pengali (`1x`, `Ix`, `@8.500`).
- Pemisahan kolom kiri (nama item) / kanan (angka nominal) dengan pemindaian **dari kanan**.
- Nominal bertanda minus (`Disc.-4,800`) tetap dikenali sebagai angka.
- Proteksi ukuran kemasan (`85G`, `250S`) agar tidak dianggap nominal.

### 4.5 Tahap 5 - Parsing struk (`receipt_parser.dart`)

`ReceiptParser` (file terbesar, sekitar 2600 baris) mengubah teks mentah menjadi `ParsedReceipt` melalui 4 fase:

1. **Rows** - merekonstruksi baris visual dari *cell* ML Kit memakai bounding box (fallback: menggabungkan baris teks). Struk hasil cetak sering menyimpan nama dan harga sebagai cell terpisah.
2. **Classify** - menentukan peran tiap baris (item / total / bayar / diskon / noise) memakai keyword + **fuzzy matching**: skeleton konsonan (`BAYAR` -> `BYR`/`BTR`) + Levenshtein, juga untuk deteksi nama merchant. Varian salah baca seperti `T0TAl`, `KEMBALI AN`, dan `TOTAL Iter` dikenali; baris di bawah TOTAL diperlakukan sebagai footer, dan `Alfamidi` dipilih di atas `Alfamart`.
3. **Interpret** - setiap baris item menghasilkan **semua kandidat pembacaan** qty / harga satuan / harga total, karena urutan kolom printer struk berbeda-beda.
4. **Reconcile** - bila baris TOTAL ditemukan, dipilih kandidat yang jumlah itemnya tepat = **TOTAL - diskon**. Ini filter paling kuat terhadap salah baca angka.

### 4.6 Tahap 6 - Retry & voting (`ocr_service.dart` + `ocr_voting.dart`)

Jika hasil parse dinilai lemah (`_isWeak`), `OcrService` menjalankan **pipeline retry**:

1. Coba varian gambar lain: perspektif (homography) -> crop -> deskew.
2. Setiap attempt dikoreksi dan diparse ulang.
3. `ocr_voting.dart` melakukan **voting nominal antar varian**: baris varian dengan IoU (intersection-over-union bounding box) >= 0.6 yang sepakat >= 2 kali memenangkan nilai nominal. Hanya *trailing amount* yang boleh diganti - **nama item tidak pernah disentuh**.
4. `shouldReplaceCandidate` memilih hasil terbaik: skor parse lebih tinggi; bila seri, confidence rata-rata lebih tinggi (confidence `null` tidak pernah menang seri).

### 4.7 Tahap 7 - Klasifikasi kategori (lihat bagian 5)

Teks nama item diperluas dulu (`ocr_abbreviations.dart`: `GRG` -> `GORENG`, dll.), lalu diklasifikasikan oleh `ItemClassifier`.

### 4.8 Tahap 8 - Review, simpan, dan pasca

- `CategoryClassificationScreen` menampilkan hasil klasifikasi; item bermasalah jatuh ke "Perlu Review" (`needsReview`).
- `ReviewTransactionScreen` memungkinkan edit nama/qty/harga/kategori + lihat foto struk untuk verifikasi.
- Simpan -> `ReceiptProvider.addReceipt` -> SQLite.
- **Akurasi diukur** dengan `ocr_accuracy.dart` (CER - Character Error Rate, WER - Word Error Rate, dan skor nama item) via integration test di emulator; panduan lengkap ada di `smart_receipt/OCR_TESTING.md`.

### 4.9 Cuplikan kode utama & penjelasan fungsinya

#### `OcrService.process()` - orkestrator utama (`ocr_service.dart`)

```dart
Future<OcrScanResult> process(
  String sourcePath, {
  void Function(OcrStage stage)? onStage,
}) async {
  final Directory dir = await getTemporaryDirectory();

  // 1) PREPROCESSING: rapikan foto, tulis hasil ke file sementara
  onStage?.call(OcrStage.preprocessing);
  quality = await _preprocessor.prepare(
    sourcePath: sourcePath,
    outputPath: preparedPath,
  );

  // 2) RECOGNIZING: OCR dengan ML Kit, langsung dikoreksi & diparse
  final OcrRawResult rawFromEngine =
      await _engine.recognize(quality.preparedPath);
  raw = correctOcrText(rawFromEngine);
  parsed = _parser.parse(raw);

  // 3) RETRY: hasil lemah? coba varian gambar lain + voting nominal
  if (_isWeak(parsed)) {
    parsed = await _retryOcr(quality: quality, dir: dir, ...);
  }

  // 4) Validasi: tidak ada teks -> foto benar-benar memuat struk?
  if (raw.isEmpty) {
    paperFound = await _preprocessor.containsReceiptPaper(
      quality.detectionPath,
    );
    if (!paperFound) {
      throw OcrFailure('Struk tidak terdeteksi pada foto.', ...);
    }
  }

  // 5) Terakhir: galeri yang tersimpan miring -> coba putar 90 derajat,
  //    pertahankan hasil dengan skor parse lebih tinggi
  if (raw.lineCount < 5) {
    await _preprocessor.prepareRotated(preparedPath: ..., degrees: 90);
    if (ReceiptParser.scoreOf(rotatedParsed) >
        ReceiptParser.scoreOf(parsed)) {
      raw = rotatedRaw;
      parsed = rotatedParsed;
    }
  }
}
```

**Fungsi-fungsi penting di dalamnya:**

| Fungsi | Apa yang dilakukan |
|---|---|
| `_isWeak(parsed)` | Menilai apakah hasil parse "lemah" (item sedikit / total tidak ketemu) sehingga perlu retry. |
| `_retryOcr(...)` | Menjalankan varian gambar (perspektif -> crop -> deskew), koreksi + parse tiap percobaan, lalu voting antar varian. |
| `_preprocessor.prepare()` | Menjalankan pipeline citra; mengembalikan `ImageQualityReport`. |
| `containsReceiptPaper(path)` | Mengecek foto benar-benar memuat kertas struk -> pesan error yang tepat ke pengguna. |
| `prepareRotated(degrees: 90)` | Upaya terakhir untuk foto galeri yang tersimpan miring - ML Kit tidak auto-rotate. |

#### `ImagePreprocessor.prepare()` (`image_quality.dart`)

```dart
Future<ImageQualityReport> prepare({
  required String sourcePath,
  required String outputPath,
}) async {
  // 1) muat gambar + bake orientasi EXIF
  // 2) skala (cap 3000 px / upscale short edge 900 px)
  // 3) deskew (projection profile 2 tahap)
  // 4) tahap fotometrik bersyarat:
  //      gamma (low-light) -> shadow removal -> median denoise
  //      -> local contrast (CLAHE) -> unsharp mask
  // 5) deteksi tepi kertas/tinta -> crop / homografi 4-titik
  // 6) kembalikan report kualitas + path gambar siap OCR
}
```

#### `ReceiptParser.parse()` (`receipt_parser.dart`)

```dart
ParsedReceipt parse(OcrRawResult raw) {
  // 1) ROWS      : rekonstruksi baris visual dari cell ML Kit via bounding box
  // 2) CLASSIFY  : peran baris (item/total/bayar/diskon/noise)
  //               keyword + fuzzy (skeleton konsonan + Levenshtein)
  // 3) INTERPRET : setiap baris item -> semua kandidat qty/unit/total
  // 4) RECONCILE : pilih kandidat yang jumlahnya = TOTAL - diskon
}
```

#### `ItemClassifier.classify()` (`item_classifier.dart`)

```dart
Future<ItemPrediction> classify(
  String rawText, {
  String? rawCategoryName,
}) async {
  // 1) normalisasi teks SEKALI (slang, singkatan, satuan)
  // 2) cek katalog: exact -> token-set -> fuzzy
  // 3) TF-IDF union dari kontrak biner .bin (FeatureExtractor)
  // 4) TFLite: satu-satunya jalur inferensi model
  // 5) softmax -> mapping 15 label -> 9 kategori aplikasi
  // 6) confidence < review_threshold -> needsReview = true
  //    kontrak/model gagal dimuat -> fallback "Lainnya" + needsReview = true
}
```

---

## 5. Machine Learning: Pipeline & Klasifikasi Kategori

### 5.1 Model produksi

- **Regresi Logistik softmax (15 label)** di atas fitur **TF-IDF union**: `word` n-gram 1-2 + `char_wb` n-gram 2-5.
- Artefak:
  - `model_kategori_linear.tflite` - **bobot model** on-device (graf `Dense(15, softmax)` LiteRT); satu-satunya jalur inferensi.
  - `model_kategori_linear.bin` - **kontrak vektorisasi** biner `SRLR1`: kosakata, IDF, rentang n-gram, bobot blok, daftar kelas, peta label -> id kategori, ambang review, label fallback. Bobot tidak ada di sini.
- Tidak ada lagi fallback JSON: kontrak `.bin` dan bobot `.tflite` diekspor dari sumber yang sama di `ML/model_kategori_linear.json`, jadi keduanya tidak bisa menyimpang.
- Lapisan tambahan: **katalog produk** (`katalog_produk.json`) dicocokkan *sebelum* model.

### 5.2 Alur inferensi di aplikasi (`ItemClassifier.classify`)

```
nama item mentah (hasil OCR)
   |  1. normalisasi teks Indonesia (text_normalizer.dart, aturan flutter_id_v1)
   v
   |  2. CatalogMatcher: exact -> token-set -> fuzzy (Levenshtein)
   +-- cocok -> kategori katalog, confidence tinggi
   v (tidak cocok)
   |  3. FeatureExtractor (TF-IDF union, dibaca dari kontrak .bin)
   v
   |  4. TFLite (TfliteClassifier) - satu-satunya jalur inferensi model
   v
   |  5. softmax 15 label -> mapping ke 9 kategori aplikasi
   v
   |  6. Gerbang review: confidence < review_threshold (0.37 dari kontrak .bin)
   v
ItemPrediction { label, categoryId, confidence, needsReview, source }
```

- `source` menunjukkan asal prediksi: `model` / `tflite` / `katalog` / `fallback`.
- **Tidak pernah melempar exception**: model gagal / aset hilang -> prediksi fallback "Lainnya" + `needsReview: true`. Aplikasi tetap jalan tanpa model.

### 5.3 Pipeline pelatihan (Python, folder `ML/`)

Perintah reproduksi (detail penuh di `ML/README.md`):

```bash
cd ML
python -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python import_cord.py        # sekali: unduh CORD v2 -> 2 CSV
.venv/bin/python train_real_model.py --real-train   # WAJIB --real-train
.venv/bin/python export_binary.py      # kontrak SRLR1 -> assets/*.bin (+ --verify)
.venv/bin/python export_tflite.py      # bobot -> assets/*.tflite
.venv/bin/python make_fixtures.py      # fixture uji Dart
```

- `--real-train` **wajib**: tanpa struk asli CORD, model runtuh saat menghadapi struk nyata.
- `preprocessing.py` adalah **satu-satunya** sumber aturan preprocessing - padanan 1:1 dengan `text_normalizer.dart` (aturan diekspor ke `text_normalization_id.json`).
- `export_linear.py::replay` adalah **oracle paritas**: hasil ekspor harus identik dihitung di Python maupun Dart.

### 5.4 Perbandingan algoritma (eksperimen)

`compare_models.py` + notebook `uts/` membandingkan **Naive Bayes, SVM linear, SVM RBF, KNN, Random Forest** pada fitur TF-IDF yang identik. Hasil di `hasil_perbandingan_model.csv` / `report_comparison.csv`. Regresi logistik linear dipilih sebagai produksi; SVM RBF tidak dikirim (tidak layak on-device, hanya laporan). Notebook `uts/` bersifat **historis** (dokumentasi model Naive Bayes lama), bukan deskripsi pipeline sekarang.

### 5.5 Metrik & gate

- `gate_akhir.py` -> `hasil_gate_akhir.json`: gate akurasi akhir pada 182 item CORD test.
- `report_metrics.py` -> confusion matrix (`report_confusion_15.png`, `report_confusion_9.png`) dan `report_metrics.json`.
- `evaluate_noise.py` - ketahanan model terhadap noise OCR.

---

## 6. Penjelasan Per File Kode

### 6.1 `lib/main.dart`

Entry point. Membuat `ThemeController` & `CurrencyController`, menyusun `MultiProvider`:
- `ChangeNotifierProvider<ReceiptProvider>` - memuat data SQLite saat start.
- `Provider<ItemClassifier>` (`lazy: false`) - kontrak `.bin` + bobot `.tflite` (total sekitar 2,2 MB) dimuat di background tanpa menahan splash; `load()` tidak pernah throw.

Home awal: `SplashScreen`.

### 6.2 `lib/ml/` - Klasifikasi kategori

| File | Isi & fungsi |
|---|---|
| `text_normalizer.dart` | `IndonesianTextPreprocessor`: 3 tahap (cleaning -> tokenization -> normalization slang/singkatan/unit/stopword). Aturan dari aset JSON dengan fallback built-in. API: `loadFromAsset`, `loadFromRules`, `process`, `normalize`. |
| `catalog_matcher.dart` | Port Dart dari `ML/catalog_lookup.py`. Pencocokan 3 tingkat: exact -> token-set -> fuzzy (Levenshtein, hanya kueri 1 token; tie-break categoryId terkecil lalu nama). |
| `feature_extractor.dart` | Reproduksi TF-IDF `word` + `char_wb` dari kontrak biner `.bin` (analyzer, n-gram, idf, kosakata, bobot blok) - kontrak dengan `export_linear.py::replay`. `transform()` -> sparse vector. |
| `model_contract.dart` | Parser biner `SRLR1`: kosakata, IDF, kelas, peta label, ambang review, label fallback. Melempar `FormatException` pada berkas rusak. |
| `tflite_classifier.dart` | `TfliteRunner` (abstrak, injectable untuk test), `LiteRtRunner` (produksi via flutter_litert), `TfliteClassifier`: sparse -> dense Float32 -> softmax. |
| `item_classifier.dart` | **Titik masuk inferensi** (urutan lengkap di bagian 5.2). Enum `ItemPredictionSource`, kelas `ItemPrediction`. |
| `suggested_category.dart` | Saran kategori untuk item yang diketik manual di layar review; null bila model belum siap/input kosong/confidence 0. |

### 6.3 `lib/ocr/` - Pipeline OCR

| File | Isi & fungsi |
|---|---|
| `ocr_service.dart` | **Orkestrator end-to-end**: `process()` -> preprocess -> OCR (+koreksi) -> parse; bila lemah -> retry varian + voting; pilih kandidat terbaik. Tipe: `OcrScanResult`, `OcrFailure`, `OcrStage`. |
| `image_quality.dart` | Pipeline computer vision (tabel tahap di bagian 4.2), deteksi kertas/tinta, deskew, homography, `ImagePipelineConfig`, `ImageQualityReport`. |
| `ocr_engine.dart` | `OcrEngine` (interface) + `MlKitOcrEngine` (ML Kit latin, offline). |
| `ocr_raw_text.dart` | Tipe data `OcrRawResult` / `OcrLine` (teks + bounding box), bebas plugin agar testable. |
| `ocr_text_corrector.dart` | Koreksi karakter per baris: keyword regex, lookalike O/l/S -> 0/1/5, pemisahan kolom nama/angka dari kanan, proteksi ukuran kemasan. |
| `receipt_parser.dart` | `ReceiptParser` (sekitar 2600 baris): Rows -> Classify (keyword + fuzzy) -> Interpret (kandidat angka) -> Reconcile (terhadap TOTAL - diskon). |
| `ocr_voting.dart` | Voting nominal lintas varian OCR (IoU >= 0.6, konsensus >= 2); hanya trailing amount yang boleh diganti. |
| `ocr_abbreviations.dart` | Ekspansi singkatan minimarket (`GRG` -> `GORENG`) sebelum teks masuk classifier. |
| `ocr_accuracy.dart` | Harness metrik akurasi: `levenshteinDistance`, CER, WER, skor nama item. |

### 6.4 `lib/data/`, `lib/helpers/`, `lib/models/`

| File | Isi & fungsi |
|---|---|
| `helpers/database_helper.dart` | `DatabaseHelper` (singleton) - SQLite `smart_receipt.db` v3, 3 tabel (skema di bagian 7), migrasi kategori kanonik, CRUD lengkap. |
| `data/receipt_adapter.dart` | Konversi `db.Receipt` -> `ui.Transaction`; satu-satunya tempat kedua model bertemu; id stabil seperti `TRX007`. |
| `models/categories.dart` | **Single source of truth** 9 kategori kanonik (`kAppCategories`), id fallback "Lainnya", mapping 15 label model <-> 9 kategori. |
| `models/models.dart` | Formatter (`formatRupiah`, tanggal), `Category` (ikon+warna UI), `TransactionItem`, `Transaction`. |
| `models/receipt_model.dart` | Model DB: `Category`, `Transaction`, `Receipt` (store, tanggal, total, pajak, subtotal, metode bayar, no. struk, path foto, teks OCR, status, catatan), `MonthlyTotal`. |
| `models/receipt_filter.dart` | `ReceiptFilter`: kriteria filter riwayat + `matches()`, `summaryOf()`, `copyWith()` - dipakai bersama list, filter bar, dan ekspor CSV. |

### 6.5 `lib/providers/` & `lib/services/`

| File | Isi & fungsi |
|---|---|
| `providers/receipt_provider.dart` | `ReceiptProvider extends ChangeNotifier` - single source of truth struk tersimpan; agregat dihitung ulang di Dart (`_recompute`) via `SpendingAnalytics`. API: load/add/update/delete + query per bulan/kategori. |
| `services/spending_analytics.dart` | Static & pure: `totalBetween`, `countBetween`, `byCategory`, `monthlyTotals`; berbasis `transactionDate` (tanggal cetak struk), bukan `created_at`. |
| `services/spending_forecaster.dart` | `SpendingForecaster`: regresi linear OLS `y = a + b*x` atas total bulanan + MAE/RMSE/R2; minimal 3 bulan data, kurang -> `ForecastResult.insufficient`. |
| `services/receipt_export_service.dart` | CSV **satu baris per item** dengan kolom tetap; `buildCsv` murni (mudah dites), `writeCsv` ke documents, nama file bertimestamp. |
| `services/receipt_image_store.dart` | Persist foto struk ke `receipt_images/` di documents agar tahan purge iOS. |

### 6.6 `lib/theme/`, `lib/navigation/`, `lib/widgets/`

| File | Isi & fungsi |
|---|---|
| `theme/app_colors.dart` | `AppPalette` (palet light & dark statis) + `AppColors` (getter statis mengikuti palet aktif). |
| `theme/theme_controller.dart` | `ThemeController` (system/light/dark, persist ke SharedPreferences) + `ThemeScope` (`InheritedNotifier`, `watch()`). |
| `theme/currency_controller.dart` | `CurrencyController` + `CurrencyOption` (simbol saja, **tanpa konversi nilai**) + `CurrencyScope`. |
| `navigation/app_nav.dart` | Bottom nav 4 tab: Beranda, Riwayat, Analisis, Pengaturan; pembuka alur scan. |
| `navigation/app_route.dart` | `InstantPushPageRoute`: push instan (durasi 0), pop tetap beranimasi. |
| `widgets/app_widgets.dart` | Komponen dasar: `AppTopBar`, `CircleIconButton`, `SectionHeader`, `PrimaryButton`, `SecondaryButton`. |
| `widgets/charts.dart` | `TrendLineChart` + `_LinePainter`: line chart **CustomPainter tanpa package** pihak ketiga. |
| `widgets/receipt_mock.dart` | Placeholder struk bergaya kertas. |
| `widgets/receipt_photo_preview.dart` | Thumbnail foto struk (fallback file hilang + Hero) dan viewer full-screen pinch-zoom/pan. |

---

## 7. Lapisan Data & Arsitektur State

### Skema SQLite (`smart_receipt.db`, versi 3)

```
categories(id PK, name, icon, color)
  seed dari kAppCategories (9 kategori kanonik, id eksplisit)

receipts(id PK, store_name, store_address, transaction_date,
         total_amount, tax_amount, subtotal, payment_method,
         receipt_number, image_path, ocr_text,
         status DEFAULT 'processed', notes, created_at)

transactions(id PK, receipt_id FK -> receipts ON DELETE CASCADE,
             category_id FK -> categories,
             item_name, quantity, unit_price, total_price,
             discount DEFAULT 0, notes, created_at)
```

### Arsitektur state

- **`provider`** untuk data global: `ReceiptProvider` (struk) dan `ItemClassifier` (model ML).
- **`ChangeNotifier` + `InheritedNotifier`** untuk tema (`ThemeScope`) dan mata uang (`CurrencyScope`).
- **State lokal** `setState` di dalam layar.
- Aliran data satu arah: layar membaca dari `ReceiptProvider`; mutasi hanya lewat API provider yang menulis ke SQLite lalu `notifyListeners()`.

---

## 8. Layar (Screens)

| # | File | Peran |
|---|---|---|
| 1 | `splash_screen.dart` | Splash; menunggu inisialisasi -> dashboard. |
| 2 | `scan_receipt.dart` | Kamera/galeri (`image_picker`), viewfinder, tips. |
| 3 | `ocr_processing.dart` | Menjalankan pipeline OCR dengan progress per `OcrStage`, preview, peringatan kualitas (blur/gelap/rotasi), panel teks mentah. |
| 4 | `review_transaction.dart` | Layar review/edit hasil OCR (item editable, badge "Perlu Review", saran kategori, foto struk); juga dipakai mengedit struk tersimpan (`ReviewTransactionScreen.edit`). Simpan -> `ReceiptProvider.addReceipt`. |
| 5 | `category_classification.dart` | Mengklasifikasi tiap item via `ItemClassifier` (fungsi murni `classifyItems`), meneruskan `ItemPrediction` ke review. |
| 6 | `transaction_saved.dart` | Konfirmasi tersimpan. |
| 7 | `transaction_history.dart` | Riwayat: pencarian, chip kategori, tombol filter berbadge, thumbnail foto. |
| - | `transaction_filter_sheet.dart` | Sheet filter lanjutan (rentang tanggal dengan kalender buatan sendiri, rentang nominal) -> `ReceiptFilter`. |
| 8 | `transaction_detail.dart` | Detail transaksi, foto zoomable untuk verifikasi, pintu masuk edit. |
| 9 | `analysis.dart` | Analisis: pemilih periode, kartu total, statistik, breakdown kategori, tren. |
| 10 | `spending_prediction.dart` | Prediksi pengeluaran via `SpendingForecaster` (OLS) + metrik; kartu "data kurang" bila < 3 bulan. |
| 11 | `empty_state.dart` | `EmptyStateView` reusable. |
| 12 | `settings.dart` | Profil, dark mode, mata uang, link. |

---

## 9. Pengujian

| Suite | Lokasi | Isi |
|---|---|---|
| Unit/widget test Dart | `smart_receipt/test/` | Parser OCR, pipeline citra, classifier (TFLite + paritas kontrak biner), filter, export, currency, dsb. |
| Integration test OCR | `smart_receipt/integration_test/` | Harness akurasi CER/WER di emulator (lihat `OCR_TESTING.md`). |
| Unit test Java | `java-unit-test/` (Maven) | Logika inti yang diporting: parser struk, analytics, forecaster, formatter (`pom.xml`, `mvnw`). |
| UI test Espresso | `androidTest/` (Java) | Uji UI Android per layar: Dashboard, Scan, Review, History, Detail, Analysis, Prediction, Settings, resilience. |

Menjalankan test Dart:

```bash
cd smart_receipt
flutter test          # semua unit/widget test
dart analyze          # harus "No issues found!"
```

---

## 10. Dokumentasi Terkait

| Dokumen | Isi |
|---|---|
| `ML/README.md` | Pipeline ML lengkap: diagram inferensi, peran tiap file, perintah reproduksi, catatan artefak. |
| `ML/TFLITE_GUIDE.md` | Panduan migrasi TFLite: spesifikasi, arsitektur inferensi (TF-IDF tetap di Dart, bobot di `.tflite`). |
| `smart_receipt/OCR_TESTING.md` | Harness pengukuran akurasi OCR: CER/WER, setup emulator, set held-out A-E. |
| `Document/` | Laporan pengujian Espresso, revisi dosen, dsb. |
| `ML/uts/` | Notebook eksperimen historis per anggota (Naive Bayes, SVM, KNN, Random Forest). |
