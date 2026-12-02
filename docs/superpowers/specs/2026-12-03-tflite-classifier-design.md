# Ganti Model JSON dengan TFLite — Design

**Tanggal:** 2026-12-03
**Branch:** `ml/tflite-classifier` (dibuat dari `rebuild/ocr`)
**Ukuran:** proyek kecil–menengah

## Intent

Aplikasi memuat classifier kategori dari **`.tflite`** (LiteRT) sebagai jalur
utama, dengan model JSON lama sebagai fallback. Model yang dikonversi adalah
**LR union** (`features.build_features()` union word+char_wb → LR softmax),
yang paritasnya dengan sklearn sudah terbukti sempurna:

```
n=781 max|proba diff|=3.56e-07 argmax agreement=1.0000 PARITY OK
```

SVM RBF **tidak** dikonversi (mustahil secara teknis: dense 2,0 GB, TFLite
tidak punya operator RBF kernel + voting one-vs-one). Ia tetap varian laporan
di `hasil_perbandingan_model.csv`.

## Keputusan yang sudah disetujui

- Paket runtime: **`flutter_litert` ^4.2.0** (Google, Nov 2026, native libs
  auto-bundled, API `Interpreter` klasik source-compatible dengan
  `tflite_flutter`).
- **TFLite utama, JSON fallback**: bila `.tflite` gagal dimuat, jatuh ke
  `model_kategori_linear.json`; bila itu juga gagal, jatuh ke fallback
  prediksi seperti sekarang. Rollback perangkat tetap bisa.

## Goals

1. `smart_receipt/assets/model_kategori_linear.tflite` ada (±1,7 MB, dari
   `ML/export/lr_union.tflite`), terdaftar di `pubspec.yaml`.
2. Mesin baru `smart_receipt/lib/ml/tflite_classifier.dart` yang memuat
   `.tflite` lewat `flutter_litert` `Interpreter.fromAsset`, menerima vektor
   sparse fitur dari `FeatureExtractor` yang **sama** (fitur tetap dihitung di
   Dart — TFLite tidak bisa TF-IDF), mengonversi sparse → dense `Float32List`
   [1×30000], dan mengembalikan distribusi 15 kelas.
3. `ItemClassifier` mencoba `.tflite` lebih dulu; gagal → JSON path lama.
   Perilaku API publik `classify()` tidak berubah.
4. `review_threshold` dan `label_to_category_id` tetap dibaca dari JSON —
   keduanya metadata kebijakan, bukan bobot model.
5. Test paritas Dart: prediksi TFLite vs prediksi JSON pada fixture
   `eval_dataset_dummy.json` harus identik argmax-nya (toleransi probabilitas
   1e-4).
6. Gate akurasi yang ada (`ml_shipped_model_test.dart`) tetap hijau tanpa
   diubah angkanya.

## Non-goals

- Tidak menyentuh model OCR (ML Kit) maupun pipeline pelatihan.
- Tidak mengubah SVM RBF: tetap varian laporan, tidak diekspor.
- Tidak menambah GPU/NPU delegate — CPU (XNNPACK) cukup; model cuma satu
  layer Dense.
- Tidak menghapus `model_kategori_linear.json` dari aset (masih fallback +
  sumber metadata review_threshold/label map).

## Anti-goals

- Tidak mengklaim aplikasi "lebih akurat" — modelnya identik, hanya format
  eksekusinya berubah.
- Tidak menyembunyikan jalur fallback: bila app jalan via JSON karena TFLite
  gagal, harus terlihat di debug log (dan tersedia di test).

## Constraints

- `flutter_litert` butuh Android `minSdk 24`. Periksa
  `android/app/build.gradle.kts` dan naikkan bila perlu.
- `flutter_litert` tidak mendukung flutter test di host (native libs tidak
  dimuat di VM Dart biasa). Semua test Dart harus bisa memakai jalur JSON
  fallback; jalur TFLite diuji dengan **abstraksi antarmuka**, bukan
  `Interpreter` nyata: buat `abstract class TfliteRunner` dengan implementasi
  `LiteRtRunner` (produksi) dan `FakeRunner` (test). Test paritas pakai
  `FakeRunner` yang diisi hasil Python.
- Konversi ulang model harus bisa dijalankan ulang: `ML/export_linear.py`
  tetap satu sumber resep; tambah fungsi ekspor TFLite ke `ML/export_tflite.py`
  (baru) yang membaca `model_kategori_linear.joblib` dan menulis
  `model_kategori_linear.tflite`. TensorFlow adalah dev-dependency Python
  (tidak masuk requirements runtime ML).
- Eksekusi `Interpreter` sinkron dan bisa memblokir UI thread; karena model
  sangat kecil (<1 ms per item di JSON path sekarang, TFLite sendiri jauh di
  bawah 10 ms/item), sinkron di isolate utama masih aman; kalau ternyata
  lambat, naikkan ke `IsolateInterpreter`.

## Pendekatan yang dipertimbangkan

1. **Abstraksi `TfliteRunner` + fallback JSON** (dipilih). Test Dart tetap
   jalan di host tanpa native libs; produksi tetap satu jalur kode.
   Trade-off: ada satu lapisan indireksi.
2. Bungkus `Interpreter` langsung di `ItemClassifier` tanpa abstraksi.
   Lebih sedikit kode, tapi semua test Dart yang menyentuh `ItemClassifier`
   akan butuh native libs → gagal di host.
3. Hapus jalur JSON sepenuhnya. Lebih ringan, tapi rollback perangkat
   mustahil dan semua test akurasi lama harus ditulis ulang.

## Struktur berkas

- Create: `ML/export_tflite.py` — ekspor `.tflite` dari joblib produksi.
- Create: `smart_receipt/lib/ml/tflite_classifier.dart` — abstraksi runner +
  implementasi LiteRT + classifier.
- Modify: `smart_receipt/lib/ml/item_classifier.dart` — coba TFLite, fallback
  JSON.
- Modify: `smart_receipt/pubspec.yaml` — tambah `flutter_litert` + aset.
- Modify: `smart_receipt/android/app/build.gradle.kts` — `minSdk 24` bila
  perlu.
- Create: `smart_receipt/test/ml_tflite_classifier_test.dart` — test paritas
  dengan `FakeRunner`.
- Modify: `ML/README.md` — dokumentasi konversi + paritas.

## Yang diserahkan ke builder

- Detail API `flutter_litert` `Interpreter` (input/output tensor shape) —
  dibaca dari model saat runtime.
- Menentukan cara paling idiomatis men-cache `Interpreter` di
  `ItemClassifier` agar tidak reload tiap `classify()`.
