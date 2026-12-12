# Rencana Implementasi Pemulihan & Perbaikan Pipeline OCR

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Memulihkan pipeline OCR yang dihapus pada commit `0162cf8`, menyambungkannya ke classifier baru, lalu memperbaiki penyebab kegagalan yang terbukti dari pengukuran — tanpa mengorbankan baseline yang sudah ada.

**Architecture:** Kode OCR dipulihkan apa adanya dari `7fb4809` (commit induk `0162cf8`) sebagai fondasi yang sudah teruji 5 ronde bug. Lapisan klasifikasi diganti dari TF-IDF+NB lama ke `ItemClassifier` yang sudah ada. Setelah baseline diukur ulang, dua fase perbaikan dijalankan berbasis diagnosis terukur, bukan asumsi — karena dua asumsi awal sudah terbukti salah (lihat spec, blok "Koreksi penting").

**Tech Stack:** Flutter/Dart, Google ML Kit `text_recognition 0.14.0` (offline, model Latin, ter-bundle), paket `image 4.2.0`, `path_provider`, `integration_test`. Python 3.14 + scikit-learn 1.9.1 hanya untuk membuat set held-out dari CORD.

**Spec:** `docs/superpowers/specs/2026-11-23-ocr-rebuild-design.md`

## Global Constraints

- **Tanpa dependensi Flutter baru.** Yang dikembalikan hanya: `google_mlkit_text_recognition ^0.14.0`, `image ^4.2.0`, `integration_test` (dev). `path_provider` sudah ada.
- **Aset terbundel tetap ≤ 6 MB gabungan** (model 5.122.913 B + katalog 28.713 B = 4,91 MiB). Foto struk uji **tidak** boleh masuk APK.
- **Satu sumber normalisasi teks:** `smart_receipt/lib/ml/text_normalizer.dart` + `assets/text_normalization_id.json`. Tidak ada salinan aturan baru.
- **Klasifikasi kategori hanya lewat `ItemClassifier`.** `tfidf_classifier.dart`, `ml_classifier_service.dart`, `receipt_classifier.dart`, `model_evaluator.dart`, `text_normalizer.dart` lama **tidak** dipulihkan.
- **Tidak ada kategori aplikasi baru** di luar 9 yang ada.
- **Ambang review tetap 0.37** dari artefak model; OCR tidak boleh mengubahnya.
- **Tidak ada perbaikan yang menurunkan `item name recall`** pada set yang sama.
- **Tidak menambal struk spesifik** (`valc_05`, `valc_09`, `vald_08`) — itu hafalan.
- **Commit ke branch baru `rebuild/ocr`** yang dibuat dari `rebuild/ml-kategori`. `main` tidak disentuh.
- **Semua perintah dijalankan dari** `/Users/aldisuryas/development/htdocs/PBL_SmartReceipt`.
- **Kode sumber pemulihan adalah `7fb4809`**, diakses lewat `git show 7fb4809:<path>`.

## Review Focus

Lima kondisi yang paling mungkin menggigit pemakai, dan yang testnya harus ada:

1. **Struk tanpa kolom sama sekali** (teks mengalir satu kolom, harga di akhir baris yang sama). Parser harus tetap memakai jalur `teks`, bukan memaksa jalur `kolom` yang butuh dua kolom.
2. **Struk yang sudah benar** (harga sejajar sempurna). Pelurusan apa pun tidak boleh menggeser hasil yang sudah benar — `source` harus tetap `geometri` atau `kolom`, dan item tidak berubah.
3. **Classifier belum selesai dimuat** saat scan berjalan (`isReady == false`, model 4,9 MB masih dibaca). Scan harus tetap menghasilkan item + kategori `Lainnya`, tidak boleh crash atau menggantung.
4. **Foto tanpa teks terbaca** (kertas kosong, foto blur total). `OcrFailure` dengan pesan yang bisa dimengerti, bukan daftar item kosong yang tersimpan sebagai transaksi Rp0.
5. **Pajak/diskon yang membuat `Σitem ≠ total`.** Pelurusan berbasis aritmetika tidak boleh menyimpulkan "kolom bergeser" hanya karena struk punya diskon — `scoreOf` sudah memperhitungkan `discountTotal` dan `taxTotal`.

---

### Task 1: Pulihkan mesin OCR dan test yang bersih

**Files:**
- Create: `smart_receipt/lib/ocr/ocr_raw_text.dart`, `ocr_engine.dart`, `ocr_accuracy.dart`, `ocr_abbreviations.dart`, `image_quality.dart`, `ocr_text_corrector.dart`, `ocr_voting.dart`, `receipt_parser.dart`, `ocr_service.dart`
- Create: `smart_receipt/test/ocr_abbreviations_test.dart`, `ocr_accuracy_test.dart`, `ocr_text_corrector_test.dart`, `ocr_voting_test.dart`, `receipt_parser_test.dart`
- Modify: `smart_receipt/pubspec.yaml`

**Interfaces:**
- Consumes: tidak ada.
- Produces:
  - `class OcrRawResult { List<OcrLine> lines; String fullText; bool get isEmpty; int get lineCount; double? get averageConfidence; }`
  - `class OcrLine { String text; double left, top, right, bottom; double? confidence; double get centerY; }`
  - `class ReceiptParser { ParsedReceipt parse(OcrRawResult raw); static int scoreOf(ParsedReceipt p); }`
  - `class ParsedReceipt { String store; DateTime? date; List<ParsedItem> items; int total; String paymentMethod; int itemsTotal; int discountTotal; int taxTotal; bool totalFromReceipt; String source; List<String> rowDump; List<String> warnings; int get difference; bool get isEmpty; }`
  - `class ParsedItem { String name; int qty; int price; int lineTotal; int get subtotal; }`
  - `class OcrService { OcrService({OcrEngine? engine, ImagePreprocessor? preprocessor}); Future<OcrScanResult> process(String sourcePath, {void Function(OcrStage stage)? onStage}); Future<void> dispose(); }`
  - `class OcrScanResult { String sourcePath; ImageQualityReport quality; OcrRawResult raw; ParsedReceipt parsed; bool get hasRecognizedText; }`
  - `enum OcrStage { preprocessing, recognizing, parsing, done }`
  - `class OcrFailure implements Exception { String message; String? hint; }`

- [ ] **Step 1: Pulihkan sembilan file `lib/ocr/` byte-identik dari `7fb4809`**

```bash
mkdir -p smart_receipt/lib/ocr
for f in ocr_raw_text ocr_engine ocr_accuracy ocr_abbreviations image_quality \
         ocr_text_corrector ocr_voting receipt_parser ocr_service; do
  git show 7fb4809:smart_receipt/lib/ocr/$f.dart > smart_receipt/lib/ocr/$f.dart
done
```

- [ ] **Step 2: Tambahkan dependensi yang hilang ke `pubspec.yaml`**

Di bawah `image_picker: ^1.0.4` tambahkan `google_mlkit_text_recognition: ^0.14.0` dan `image: ^4.2.0`. Di `dev_dependencies` tambahkan `integration_test: sdk: flutter`. Jangan hapus dependensi yang sudah ada.

- [ ] **Step 3: Pulihkan lima file test yang tidak bergantung pada kode yang tidak dipulihkan**

```bash
for f in ocr_abbreviations_test ocr_accuracy_test ocr_text_corrector_test \
         ocr_voting_test receipt_parser_test; do
  git show 7fb4809:smart_receipt/test/$f.dart > smart_receipt/test/$f.dart
done
```

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter pub get && flutter test test/receipt_parser_test.dart test/ocr_accuracy_test.dart test/ocr_voting_test.dart test/ocr_text_corrector_test.dart test/ocr_abbreviations_test.dart`

Expected: semua lulus, ±120 test. Ini membuktikan `lib/ocr/` pulih byte-identik — termasuk test group "shifted columns from noisy photos" yang membuktikan pelurusan kolom sudah ada.

- [ ] **Step 5: Jalankan seluruh suite, pastikan tidak ada regresi**

Run: `cd smart_receipt && flutter test && flutter analyze`

Expected: 162 test lama + test OCR baru lulus, analyzer `No issues found!`

- [ ] **Step 6: Commit**

```bash
git checkout -b rebuild/ocr
git add smart_receipt/lib/ocr smart_receipt/test smart_receipt/pubspec.yaml smart_receipt/pubspec.lock
git commit -m "feat(ocr): pulihkan mesin OCR dan parser dari 7fb4809"
```

---

### Task 2: Pulihkan aset uji dan set dev

**Files:**
- Create: `smart_receipt/test_assets/struk/` (seluruh isi dari `7fb4809`)
- Modify: `.gitignore`

**Interfaces:**
- Consumes: tidak ada.
- Produces: direktori `smart_receipt/test_assets/struk/` berisi 11 file ter-track: 3 foto struk Indonesia (`struk_alfamart.jpg`, `struk_real.jpg`, `struk_singkatan.jpg`) + 7 foto CORD (`cord_01.jpg`..`cord_07.jpg`) + `ground_truth.json` dengan struktur `{"receipts": [{"file": str, "source": str, "items": [str], "itemCount": int, "total": int}]}` (10 entri).

- [ ] **Step 1: Pulihkan set dev dari git**

```bash
mkdir -p smart_receipt/test_assets/struk
git archive 7fb4809 smart_receipt/test_assets/struk | tar -x -C /tmp/ocr_restore
cp -R /tmp/ocr_restore/smart_receipt/test_assets/struk/. smart_receipt/test_assets/struk/
```

- [ ] **Step 2: Verifikasi jumlah dan struktur ground truth**

Run: `python3 -c "import json;d=json.load(open('smart_receipt/test_assets/struk/ground_truth.json'));print(len(d['receipts']), sorted(d['receipts'][0].keys()))"`

Expected: `10 ['file', 'itemCount', 'items', 'source', 'total']` — 10 struk dev (3 Indonesia + 7 CORD).

- [ ] **Step 3: Kembalikan baris `.gitignore` untuk set held-out**

Tambahkan ke `.gitignore` di root (jangan hapus baris lain):

```
/test_assets/struk/heldout*/
```

- [ ] **Step 4: Commit**

```bash
git add smart_receipt/test_assets .gitignore
git commit -m "chore(ocr): pulihkan set struk dev untuk pengukuran"
```

---

### Task 3: Pulihkan scaffold navigasi dan layar scan

**Files:**
- Create: `smart_receipt/lib/screens/scan_receipt.dart`, `ocr_processing.dart`, `transaction_saved.dart`
- Modify: `smart_receipt/lib/navigation/app_nav.dart`, `smart_receipt/lib/widgets/app_widgets.dart`
- Modify: `smart_receipt/lib/screens/{analysis,empty_state,home_dashboard,settings,transaction_history}.dart`

**Interfaces:**
- Consumes: `OcrService`, `OcrStage`, `OcrScanResult`, `OcrFailure` dari Task 1.
- Produces:
  - `class ScanReceiptScreen extends StatefulWidget { const ScanReceiptScreen({super.key}); }`
  - `class OcrProcessingScreen` — mengambil `String imagePath`, memanggil `OcrService.process`, menampilkan progres per `OcrStage`.
  - `class TransactionSavedScreen { const TransactionSavedScreen({required String store, required DateTime date, required List<...> items, required int total, required String paymentMethod}); }`
  - `void openScan(BuildContext context)` di `app_nav.dart`.
  - `AppBottomNav` menerima `VoidCallback? onScan` kembali.

- [ ] **Step 1: Pulihkan tiga layar dan `receipt_image_store`**

```bash
for f in scan_receipt ocr_processing transaction_saved; do
  git show 7fb4809:smart_receipt/lib/screens/$f.dart > smart_receipt/lib/screens/$f.dart
done
git show 7fb4809:smart_receipt/lib/services/receipt_image_store.dart > smart_receipt/lib/services/receipt_image_store.dart
```

- [ ] **Step 2: Kembalikan `openScan` di `app_nav.dart`**

Tambahkan blok yang persis ada di `7fb4809`:

```dart
/// Opens the scan flow.
void openScan(BuildContext context) {
  Navigator.push(context, appRoute(const ScanReceiptScreen()));
}
```

beserta `import '../screens/scan_receipt.dart';`

- [ ] **Step 3: Kembalikan tombol scan di `app_widgets.dart`**

Ambil diff-nya sebagai acuan: `git diff 0162cf8 7fb4809 -- smart_receipt/lib/widgets/app_widgets.dart`. Kembalikan parameter `onScan` pada `AppBottomNav` dan widget `_ScanButton` (tombol tengah). Jangan mengubah widget lain di file itu.

- [ ] **Step 4: Kembalikan pemanggilan `onScan:` di lima layar**

Lima layar yang sebelumnya memakai parameter itu: `analysis.dart`, `empty_state.dart`, `home_dashboard.dart`, `settings.dart`, `transaction_history.dart`. Acuan diff: `git diff 0162cf8 7fb4809 -- smart_receipt/lib/screens/`. Setiap pemakaian harus meneruskan `onScan: () => openScan(context)`.

- [ ] **Step 5: Uji jalur foto tanpa teks terbaca (Review Focus 4)**

Tambahkan ke `smart_receipt/test/ocr_pipeline_test.dart` — file itu sudah dipulihkan di Task 1 dan sudah punya helper gambar sintetis:

```dart
test('gambar tanpa teks menghasilkan OcrFailure, bukan hasil kosong', () async {
  final img.Image blank = img.Image(width: 400, height: 600);
  img.fill(blank, color: img.ColorRgb8(255, 255, 255));
  final Directory dir = await Directory.systemTemp.createTemp('ocr_blank');
  final File file = File('${dir.path}/blank.jpg');
  await file.writeAsBytes(img.encodeJpg(blank));

  await expectLater(
    MlKitOcrEngine().recognize(file.path),
    throwsA(isA<OcrEngineException>()),
  );
});
```

Bila `MlKitOcrEngine` tidak melempar pada gambar kosong melainkan mengembalikan `OcrRawResult.empty()`, ubah asersi menjadi `isEmpty == true` **dan** tambahkan test di layar bahwa `OcrScanResult.hasRecognizedText == false` memicu pesan gagal (bukan transaksi Rp0). Laporkan mana yang sebenarnya terjadi — perilaku inilah yang menentukan apakah Review Focus 4 aman.

Run: `cd smart_receipt && flutter test test/ocr_pipeline_test.dart`

Expected: PASS dengan salah satu dari dua perilaku di atas, dan perilakunya tercatat di laporan.

- [ ] **Step 6: Verifikasi kompilasi**

Run: `cd smart_receipt && flutter analyze`

Expected: `No issues found!` — atau hanya error yang berasal dari `category_classification.dart`/`review_transaction.dart` yang belum dipulihkan (Task 4 dan 5). Bila ada error lain, perbaiki sekarang.

- [ ] **Step 7: Commit**

```bash
git add smart_receipt/lib smart_receipt/test/ocr_pipeline_test.dart
git commit -m "feat(ocr): pulihkan alur scan, navigasi, dan tombol scan tengah"
```

---

### Task 4: Sambungkan layar klasifikasi ke `ItemClassifier`

**Files:**
- Create: `smart_receipt/lib/screens/category_classification.dart`
- Test: `smart_receipt/test/category_classification_scan_test.dart`

**Interfaces:**
- Consumes: `ItemClassifier.classify(String) -> ItemPrediction`, `ItemClassifier.isReady`, `ItemPrediction{topLabel, categoryId, confidence, needsReview, source}`, `ItemPredictionSource{catalog, model, fallback}` dari `lib/ml/item_classifier.dart`; `kCategoryNameForId(int) -> String` dari `lib/models/categories.dart`; `OcrScanResult` dari Task 1.
- Produces:
  - `class CategoryClassificationScreen extends StatefulWidget { const CategoryClassificationScreen({super.key, required this.scan}); final OcrScanResult scan; }`
  - `List<ItemPrediction> classifyItems(ItemClassifier classifier, List<ParsedItem> items)` — fungsi top-level murni, supaya bisa dites tanpa widget.
  - Setelah selesai, navigasi ke `ReviewTransactionScreen(scan: scan, predictions: predictions)` (Task 5).

- [ ] **Step 1: Tulis test yang gagal**

```dart
// smart_receipt/test/category_classification_scan_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/item_classifier.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';
import 'package:smart_receipt/screens/category_classification.dart';

Future<ItemClassifier> _loaded() async {
  final ItemClassifier c = ItemClassifier();
  await c.loadFromJson(
    modelJson: jsonDecode(File('assets/model_kategori_linear.json').readAsStringSync())
        as Map<String, dynamic>,
    catalogJson: jsonDecode(File('assets/katalog_produk.json').readAsStringSync())
        as Map<String, dynamic>,
    rulesJson: jsonDecode(
            File('assets/text_normalization_id.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return c;
}

List<ParsedItem> _items(List<String> names) => <ParsedItem>[
      for (final String n in names) ParsedItem(name: n, qty: 1, price: 10000),
    ];

void main() {
  test('setiap item dapat tepat satu prediksi, urutannya dipertahankan', () async {
    final ItemClassifier c = await _loaded();
    final List<ParsedItem> items = _items(<String>[
      'mie instan goreng',
      'sabun lifebuoy',
      'BERAS RAMOS 5KG',
    ]);
    final List<ItemPrediction> got = classifyItems(c, items);
    expect(got.length, items.length);
    expect(got[0].topLabel, 'Makanan');
    expect(got[2].source, ItemPredictionSource.catalog);
    expect(got[2].categoryId, 1);
  });

  test('classifier belum siap: tetap satu prediksi per item, fallback', () async {
    final ItemClassifier notReady = ItemClassifier();
    final List<ItemPrediction> got =
        classifyItems(notReady, _items(<String>['mie instan goreng', 'aqua']));
    expect(got.length, 2);
    for (final ItemPrediction p in got) {
      expect(p.source, ItemPredictionSource.fallback);
      expect(p.needsReview, isTrue);
    }
  });

  test('daftar item kosong menghasilkan daftar prediksi kosong', () async {
    final ItemClassifier c = await _loaded();
    expect(classifyItems(c, const <ParsedItem>[]), isEmpty);
  });
}
```

- [ ] **Step 2: Jalankan test, pastikan gagal karena file belum ada**

Run: `cd smart_receipt && flutter test test/category_classification_scan_test.dart`

Expected: FAIL — `Error: Couldn't resolve the package 'smart_receipt' ... category_classification.dart` atau `classifyItems isn't defined`.

- [ ] **Step 3: Tulis `category_classification.dart`**

Ambil versi lama sebagai acuan tata letak: `git show 7fb4809:smart_receipt/lib/screens/category_classification.dart`. Yang **wajib berbeda** dari versi lama:

- `classifyItems` adalah fungsi top-level murni:
  ```dart
  List<ItemPrediction> classifyItems(ItemClassifier classifier, List<ParsedItem> items) =>
      <ItemPrediction>[for (final ParsedItem i in items) classifier.classify(i.name)];
  ```
- Classifier diambil sekali dari `Provider.of<ItemClassifier>(context, listen: false)` di `initState`, **tidak** memanggil `load()` (model sudah dimuat `main.dart` dengan `lazy: false`).
- `_ModelCard` menampilkan status `classifier.isReady` (bukan `MLClassifierService`).
- `_PredictionCard` memakai `prediction.topLabel` dan `kCategoryNameForId(prediction.categoryId)`; **tidak ada** `prediction.category` dan **tidak ada** `prediction.margin` — keduanya tidak ada di `ItemPrediction` baru. Untuk bilah keyakinan pakai `prediction.confidence`.
- `_ClassificationCard` menampilkan `needsReview` sebagai penanda "Perlu dicek".
- Navigasi akhir: `ReviewTransactionScreen(scan: widget.scan, predictions: predictions)`.

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter test test/category_classification_scan_test.dart`

Expected: PASS, 3 test.

- [ ] **Step 5: Verifikasi Review Focus 3 di layar, bukan hanya di fungsi**

`classifyItems` sudah dites dengan classifier belum siap (Step 1). Tambahkan satu `testWidgets` yang memompa `CategoryClassificationScreen` dengan `ItemClassifier` **belum** di-`load` dan memastikan layar menampilkan item dengan kategori `Lainnya` tanpa melempar dan tanpa menggantung:

```dart
testWidgets('classifier belum siap: layar menampilkan item, kategori Lainnya',
    (WidgetTester t) async {
  await t.pumpWidget(MaterialApp(
    home: Provider<ItemClassifier>.value(
      value: ItemClassifier(), // sengaja belum di-load
      child: CategoryClassificationScreen(scan: _scan(<String>[
        'TOKO A', 'MIE INSTAN GORENG', '  3.500', 'TOTAL', '  3.500',
      ])),
    ),
  ));
  await t.pumpAndSettle();
  expect(find.textContaining('MIE INSTAN GORENG', findRichText: true),
      findsOneWidget);
  expect(find.text('Lainnya'), findsWidgets);
});
```

Run: `cd smart_receipt && flutter test test/category_classification_scan_test.dart`

Expected: PASS, 4 test.

- [ ] **Step 6: Verifikasi tidak ada sisa kode NB lama**

Run: `grep -n "MLClassifierService\|TfidfNaiveBayes\|ReceiptClassifier\|\.margin\b\|model_kategori_produk" smart_receipt/lib/screens/category_classification.dart`

Expected: tidak ada keluaran.

- [ ] **Step 7: Commit**

```bash
git add smart_receipt/lib/screens/category_classification.dart smart_receipt/test/category_classification_scan_test.dart
git commit -m "feat(ocr): layar klasifikasi memakai ItemClassifier baru"
```

---

### Task 5: Gabungkan mode scan ke layar review

**Files:**
- Modify: `smart_receipt/lib/screens/review_transaction.dart`
- Test: `smart_receipt/test/review_scan_mode_test.dart`

**Interfaces:**
- Consumes: `OcrScanResult` (Task 1), `ItemPrediction` dari `lib/ml/item_classifier.dart` (Task 4), `kCategoryNameForId(int)`, `TransactionSavedScreen` (Task 3), `ReceiptImageStore` (Task 3).
- Produces:
  - `ReviewTransactionScreen({required OcrScanResult scan, required List<ItemPrediction> predictions})` — mode scan.
  - `ReviewTransactionScreen.edit({required db.Receipt receipt, required String Function(int) categoryName})` — mode edit, **tidak berubah** dari yang sekarang.
  - `bool get isEditing`.

- [ ] **Step 1: Tulis test yang gagal**

```dart
// smart_receipt/test/review_scan_mode_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:smart_receipt/ml/item_classifier.dart';
import 'package:smart_receipt/ocr/image_quality.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/ocr_service.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';
import 'package:smart_receipt/screens/review_transaction.dart';

OcrScanResult _scan(List<String> lines) {
  final OcrRawResult raw = OcrRawResult(
    lines: <OcrLine>[
      for (int i = 0; i < lines.length; i++)
        OcrLine(
          text: lines[i],
          left: 0,
          top: i * 20.0,
          right: 400,
          bottom: i * 20.0 + 18,
        ),
    ],
    fullText: lines.join('\n'),
  );
  return OcrScanResult(
    sourcePath: '/tmp/none.jpg',
    quality: const ImageQualityReport(
      brightness: 200,
      blurScore: 500,
      rotationDegrees: 0,
      width: 600,
      height: 900,
      preparedPath: '/tmp/prepared.jpg',
    ),
    raw: raw,
    parsed: ReceiptParser().parse(raw),
  );
}

Widget _harness(OcrScanResult scan) => MaterialApp(
      home: ReviewTransactionScreen(
        scan: scan,
        predictions: const <ItemPrediction>[],
      ),
    );

void main() {
  testWidgets('mode scan menemukan item dari hasil OCR', (WidgetTester t) async {
    await t.pumpWidget(_harness(_scan(<String>[
      'INDOMARET',
      'MIE INSTAN GORENG',
      '  3.500',
      'TOTAL',
      '  3.500',
    ])));
    await t.pumpAndSettle();
    expect(find.textContaining('MIE INSTAN GORENG', findRichText: true),
        findsOneWidget);
  });

  testWidgets('mode scan tanpa prediksi tetap menampilkan item dan kategori Lainnya',
      (WidgetTester t) async {
    await t.pumpWidget(_harness(_scan(<String>[
      'TOKO A',
      'BARANG ANEH',
      '  9.000',
      'TOTAL',
      '  9.000',
    ])));
    await t.pumpAndSettle();
    expect(find.text('Lainnya'), findsWidgets);
  });
}
```

- [ ] **Step 2: Jalankan test, pastikan gagal**

Run: `cd smart_receipt && flutter test test/review_scan_mode_test.dart`

Expected: FAIL — konstruktor `ReviewTransactionScreen` belum menerima `scan`/`predictions`.

- [ ] **Step 3: Gabungkan mode scan ke `review_transaction.dart`**

Acuan isi mode scan: `git show 7fb4809:smart_receipt/lib/screens/review_transaction.dart`. Yang harus dipindahkan ke file sekarang:

- Impor `../ocr/ocr_service.dart`, `../ocr/receipt_parser.dart`, `../ml/item_classifier.dart`, `../services/receipt_image_store.dart`, `transaction_saved.dart`, `../theme/theme_controller.dart` (bila belum ada).
- Konstruktor default dengan `scan` + `predictions`; konstruktor `.edit` dipertahankan apa adanya.
- `_predictions` bertipe `List<ItemPrediction?>`; saat mengisi kategori pakai
  `widget.predictions[i].categoryId` lalu `kCategoryNameForId(...)`, **bukan** `prediction.category`.
- **Hapus seluruh ketergantungan `CorrectionTrainingService`**: field `_corrections`, pemanggilan pencatatan koreksi (`:203`, `:260` di versi lama), dan impor `../services/correction_training_service.dart`. Bila user mengubah kategori, perubahan hanya disimpan ke item — tidak ada log koreksi. Ini sesuai non-goal spec.
- Simpan mode scan lewat `ReceiptImageStore` + `ReceiptProvider.addReceipt` (nama method persis seperti di versi lama), lalu `Navigator.pushReplacement` ke `TransactionSavedScreen`.
- Mode edit tetap memakai `ReceiptProvider.updateReceiptWithItems` — jangan diubah.

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter test test/review_scan_mode_test.dart`

Expected: PASS, 2 test.

- [ ] **Step 5: Jalankan seluruh suite dan analyzer**

Run: `cd smart_receipt && flutter test && flutter analyze`

Expected: semua lulus (162 lama + test Task 1 + Task 4 + Task 5), analyzer bersih. Bila ada test lama yang pecah karena perubahan `ReviewTransactionScreen`, perbaiki test-nya (bukan mengembalikan API lama) dan catat di laporan.

- [ ] **Step 6: Commit**

```bash
git add smart_receipt/lib/screens/review_transaction.dart smart_receipt/test/review_scan_mode_test.dart
git commit -m "feat(ocr): gabungkan mode scan ke layar review tanpa log koreksi"
```

---

### Task 6: Hidupkan harness pengukuran dan set E

**Files:**
- Create: `smart_receipt/integration_test/ocr_harness.dart`, `ocr_dev_test.dart`, `ocr_heldout_test.dart`, `ocr_heldout_b_test.dart`, `ocr_heldout_c_test.dart`, `ocr_heldout_d_test.dart`, `ocr_heldout_e_test.dart`
- Create: `smart_receipt/tool/ocr_assets.sh`
- Modify: `ML/draw_heldout_set.py`

**Interfaces:**
- Consumes: `OcrService.process`, `ParsedReceipt.items`, `itemNameErrorRates` dari `lib/ocr/ocr_accuracy.dart`.
- Produces:
  - `Future<void> runReceiptSet(WidgetTester tester, {required String label, required String setName})` — mencetak blok `SUMMARY — <label>` berisi `item name recall`, `item count exact`, `total exact`, `CER`, `WER`.
  - Set held-out baru `heldout_e` (seed 2028) di `smart_receipt/test_assets/struk/heldout_e/`.
  - `bash smart_receipt/tool/ocr_assets.sh run heldout_e` berjalan.

- [ ] **Step 1: Pulihkan harness dan skrip aset**

```bash
git archive 7fb4809 smart_receipt/integration_test smart_receipt/tool/ocr_assets.sh \
  | tar -x -C /tmp/ocr_restore
cp -R /tmp/ocr_restore/smart_receipt/integration_test/. smart_receipt/integration_test/
cp /tmp/ocr_restore/smart_receipt/tool/ocr_assets.sh smart_receipt/tool/
chmod +x smart_receipt/tool/ocr_assets.sh
```

- [ ] **Step 2: Unduh parquet validation CORD (242 MB, hanya split validation)**

```bash
mkdir -p ML/.cord_cache
curl -L -o ML/.cord_cache/cord_validation_0.parquet \
  "https://huggingface.co/datasets/naver-clova-ix/cord-v2/resolve/main/data/validation-00000-of-00001-cc3c5779fe22e8ca.parquet"
python3 -c "import pyarrow.parquet as pq; t=pq.read_table('ML/.cord_cache/cord_validation_0.parquet'); print(t.num_rows)"
```

Expected: `100` baris.

- [ ] **Step 3: Tambahkan set E ke `draw_heldout_set.py`**

Tambahkan satu entri ke `SETS` (setelah entri `heldout_d`), dengan seed baru dan prefix baru:

```python
    ("heldout_e", 2028, "E", "vale"),
```

Lalu jalankan:

```bash
ML/.venv/bin/python ML/draw_heldout_set.py
```

Expected: menulis `heldout`, `heldout_b`, `heldout_c`, `heldout_d`, `heldout_e`, masing-masing 10 JPEG + `ground_truth.json`. Perintah ini **menulis ulang A–D juga**; verifikasi A–D byte-identik dengan yang sudah dipulihkan di Task 2 lewat `git status smart_receipt/test_assets/struk/` — bila ada perubahan pada A–D, hentikan dan laporkan (berarti undian tidak deterministik).

- [ ] **Step 4: Tambahkan cabang `heldout_e` ke `ocr_assets.sh`**

Di fungsi `test_file_for`, tambahkan:

```bash
    heldout_e) echo "integration_test/ocr_heldout_e_test.dart" ;;
```

- [ ] **Step 5: Buat `ocr_heldout_e_test.dart`**

Identik dengan `ocr_heldout_d_test.dart` kecuali `label`/`setName`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'ocr_harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('held-out E', (WidgetTester tester) async {
    await runReceiptSet(tester, label: 'held-out E', setName: 'heldout_e');
  });
}
```

- [ ] **Step 6: Nyalakan emulator dan verifikasi harness jalan**

```bash
~/Library/Android/sdk/emulator/emulator -avd campus_pixel -no-snapshot-load &
flutter devices
```

Expected: `campus_pixel` muncul sebagai device Android. Jalankan set dev:

```bash
bash smart_receipt/tool/ocr_assets.sh run dev
```

Expected: blok `SUMMARY — dev` tercetak dengan angka CER/WER/recall. Bila ML Kit gagal mengunduh model, laporkan `BLOCKED` — model Latin ter-bundle sehingga seharusnya tidak perlu unduhan.

- [ ] **Step 7: Commit**

```bash
git add ML/draw_heldout_set.py smart_receipt/integration_test smart_receipt/tool/ocr_assets.sh
git commit -m "test(ocr): hidupkan harness pengukuran dan set held-out E"
```

---

### Task 7: Ukur baseline resmi

**Files:**
- Create: `smart_receipt/OCR_BASELINE.md`

**Interfaces:**
- Consumes: harness dari Task 6.
- Produces: angka baseline untuk dev, A, B, C, D. Menjadi pembanding setiap fase berikutnya.

- [ ] **Step 1: Ukur kelima set**

```bash
for s in dev heldout heldout_b heldout_c heldout_d; do
  bash smart_receipt/tool/ocr_assets.sh run $s
done
```

- [ ] **Step 2: Tulis `OCR_BASELINE.md`**

Catat untuk tiap set: `item name recall`, `item count exact`, `total exact`, `CER`, `WER`, dan device/versi (`campus_pixel`, API 36, `google_mlkit_text_recognition` versi terkunci di `pubspec.lock`). Sertakan juga distribusi `parsed.source` per set (`geometri`/`kolom`/`kolom±N`/`teks`) — ini bahan diagnosis Fase 2.

- [ ] **Step 3: Bandingkan D dengan angka historis**

Expected: CER D dalam rentang **15,2%–21,2%** (18,2% ±3 poin persen). Bila di luar rentang, **jangan** lanjut ke Task 8 — laporkan `DONE_WITH_CONCERNS` dengan angka aktual, distribusi `source`, dan dugaan beda perangkat/versi ML Kit. Menurut spec, selisih >3 poin **tidak** otomatis dianggap pemulihan salah, tapi harus dilaporkan sebelum perbaikan apa pun ditulis.

- [ ] **Step 4: Commit**

```bash
git add smart_receipt/OCR_BASELINE.md
git commit -m "test(ocr): catat baseline akurasi kelima set struk"
```

---

### Task 8: Instrumentasi untuk diagnosis

**Files:**
- Modify: `smart_receipt/lib/ocr/receipt_parser.dart`
- Modify: `smart_receipt/integration_test/ocr_harness.dart`
- Test: `smart_receipt/test/receipt_parser_diagnostics_test.dart`

**Interfaces:**
- Consumes: `ReceiptParser`, `ParsedReceipt`.
- Produces:
  - `class ParsedReceipt` mendapat dua field baru: `final List<String> candidateSources;` (source tiap kandidat) dan `final List<int> candidateScores;` (skor tiap kandidat, urutan sama).
  - `class ParsedReceipt` mendapat `final int rejectedWithoutNumbers;` — jumlah baris yang ditolak `_readItem` karena `parts.numbers.isEmpty`.
  - Harness mencetak `source` + skor semua kandidat dan `rejectedWithoutNumbers` per struk.

- [ ] **Step 1: Tulis test yang gagal**

```dart
// smart_receipt/test/receipt_parser_diagnostics_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

OcrRawResult _raw(List<String> lines) => OcrRawResult(
      lines: <OcrLine>[
        for (int i = 0; i < lines.length; i++)
          OcrLine(
            text: lines[i],
            left: 0,
            top: i * 20.0,
            right: 400,
            bottom: i * 20.0 + 18,
          ),
      ],
      fullText: lines.join('\n'),
    );

void main() {
  test('kandidat dan skornya terekspos, pemenang adalah skor tertinggi',
      () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'INDOMARET',
      'MIE INSTAN GORENG',
      '  3.500',
      'TOTAL',
      '  3.500',
    ]));
    expect(p.candidateSources, isNotEmpty);
    expect(p.candidateSources.length, p.candidateScores.length);
    expect(p.candidateSources, contains(p.source));
    final int best = p.candidateScores.reduce((int a, int b) => a > b ? a : b);
    expect(p.candidateScores[p.candidateSources.indexOf(p.source)], best);
  });

  test('baris tanpa angka dihitung sebagai rejectedWithoutNumbers', () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'INDOMARET',
      'Jl. Kaliurang KM 5',
      'MIE INSTAN GORENG',
      '  3.500',
    ]));
    expect(p.rejectedWithoutNumbers, greaterThan(0));
  });
}
```

- [ ] **Step 2: Jalankan test, pastikan gagal**

Run: `cd smart_receipt && flutter test test/receipt_parser_diagnostics_test.dart`

Expected: FAIL — `candidateSources`/`candidateScores`/`rejectedWithoutNumbers` belum ada.

- [ ] **Step 3: Implementasikan instrumentasi di `receipt_parser.dart`**

- Tambah tiga field opsional ke konstruktor `ParsedReceipt` dengan default kosong/0, dan field final-nya.
- Di `parse()`, setelah `candidates.sort(...)`, isi `candidateSources` = `[for (c in candidates) c.source]` dan `candidateScores` = `[for (c in candidates) scoreOf(c)]` **pada kandidat yang menang** (salin ke hasil akhir sebelum `return candidates.first`).
- Tambah penghitung `int rejectedWithoutNumbers = 0;` sebagai field instance parser, di-reset di awal `parse()`, dan dinaikkan di `_readItem` tepat setelah `if (parts.numbers.isEmpty || parts.name.isEmpty)` — hanya untuk cabang `numbers.isEmpty`. Teruskan ke setiap `ParsedReceipt` yang dibangun `_parseRows` (tambah parameter ke `_parseRows`).
- **Jangan mengubah logika pemilihan kandidat.** Instrumentasi hanya membaca.

- [ ] **Step 4: Jalankan test, pastikan lulus**

Run: `cd smart_receipt && flutter test test/receipt_parser_diagnostics_test.dart test/receipt_parser_test.dart`

Expected: PASS, dan `receipt_parser_test.dart` tetap lulus semua (instrumentasi tidak boleh mengubah perilaku).

- [ ] **Step 5: Cetak diagnostik dari harness**

Di `ocr_harness.dart`, tambahkan ke blok laporan per struk:

```dart
  candidates : ${p.candidateSources.join(', ')}
  scores     : ${p.candidateScores.join(', ')}
  rejected   : ${p.rejectedWithoutNumbers} baris tanpa angka
```

- [ ] **Step 6: Jalankan seluruh suite**

Run: `cd smart_receipt && flutter test && flutter analyze`

Expected: semua lulus, analyzer bersih.

- [ ] **Step 7: Commit**

```bash
git add smart_receipt/lib/ocr/receipt_parser.dart smart_receipt/integration_test/ocr_harness.dart smart_receipt/test/receipt_parser_diagnostics_test.dart
git commit -m "feat(ocr): instrumentasi kandidat parser untuk diagnosis"
```

---

### Task 9: Diagnosis terukur tiga struk gagal

**Files:**
- Create: `docs/superpowers/specs/2026-11-23-ocr-diagnosis.md`

**Interfaces:**
- Consumes: harness + diagnostik dari Task 8; baseline dari Task 7.
- Produces: dokumen diagnosis yang menyebut, untuk `valc_05`, `valc_09`, `vald_08` (dan struk lain dengan `item count` meleset): kandidat mana yang menang, skor semua kandidat, kandidat mana yang **seharusnya** menang menurut ground truth, dan masuk kategori (a)/(b)/(c) menurut spec §2:
  - **(a)** `_measureColumnShift` salah pilih ofset
  - **(b)** kandidat benar ada tapi kalah `scoreOf`
  - **(c)** tidak ada kandidat yang benar (perlu jangkauan lebih luas / pengukuran per-kolom diperbaiki)

- [ ] **Step 1: Ukur C dan D dengan diagnostik penuh**

```bash
bash smart_receipt/tool/ocr_assets.sh run heldout_c
bash smart_receipt/tool/ocr_assets.sh run heldout_d
```

Simpan keluaran lengkap ke `docs/superpowers/specs/2026-11-23-ocr-diagnosis.md` bagian lampiran.

- [ ] **Step 2: Untuk setiap struk yang `item count` meleset, tentukan (a)/(b)/(c)**

Bandingkan `candidates`/`scores` dengan item yang hilang. Pertanyaan yang harus dijawab eksplisit: apakah ada kandidat yang menghasilkan item yang tepat? Bila ada, ia kandidat dengan `source` apa dan skornya berapa, dan mengapa kalah? Bila tidak ada, berapa `Δy` sebenarnya antara kolom harga dan baris nama (dari `rowDump` + `raw lines`)?

- [ ] **Step 3: Tulis dokumen diagnosis**

Wajib memuat: tabel per struk (`name|missing items|winning source|score|best-by-truth source|its score|verdict a/b/c`), lalu satu paragraf kesimpulan yang menyebut **satu** akar penyebab dominan. Bila diagnosis menunjukkan penyebabnya kualitas foto (OCR keluar sampah sejak awal), tulis itu — dan Fase 2 berhenti di situ.

- [ ] **Step 4: Laporkan ke controller sebelum menulis perbaikan**

Reply dengan ringkasan: jumlah struk per kategori (a)/(b)/(c), akar penyebab dominan, dan usulan perbaikan satu kalimat. **Jangan menulis perbaikan di task ini.**

- [ ] **Step 5: Commit**

```bash
git add docs/superpowers/specs/2026-11-23-ocr-diagnosis.md
git commit -m "docs(ocr): diagnosis terukur struk yang gagal diparse"
```

---

### Task 10: Terapkan perbaikan sesuai diagnosis

**Files:** ditentukan oleh hasil Task 9. Kemungkinan besar salah satu dari:
- `smart_receipt/lib/ocr/receipt_parser.dart` (`_measureColumnShift`, `scoreOf`, atau `parse()`)
- Test: `smart_receipt/test/receipt_parser_shift_test.dart`

**Interfaces:**
- Consumes: `ReceiptParser`, `ParsedReceipt`, `scoreOf`.
- Produces: tidak ada API baru. Perilaku berubah hanya pada kasus yang didiagnosis.

> **Task ini digerakkan diagnosis.** Bila Task 9 menyimpulkan (a), implementer mengubah pemilihan ofset di `_measureColumnShift`. Bila (b), mengubah `scoreOf`. Bila (c), memperluas jangkauan. Bila penyebabnya kualitas foto, **task ini dilewati** dan spec menyatakan batas itu diketahui. Controller memberi ruling setelah Task 9; jangan menebak.

- [ ] **Step 1: Tulis test regresi yang gagal, memakai baris OCR nyata dari struk yang gagal**

Test harus mereproduksi satu struk dari Task 9 secara harfiah (baris `OcrLine` hasil ML Kit yang tercatat di `raw OCR`), dengan asersi jumlah item yang benar:

```dart
// smart_receipt/test/receipt_parser_shift_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

/// Baris OCR nyata untuk valc_05 (dari diagnosis Task 9).
OcrRawResult _valc05() => OcrRawResult(
      lines: <OcrLine>[
        // ... salin apa adanya dari lampiran diagnosis ...
      ],
      fullText: '',
    );

void main() {
  test('valc_05: semua item yang terbaca mendapat harga', () {
    final ParsedReceipt p = ReceiptParser().parse(_valc05());
    expect(p.items.where((i) => i.price > 0).length, greaterThanOrEqualTo(3));
  });
}
```

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `cd smart_receipt && flutter test test/receipt_parser_shift_test.dart`

Expected: FAIL sesuai diagnosis.

- [ ] **Step 3: Terapkan perbaikan yang diruling controller**

Batasan wajib:
- Perbaikan tidak boleh membuat `ReceiptParser` bergantung pada nama file atau isi struk tertentu.
- Bila mengubah `_measureColumnShift`: pilih minimum dengan tie-break yang memakai kesesuaian aritmetika, **bukan** urutan pemindaian; jangan mengubah konstanta `steps`/`lo`/`hi` tanpa mengukur dampaknya.
- Bila mengubah `scoreOf`: pertahankan `discountTotal` dan `taxTotal` dalam rumus gap.
- Tambah test bahwa struk dengan **diskon dan pajak** (`Σitem + pajak − diskon = total`) tidak disimpulkan "kolom bergeser": pakai fixture yang sudah ada di `receipt_parser_test.dart` (cari `discount`), dan pastikan jumlah item tidak berubah. Ini Review Focus 5.
- Tambah **dua** test negatif yang membuktikan perbaikan tidak merusak:
  1. **struk yang sudah benar** (harga sejajar sempurna) — `source` dan daftar item tidak berubah;
  2. **struk satu kolom tanpa tabel** (teks mengalir, harga di akhir baris yang sama, tidak ada kolom kanan) — `recompute` tidak boleh memaksa jalur `kolom`, dan item tetap terbaca. Ini Review Focus 1.

- [ ] **Step 4: Jalankan seluruh suite parser**

Run: `cd smart_receipt && flutter test test/receipt_parser_test.dart test/receipt_parser_shift_test.dart test/receipt_parser_diagnostics_test.dart`

Expected: semua lulus, termasuk test group "shifted columns from noisy photos".

- [ ] **Step 5: Ukur ulang dev, A, B, C**

```bash
for s in dev heldout heldout_b heldout_c; do bash smart_receipt/tool/ocr_assets.sh run $s; done
```

Expected: `item name recall` **tidak turun** pada setiap set dibanding `OCR_BASELINE.md`. Bila turun di set mana pun, **batalkan** perbaikan dan laporkan.

- [ ] **Step 6: Commit**

```bash
git add smart_receipt/lib/ocr smart_receipt/test
git commit -m "fix(ocr): perbaiki akar penyebab item kehilangan harga"
```

---

### Task 11: Uji sinyal pemisah nama sampah

**Files:**
- Create: `ML/uji_sinyal_nama.py`
- Create: `docs/superpowers/specs/2026-11-23-ocr-sinyal-nama.md`

**Interfaces:**
- Consumes: `real_struk_*.csv` (label item asli) dan daftar nama sampah dari `OCR_BASELINE.md`; `ML/export_linear.py::replay`.
- Produces: dokumen keputusan yang menyatakan, untuk tiap sinyal kandidat, apakah ia memisahkan nama item asli dari nama sampah — dengan angka.

- [ ] **Step 1: Tulis skrip uji sinyal**

`ML/uji_sinyal_nama.py` membandingkan dua populasi:
- **positif**: 500 nama item asli dari `real_struk_train.csv` + `Dataset_SmartReceipt_Sintetis.csv`
- **negatif**: nama sampah yang benar-benar muncul di keluaran parser (`GRAD TOTAL`, `TUHAI`, `KEEALI`, `SUS TBTAL` dari `OCR_TESTING.md`) ditambah varian OCR-rusak yang dihasilkan dari nama positif (hapus/acak 1–2 karakter)

Untuk tiap sinyal, hitung presisi/recall dan cetak tabel:
1. `confidence` classifier pada ambang 0.37, 0.5, 0.7
2. `hasDigitInsideWord` (digit di tengah kata)
3. `vowelRatio` di luar rentang [0,15]–[0,85]
4. katalog: `ItemClassifier` setara-cocok (exact/token-set/fuzzy)

- [ ] **Step 2: Jalankan dan catat hasil**

Run: `cd ML && .venv/bin/python uji_sinyal_nama.py`

Expected: tabel tercetak. Sinyal dianggap **layak dipakai** hanya bila memisahkan dengan recall ≥ 0,5 pada populasi negatif **dan** presisi ≥ 0,95 pada populasi positif (yaitu tidak membuang nama item asli lebih dari 5%).

- [ ] **Step 3: Tulis dokumen keputusan**

`docs/superpowers/specs/2026-11-23-ocr-sinyal-nama.md` memuat tabel hasil dan vonis per sinyal: **layak** atau **tidak layak**. Bila tidak ada yang layak, dokumen menyatakan Fase 3 dihentikan dan `jumlah item tepat` 7/10 diterima sebagai batas yang diketahui — sesuai spec §3.

- [ ] **Step 4: Laporkan ke controller**

Reply dengan: sinyal mana (bila ada) yang layak, angkanya, dan usulan ambangnya. **Jangan menerapkan sinyal apa pun di task ini** — penerapan adalah task terpisah yang diputuskan controller.

- [ ] **Step 5: Commit**

```bash
git add ML/uji_sinyal_nama.py docs/superpowers/specs/2026-11-23-ocr-sinyal-nama.md
git commit -m "test(ocr): ukur sinyal pemisah nama item vs nama sampah"
```

---

### Task 12: Terapkan sinyal (hanya bila Task 11 menyatakan layak)

**Files:**
- Modify: `smart_receipt/lib/ocr/receipt_parser.dart`
- Modify: `smart_receipt/lib/ocr/ocr_service.dart`
- Test: `smart_receipt/test/receipt_parser_name_signal_test.dart`

**Interfaces:**
- Consumes: `ItemClassifier` (opsional), `ParsedReceipt`.
- Produces:
  - `ReceiptParser({ItemClassifier? classifier})` — parameter opsional baru. `null` = perilaku baseline (test lama tidak berubah).
  - `OcrService` menerima `ItemClassifier? classifier` dan meneruskannya ke `ReceiptParser`.

> **Task ini hanya dijalankan bila Task 11 menyatakan ada sinyal layak.** Bila tidak, lewati seluruh task ini dan catat di laporan akhir.

- [ ] **Step 1: Tulis test yang gagal**

```dart
// smart_receipt/test/receipt_parser_name_signal_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/item_classifier.dart';
import 'package:smart_receipt/ocr/image_quality.dart';
import 'package:smart_receipt/ocr/ocr_raw_text.dart';
import 'package:smart_receipt/ocr/receipt_parser.dart';

OcrRawResult _raw(List<String> lines) => OcrRawResult(
      lines: <OcrLine>[
        for (int i = 0; i < lines.length; i++)
          OcrLine(
            text: lines[i],
            left: 0,
            top: i * 20.0,
            right: 400,
            bottom: i * 20.0 + 18,
          ),
      ],
      fullText: lines.join('\n'),
    );

Future<ItemClassifier> _loaded() async {
  final ItemClassifier c = ItemClassifier();
  await c.loadFromJson(
    modelJson: jsonDecode(File('assets/model_kategori_linear.json').readAsStringSync())
        as Map<String, dynamic>,
    catalogJson: jsonDecode(File('assets/katalog_produk.json').readAsStringSync())
        as Map<String, dynamic>,
    rulesJson: jsonDecode(
            File('assets/text_normalization_id.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return c;
}

void main() {
  test('tanpa classifier, item dengan nama normal tetap lolos penuh', () {
    final ParsedReceipt p = ReceiptParser().parse(_raw(<String>[
      'INDOMARET',
      'MIE INSTAN GORENG',
      '  3.500',
      'TOTAL',
      '  3.500',
    ]));
    expect(p.items.map((i) => i.name), contains('MIE INSTAN GORENG'));
  });

  test('classifier null menonaktifkan sinyal, bukan melempar', () {
    final ReceiptParser p = ReceiptParser(classifier: null);
    expect(
      () => p.parse(_raw(<String>[
        'TOKO A',
        'BARANG APA SAJA',
        '  1.000',
        'TOTAL',
        '  1.000',
      ])),
      returnsNormally,
    );
  });
}
```

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `cd smart_receipt && flutter test test/receipt_parser_name_signal_test.dart`

Expected: FAIL — `ReceiptParser` belum menerima `classifier`.

- [ ] **Step 3: Terapkan sinyal di `_readItem`**

Sinyal diterapkan **setelah** gerbang `numbers.isEmpty`/`name.isEmpty` yang sudah ada (supaya tidak mengubah arti gerbang itu), dan hanya bila `classifier != null`. Aturannya persis seperti yang diruling controller dari Task 11 — jangan menambah sinyal lain.

- [ ] **Step 4: Jalankan seluruh suite**

Run: `cd smart_receipt && flutter test && flutter analyze`

Expected: semua lulus. Bila `receipt_parser_test.dart` pecah, berarti sinyal membuang item asli → **batalkan** dan laporkan.

- [ ] **Step 5: Ukur ulang dev, A, B, C**

```bash
for s in dev heldout heldout_b heldout_c; do bash smart_receipt/tool/ocr_assets.sh run $s; done
```

Expected: `item name recall` **tidak turun** dan `item count exact` **naik** di minimal satu set. Bila recall turun, batalkan.

- [ ] **Step 6: Commit**

```bash
git add smart_receipt/lib/ocr smart_receipt/test
git commit -m "feat(ocr): buang nama sampah memakai sinyal terukur"
```

---

### Task 13: Pengukuran final dan tulis ulang `OCR_TESTING.md`

**Files:**
- Create: `smart_receipt/OCR_TESTING.md`
- Modify: `smart_receipt/OCR_BASELINE.md`

**Interfaces:**
- Consumes: harness, set E.
- Produces: dokumen hasil akhir dengan angka sebelum/sesudah.

- [ ] **Step 1: Ukur set E (sekali saja) dan D**

```bash
bash smart_receipt/tool/ocr_assets.sh run heldout_e
bash smart_receipt/tool/ocr_assets.sh run heldout_d
```

Set E **belum pernah** dipakai tuning apa pun. Ini satu-satunya pengukurannya.

- [ ] **Step 2: Tulis `OCR_TESTING.md`**

Pulihkan struktur lama (`git show 7fb4809:smart_receipt/OCR_TESTING.md`) sebagai acuan, lalu isi dengan: cara menjalankan, metrik, tabel set data, tabel **sebelum/sesudah** untuk dev/A/B/C, tabel baseline D, dan tabel hasil E. Wajib memuat bagian batas yang diketahui, dengan minimal:
- Struk CORD adalah restoran berbahasa Inggris; hanya 3 foto minimarket Indonesia.
- Anotasi CORD kadang keliru (baris diskon dilabeli item, kuantitas ikut di nama).
- Foto CORD beresolusi rendah; bila OCR keluar sampah, itu kualitas foto.
- Diagnostik "label lolos" memakai proksi insertion, bukan ground truth.
- Fase 3 dinyatakan layak/tidak layak beserta angkanya.

- [ ] **Step 3: Verifikasi semua angka di dokumen berasal dari keluaran harness**

Untuk setiap angka di `OCR_TESTING.md`, harus ada blok `SUMMARY` yang sesuai di riwayat perintah. Jangan menulis angka dari ingatan atau dari dokumen lama.

- [ ] **Step 4: Commit**

```bash
git add smart_receipt/OCR_TESTING.md smart_receipt/OCR_BASELINE.md
git commit -m "docs(ocr): hasil pengukuran akhir dan batas yang diketahui"
```

---

### Task 14: Verifikasi akhir cabang

**Files:** tidak ada berkas baru.

**Interfaces:**
- Consumes: seluruh task sebelumnya.
- Produces: bukti bahwa cabang layak digabung.

- [ ] **Step 1: Jalankan seluruh test Dart**

Run: `cd smart_receipt && flutter test`

Expected: semua lulus, 0 gagal, tidak ada "A Timer is still pending".

- [ ] **Step 2: Jalankan analyzer**

Run: `cd smart_receipt && flutter analyze`

Expected: `No issues found!`

- [ ] **Step 3: Jalankan test Python ML (tidak boleh ada regresi)**

Run: `cd ML && .venv/bin/python -m pytest -q`

Expected: 43 lulus.

- [ ] **Step 4: Verifikasi batas aset dan larangan dependensi**

Run:
```bash
ls -l smart_receipt/assets/*.json
git diff --stat main -- smart_receipt/pubspec.yaml
```

Expected: `model_kategori_linear.json` + `katalog_produk.json` ≤ 6 MB; diff `pubspec.yaml` hanya menambah `google_mlkit_text_recognition`, `image`, dan `integration_test` — tidak ada paket lain.

- [ ] **Step 5: Verifikasi tidak ada sisa kode yang tidak dipulihkan**

Run:
```bash
grep -rn "TfidfNaiveBayes\|MLClassifierService\|CorrectionTrainingService\|model_kategori_produk\|review_margin" smart_receipt/lib smart_receipt/test || echo "bersih"
```

Expected: `bersih`.

- [ ] **Step 6: Verifikasi klaim recall tidak turun**

Bandingkan setiap angka `item name recall` di `OCR_TESTING.md` dengan `OCR_BASELINE.md`. Setiap set harus ≥ baseline-nya. Bila ada yang turun, **jangan** merge — laporkan.

- [ ] **Step 7: Commit (bila ada perbaikan)**

```bash
git add -A
git commit -m "chore(ocr): verifikasi akhir cabang OCR"
```
