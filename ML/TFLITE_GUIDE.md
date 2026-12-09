# Panduan TFLite Classifier — Branch `ml/tflite-classifier`

Dokumentasi lengkap migrasi model klasifikasi kategori item dari **JSON linear-softmax** ke **TFLite (LiteRT)** sebagai jalur utama, dengan JSON sebagai fallback.

---

## 1. Ringkasan

| Aspek | Nilai |
|---|---|
| Branch | `ml/tflite-classifier` (dibuat dari `rebuild/ocr`) |
| Spec | `docs/superpowers/specs/2026-12-03-tflite-classifier-design.md` |
| Plan | `docs/superpowers/plans/2026-12-03-tflite-classifier.md` |
| Model yang dikonversi | LR union (TF-IDF word 1-2gram + char_wb 2-5gram → Regresi Logistik softmax) |
| Runtime on-device | `flutter_litert` ^4.2.0 (Google LiteRT, native libs auto-bundled) |
| Aset TFLite | `smart_receipt/assets/model_kategori_linear.tflite` — **1.801.380 byte** |
| Aset fallback | `smart_receipt/assets/model_kategori_linear.json` — 4,88 MiB |
| Android minSdk | **24** (syarat `flutter_litert`) |

**Poin penting:** modelnya **identik** — bobot, fitur, dan hasil prediksinya sama. Yang berubah hanya **format eksekusi inferensinya** (dari perhitungan dot-product di Dart murni, ke graf `Dense(15, softmax)` di LiteRT). Tidak ada klaim peningkatan akurasi.

---

## 2. Arsitektur

```text
Teks item hasil OCR
  -> TextNormalizer (flutter_id_v1)                    [Dart]
  -> Katalog produk (exact / token-set / fuzzy)         [Dart]  -- cocok --> Kategori
  -> jika tidak cocok:
       FeatureExtractor: TF-IDF word + char_wb (union)  [Dart]  ← tetap dihitung di Dart,
       sparse [1×30000] -> dense Float32 [1×30000]              TFLite tidak bisa TF-IDF
       -> TfliteClassifier via TfliteRunner (LiteRT)    [.tflite]
       -> softmax 15 kelas
  -> gerbang review (review_threshold = 0.37 dari JSON)
  -> Kategori / "Perlu Review"
```

Tiga lapisan klasifikasi tetap urut: **katalog → model → fallback**.

### Mengapa fitur tetap dihitung di Dart?

TFLite tidak punya operator TF-IDF. Yang bisa dikonversi ke graf TFLite hanyalah
lapisan linear terakhir (Dense + softmax). Jadi `.tflite` hanya menerima vektor
dense float32 [1×30000] dan mengembalikan logits/probabilitas 15 kelas.

### Pola abstraksi `TfliteRunner`

```text
abstract class TfliteRunner          ← antarmuka: run(Float32List) -> Float32List, close()
├── LiteRtRunner                     ← produksi: membungkus Interpreter (flutter_litert)
└── FakeRunner (di test)             ← diisi hasil Python; host test tidak punya native libs
```

`flutter_litert` **tidak bisa jalan di `flutter test` di host** (native libs tidak
dimuat di VM Dart biasa). Karena itu semua test Dart memakai jalur JSON atau
`FakeRunner`; tidak ada file test yang mengimpor `flutter_litert`.

---

## 3. Alur data inferensi (produksi)

1. `ItemClassifier` dimuat saat startup.
2. Coba muat `assets/model_kategori_linear.tflite` via
   `LiteRtRunner.fromAsset()` → `TfliteClassifier`.
3. `classify(rawText)` async:
   - normalisasi teks (`TextNormalizer`);
   - cek katalog (`CatalogMatcher`) — kalau cocok, selesai;
   - hitung fitur TF-IDF union di Dart (`FeatureExtractor`);
   - sparse → dense `Float32List(30000)`;
   - `TfliteClassifier.predictDense()` → distribusi 15 kelas;
   - terapkan `review_threshold` + `label_to_category_id` (dibaca dari **JSON** —
     keduanya metadata kebijakan, bukan bobot model).
4. **Fallback berlapis:** `.tflite` gagal dimuat → jalur JSON
   (`LinearClassifier`, perhitungan Dart murni); itu pun gagal → fallback
   prediksi. Setiap jatuh ke JSON dicatat lewat `debugPrint`.

---

## 4. Berkas utama

| Berkas | Peran |
|---|---|
| `ML/export_tflite.py` | Konversi `model_kategori_linear.joblib` → `.tflite` (TensorFlow = dev-dependency, hanya konversi) |
| `ML/export_linear.py` | Satu sumber resep model + oracle paritas Python↔Dart (`replay()`) |
| `ML/features.py` | Ekstraktor TF-IDF union word + char_wb (referensi Python) |
| `smart_receipt/lib/ml/tflite_classifier.dart` | `TfliteRunner` (abstract), `LiteRtRunner` (produksi), `TfliteClassifier` |
| `smart_receipt/lib/ml/item_classifier.dart` | Orkestrator; coba `.tflite` dulu, fallback JSON. API `classify()` tidak berubah (hanya jadi async) |
| `smart_receipt/lib/ml/feature_extractor.dart` | TF-IDF union di Dart (paritas dengan `features.py`) |
| `smart_receipt/lib/ml/linear_classifier.dart` | Jalur JSON fallback |
| `smart_receipt/assets/model_kategori_linear.tflite` | Model TFLite produksi (1,8 MB) |
| `smart_receipt/assets/model_kategori_linear.json` | Fallback + metadata (`review_threshold`, `label_to_category_id`) |
| `smart_receipt/test/fixtures/tflite_parity.json` | 300 sampel hasil Python untuk uji paritas Dart |

---

## 5. Bukti paritas (model TFLite ≡ model JSON)

| Uji | Hasil |
|---|---:|
| `softmax(intercept)` TFLite vs replay JSON (Python-side) | max diff **2,98e-08** |
| 300 sampel eval (TFLite vs JSON, Dart-side) | max prob diff **1,82e-07**, **0 ketidaksesuaian argmax** |
| Paritas sklearn↔Dart model dasar | max \|proba diff\| 3,56e-07, agreement 1,0000 |

Toleransi paritas Dart ditetapkan **1e-4**; hasil aktual jauh di bawah itu.

---

## 6. Mengapa SVM RBF tidak ikut dikonversi

SVM RBF (varian perbandingan di `ML/hasil_perbandingan_model.csv`) **mustahil**
diekspor ke TFLite:

1. Vektor support-nya dense: 17.784 × 30.000 float32 ≈ **2,0 GB**.
2. TFLite builtins tidak punya operator RBF kernel maupun voting one-vs-one.

Jadi SVM tetap **report-only** — hanya angka di tabel perbandingan, bukan aset aplikasi.

---

## 7. Cara mereproduksi (end-to-end)

```bash
# 1) Lingkungan Python ML
cd ML
python -m venv .venv && .venv/bin/pip install -r requirements.txt

# 2) Data struk asli (sekali saja)
.venv/bin/python import_cord.py

# 3) Latih + ekspor model JSON produksi (WAJIB --real-train)
.venv/bin/python train_real_model.py \
  --base Dataset_SmartReceipt_Sintetis.csv \
  --catalog Dataset_Katalog_Indonesia_Sintetis_v1.csv \
  --real-train real_struk_train.csv \
  --real-test real_struk_indonesia.csv \
  --output model_kategori_linear.json
cp model_kategori_linear.json ../smart_receipt/assets/model_kategori_linear.json

# 4) Konversi JSON/joblib -> TFLite
.venv/bin/python export_tflite.py
# -> tulis ../smart_receipt/assets/model_kategori_linear.tflite

# 5) Segarkan fixture uji Dart (termasuk tflite_parity.json)
.venv/bin/python make_fixtures.py

# 6) Sisi Flutter
cd ../smart_receipt
flutter pub get
flutter test                # semua test pakai jalur JSON / FakeRunner
flutter run                 # di device: LiteRtRunner aktif, fallback tersedia
```

---

## 8. Pengujian

| Test | Cakupan |
|---|---|
| `test/ml_tflite_classifier_test.dart` | Lifecycle (`close()` melepas runner), vektor kosong → `needsReview` true, fallback terlihat (`debugPrint`) |
| `test/ml_parity_test.dart` | Prediksi TFLite (FakeRunner berisi hasil Python) vs JSON pada 300+ sampel — toleransi 1e-4, argmax harus identik |
| `test/ml_shipped_model_test.dart` | Gate akurasi aset produksi — tetap hijau, angkanya tidak diubah |
| `test/ml_item_classifier_test.dart` | Orkestrasi katalog → model → fallback |
| `integration_test/ocr_harness.dart` | Harness end-to-end OCR → kategori |

Fokus review yang sudah dites:
- Argmax TFLite ≠ argmax JSON → test paritas gagal keras.
- Fallback diam-diam tanpa log → dibuktikan `debugPrint` terpanggil.
- `Interpreter` bocor (tidak di-`close()` di `dispose()`) → test lifecycle.
- `hasFeatures == false` di jalur TFLite → tetap `needsReview` true.

---

## 9. Rollback

Tidak perlu revert branch untuk memulihkan perangkat: bila `.tflite` gagal
dimuat, aplikasi otomatis jalan via `model_kategori_linear.json` yang masih
dibundel. Untuk rollback penuh, jalur JSON lama (`LinearClassifier`) masih utuh
di kode.

---

## 10. Anggaran aset

| Aset | Ukuran |
|---|---:|
| `model_kategori_linear.json` (fallback + metadata) | 4,88 MiB |
| `model_kategori_linear.tflite` (jalur utama) | ±1,72 MiB |
| `katalog_produk.json` | 28,7 KiB |
| **Total** | **±6,6 MiB** |

Catatan: penambahan `.tflite` membuat total aset melewati plafon lama 6 MB
(diangka saat model JSON saja 4,91 MiB). Latensi inferensi terukur di jalur
JSON **0,079 ms/item**; TFLite (satu layer Dense) di bawah 10 ms/item pada CPU
(XNNPACK) — tanpa GPU/NPU delegate, sengaja, karena modelnya sangat kecil.

---

## 11. Riwayat commit kunci di branch ini

```text
e0ec469 build(android): register TFLite asset in pubspec
da9729c refactor(ml): make classify async for TFLite path
3416416 feat(ml): wire TFLite classifier into ItemClassifier with JSON fallback
8953991 docs(ml): document TFLite conversion and why SVM RBF stays report-only
70415b6 build(android): raise minSdk to 24 for flutter_litert native libs
73ca80c feat(ml): TFLite classifier asset, fixture generator, and host tests
229da7d feat(ml): TfliteRunner abstraction with LiteRT production impl
d807ae4 build(deps): add flutter_litert for on-device TFLite inference
e6ccfc0 docs(ml): spec and plan for TFLite classifier migration
```
