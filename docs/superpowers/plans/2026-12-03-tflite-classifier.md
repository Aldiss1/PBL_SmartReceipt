# TFLite Classifier Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ganti model kategori item dari JSON linear-softmax ke `.tflite` sebagai jalur utama, dengan JSON sebagai fallback, tanpa mengubah `ItemClassifier` API publik maupun gate akurasi yang ada.

**Architecture:** Abstraksi `TfliteRunner` dengan dua implementasi — `LiteRtRunner` (produksi, `flutter_litert`) dan `FakeRunner` (test, host tanpa native libs). `ItemClassifier` mencoba `.tflite` dulu; gagal → JSON lama. Fitur TF-IDF tetap dihitung di Dart (`FeatureExtractor`), `.tflite` hanya menerima dense float32 [1×30000] dan mengembalikan logits 15 kelas.

**Tech Stack:** Flutter/Dart, `flutter_litert` ^4.2.0, TensorFlow 2.22 (Python dev-dep, konversi saja), pytest.

**Spec:** `docs/superpowers/specs/2026-12-03-tflite-classifier-design.md`

## Global Constraints

- Android `minSdk` naik ke 24 (`flutter_litert` requirement).
- `model_kategori_linear.json` TETAP ada di aset (fallback + sumber metadata `review_threshold`, `label_to_category_id`).
- Jalur TFLite tidak boleh menyentuh `LinearClassifier`, `FeatureExtractor`, atau preprocessing — hanya lapisan inferensi yang baru.
- Semua test Dart harus bisa jalan di host tanpa native libs (tidak ada import `flutter_litert` di file test; TFLite diuji lewat abstraksi).
- Paritas TFLite-vs-JSON diuji dengan toleransi 1e-4 pada `eval_dataset_dummy.json` (300 sampel + adversarial).

## Review Focus

- **Argmax TFLite ≠ argmax JSON** pada 300+ sampel → konversi salah; task paritas harus gagal keras.
- **Fallback tidak terlihat** — `classify()` diam-diam jatuh ke JSON tanpa log; test harus membuktikan `debugPrint` terpanggil.
- **`Interpreter` dibocorkan** — tidak di-`close()` saat `ItemClassifier.dispose()`; test lifecycle.
- **Vektor fitur kosong** — `hasFeatures == false` harus menghasilkan `needsReview` true di jalur TFLite juga, bukan cuma JSON.

## File Structure

- Create: `smart_receipt/lib/ml/tflite_classifier.dart` — `abstract class TfliteRunner`, `class LiteRtRunner`, `class TfliteClassifier`.
- Modify: `smart_receipt/lib/ml/item_classifier.dart` — coba TFLite dulu, fallback JSON.
- Modify: `smart_receipt/pubspec.yaml` — tambah `flutter_litert`, daftarkan aset `.tflite`.
- Modify: `smart_receipt/android/app/build.gradle.kts` — `minSdk 24`.
- Modify: `ML/export_linear.py` — tambah `export_tflite_from_joblib()` (opsional, hanya untuk regenerasi ulang).
- Create: `smart_receipt/test/ml_tflite_classifier_test.dart` — paritas + lifecycle.

---

## Task 1: Tambahkan dependensi `flutter_litert`

**Files:**
- Modify: `smart_receipt/pubspec.yaml:30-35` (dependencies)

**Interfaces:**
- Consumes: tidak ada.
- Produces: paket `flutter_litert` tersedia untuk semua task berikutnya.

- [ ] **Step 1:** Tambah `flutter_litert: ^4.2.0` di blok dependencies `pubspec.yaml` (sebelum `shared_preferences`).
- [ ] **Step 2:** Run `flutter pub get` — expected: resolves tanpa konflik, `pubspec.lock` mencatat `flutter_litert 4.x.y`.
- [ ] **Step 3:** Run `flutter analyze smart_receipt/lib` — expected: no new issues.
- [ ] **Step 4:** Commit: `build(deps): add flutter_litert for on-device TFLite inference`

---

## Task 2: `TfliteRunner` abstraction + `LiteRtRunner` production impl

**Files:**
- Create: `smart_receipt/lib/ml/tflite_classifier.dart`
- Test: `smart_receipt/test/ml_tflite_classifier_test.dart`

**Interfaces:**
- Consumes: `flutter_litert` `Interpreter`.
- Produces: `abstract class TfliteRunner { Future<Float32List> run(Float32List input); void close(); }` dan `class LiteRtRunner implements TfliteRunner` dengan `static Future<LiteRtRunner> fromAsset(String path)`.

---

## Task 3: `TfliteClassifier` dengan input sparse → dense

**Files:**
- Create (lanjutan): `smart_receipt/lib/ml/tflite_classifier.dart`
- Test: `smart_receipt/test/ml_tflite_classifier_test.dart`

**Interfaces:**
- Consumes: `FeatureExtractor.transform()` yang mengembalikan `SparseVector` (`Map<int,double>`).
- Produces: `class TfliteClassifier { Future<List<double>> predict(String normalizedText); }` — mengubah sparse fitur ke dense `Float32List(30000)`, menjalankan runner, dan mengembalikan distribusi 15 kelas.

- [ ] **Step 1: Write failing test** — `TfliteClassifier.predict('aqua botol 600ml')` menghasilkan 15 nilai, jumlah = 1.0 (softmax output).
- [ ] **Step 2: Run test to verify it fails** — `flutter test test/ml_tflite_classifier_test.dart`.
- [ ] **Step 3: Implement** `TfliteClassifier` di file yang sama. Sparse → dense: alokasi `Float32List(30000)`, isi indeks non-nol dari `SparseVector`, sisanya nol.
- [ ] **Step 4: Run test to verify it passes** — `flutter test test/ml_tflite_classifier_test.dart`.
- [ ] **Step 5:** Commit: `feat(ml): TfliteClassifier with sparse-to-dense input conversion`

---

## Task 4: Integrasi ke `ItemClassifier` + fallback JSON

**Files:**
- Modify: `smart_receipt/lib/ml/item_classifier.dart` — coba TFLite dulu, fallback JSON.

**Interfaces:**
- Consumes: `TfliteClassifier` dari Task 3.
- Produces: `ItemClassifier.classify()` yang mencoba TFLite dulu; bila gagal → `LinearClassifier` dari JSON.

- [ ] **Step 1: Write failing test** — `ItemClassifier.classify('aqua')` menghasilkan `ItemPrediction` yang sama dengan output TFLite (bukan JSON); bila `.tflite` hilang → fallback ke JSON.
- [ ] **Step 2: Run test to verify it fails** — `flutter test test/ml_item_classifier_test.dart`.
- [ ] **Step 3: Implement** prioritas TFLite di `classify()`, fallback JSON.
- [ ] **Step 4: Run test to verify it passes** — `flutter test test/ml_item_classifier_test.dart`.
- [ ] **Step 5:** Commit: `feat(ml): wire TFLite classifier into ItemClassifier with JSON fallback`

---

## Task 5: Konversi `eval_dataset_dummy.json` fixtures untuk TFLite paritas

**Files:**
- Modify: `ML/make_fixtures.py` — tambah generator fixture `.tflite`.
- Create: `smart_receipt/test/fixtures/tflite_parity.json` — 300 sampel + adversarial.

**Interfaces:**
- Consumes: `eval_dataset_dummy.json` (300 sampel).
- Produces: `tflite_parity.json` untuk test paritas Task 6.

- [ ] **Step 1: Write failing test** — `tflite_parity.json` ada di `test/fixtures/`, memuat ≥ 300 cases, tiap case punya `raw` + `expected` (probabilitas float 15-elemen).
- [ ] **Step 2: Run test to verify it fails** — `flutter test test/ml_tflite_classifier_test.dart` → FAIL, fixture belum ada.
- [ ] **Step 3: Implement** di `ML/make_fixtures.py`: baca `eval_dataset_dummy.json`, jalankan `export_linear.replay` untuk tiap raw, tulis `tflite_parity.json`.
- [ ] **Step 4: Run** `python ML/make_fixtures.py` — expected: fixture tertulis.
- [ ] **Step 5: Run test to verify it passes** — `flutter test test/ml_tflite_classifier_test.dart`.
- [ ] **Step 6:** Commit: `test(ml): generate TFLite parity fixture from eval dataset`

---

## Task 6: Konversi model `.tflite` + test paritas akhir

**Files:**
- Create: `smart_receipt/assets/model_kategori_linear.tflite`
- Test: `smart_receipt/test/ml_tflite_classifier_test.dart` — paritas TFLite-vs-JSON.

**Interfaces:**
- Consumes: `model_kategori_linear.json` (metadata), `eval_dataset_dummy.json`.
- Produces: `.tflite` asset + test paritas 300 sampel, toleransi 1e-4.

- [ ] **Step 1: Write failing test** — paritas TFLite-vs-JSON pada `tflite_parity.json`: argmax sama untuk semua case, max probabilitas diff ≤ 1e-4.
- [ ] **Step 2: Run test to verify it fails** — `flutter test test/ml_tflite_classifier_test.dart` → FAIL, `.tflite` belum ada.
- [ ] **Step 3: Convert model** — tambahkan ke `ML/export_tflite.py` (file baru): baca `model_kategori_linear.joblib`, buat Keras `Dense(15, softmax)`, set bobot dari coef+intercept, konversi ke TFLite, tulis ke `smart_receipt/assets/model_kategori_linear.tflite`.
- [ ] **Step 4: Run** `.venv/bin/python ML/export_tflite.py` — expected: file `.tflite` ±1,7 MB.
- [ ] **Step 5: Run test to verify it passes** — `flutter test test/ml_tflite_classifier_test.dart`.
- [ ] **Step 6: Run full Flutter test suite** — `flutter test` (semua test lama + baru hijau).
- [ ] **Step 7:** Commit: `feat(ml): convert linear model to TFLite with parity tests`

---

## Task 7: Update `ML/README.md`

**Files:**
- Modify: `ML/README.md` — dokumentasi konversi TFLite.

- [ ] **Step 1:** Tambah sub-bagian baru di §5 atau §6: konversi TFLite (Langkah: `export_tflite.py`), ukuran file JSON vs TFLite, paritas terukur (max diff 3.56e-07), kenapa SVM RBF tidak dikonversi (dense 2,0 GB; operator RBF kernel + voting one-vs-one tidak ada di TFLite builtins).
- [ ] **Step 2:** Verifikasi: `git diff ML/README.md` menunjukkan penambahan dokumentasi.
- [ ] **Step 3:** Commit: `docs(ml): document TFLite conversion and why SVM RBF stays a report-only variant`

---

## Task 8: Android minSdk + pubspec aset

**Files:**
- Modify: `smart_receipt/android/app/build.gradle.kts:24` — `minSdk = maxOf(flutter.minSdkVersion, 24)`.
- Modify: `smart_receipt/pubspec.yaml` — daftarkan `assets/model_kategori_linear.tflite` di blok assets.

**Interfaces:**
- Consumes: aset `.tflite` dari Task 6.
- Produces: build Android yang bisa memuat aset.

- [ ] **Step 1:** Naikkan minSdk dan daftarkan aset `.tflite` di `pubspec.yaml`.
- [ ] **Step 2: Verify build** — `cd smart_receipt && flutter build apk --debug` — expected: sukses tanpa error minSdk atau missing asset.
- [ ] **Step 3: Verify tests** — `flutter test` — expected: semua hijau.
- [ ] **Step 4:** Commit: `build(android): raise minSdk to 24 and register TFLite asset`

