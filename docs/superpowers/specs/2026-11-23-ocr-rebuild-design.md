# Desain: Pemulihan dan Perbaikan Pipeline OCR

Tanggal: 2026-11-23
Status: menunggu persetujuan
Branch: `rebuild/ocr` (dibuat dari `rebuild/ml-kategori`)

> **Koreksi penting (2026-11-23, hasil pemeriksa builder).** Versi pertama
> dokumen ini mengklaim dua penyebab "belum pernah ditambal". **Klaim itu
> salah**, dan terbukti dari kode yang akan dipulihkan sendiri:
>
> 1. **Kolom harga bergeser SUDAH ditambal.** `receipt_parser.dart:404-420`
>    mencoba lima hipotesis geser baris (`extraRows` −2..+2) dan memilih lewat
>    skor aritmetika; `:855-951` (`_measureColumnShift`) mengukur geseran
>    per-kolom pada 96 ofset; `receipt_parser_test.dart:603-660` punya test
>    khusus "shifted columns from noisy photos". Yang mungkin gagal bukan
>    "tidak ada tahap pelurusan", melainkan `_measureColumnShift` yang mengambil
>    minimum *pertama* (bisa salah satu pitch penuh) dan `extraRows` yang hanya
>    menjangkau ±2 dari situ.
> 2. **Aturan "lemah + tanpa harga → buang" tidak mungkin berfungsi.**
>    `_readItem` (`:1775`) sudah menolak baris tanpa angka, jadi **tidak ada
>    item yang lolos tanpa harga**. Dan label sampah yang dikutip justru
>    ber-confidence di atas ambang: `GRAD TOTAL` 0.3716, `KEEALI` 0.3721,
>    `SUS TBTAL` 0.3880 (ambang 0.37), sehingga gerbang confidence tidak
>    memisahkan sampah dari item asli.
>
> Konsekuensinya, kedua "perbaikan" di dokumen ini diganti diagnosis-dulu
> (lihat Fase 2 dan 3); ruang lingkup pemulihan dan pengukuran tetap seperti
> semula.

## Intent & why

Modul OCR dihapus bersama ML pada commit `0162cf8` dengan rencana dibangun
ulang. Pipeline ML sudah selesai dan terukur (akurasi CORD 9-kelas **0.8022**
pada artefak yang dikirim, paritas Python↔Dart 324/324). Sekarang OCR
dipulihkan dan diperbaiki.

Alasannya bukan "OCR-nya rusak". OCR lama sudah diukur dengan benar dan
kelemahannya sudah terdokumentasi dari set held-out D yang diukur sekali:

| Metrik (held-out D, 10 struk) | Nilai |
|---|---|
| Item ketemu | 30/45 (**66,7%**) |
| Jumlah item tepat | 7/10 |
| Total tepat | 8/10 |
| CER | **18,2%** (99 edit / 544 karakter) |
| WER | **35,2%** (43 edit / 122 kata) |

Yang membuat pekerjaan ini layak: **penyebab utama item hilang sudah
teridentifikasi dan belum pernah ditambal**, dan sekarang ada alat baru yang
dulu tidak ada.

1. **Kolom harga bergeser satu baris** (`valc_05`, `valc_09`, `vald_08`). Saat
   ML Kit memecah struk menjadi kolom, harga menempel ke baris berikutnya
   sehingga item kehilangan harganya lalu dibuang parser. Documentation lama
   menyebut ini "masalah pelurusan geometri, bukan kosakata; menambalnya dengan
   heuristik berisiko merusak struk yang sudah benar" — dan memang belum
   ditambal. Ini penyebab terbesar item hilang.
2. **Nama sampah lolos jadi item** (`GRAD TOTAL`, `TUHAI`, `KEEALI`). Parser
   hanya punya daftar kata untuk membuang baris ringkasan; nama yang rusak
   berat tidak dikenali sebagai apa pun, jadi dianggap item.
3. **Klasifikasi kategori baru** (0.8022, probabilitas terkalibrasi) plus
   **katalog produk** dengan fuzzy matching belum pernah dipakai sebagai
   *validator* nama item. Dulu tidak mungkin: classifier NB lama saturasi
   sehingga confidence-nya tidak bisa dipakai untuk memutuskan apa pun.

Jadi tujuannya bukan "mengganti parser 2.492 baris" — parser itu sudah
melewati 5 ronde bug yang ditemukan dari data held-out. Tujuannya menambal dua
penyebab kegagalan yang sudah terukur, memakai alat yang baru tersedia, dan
mengukurnya dengan protokol yang sama seperti sebelumnya sehingga angkanya
bisa dibandingkan langsung.

## Goals

- Pipeline OCR berjalan end-to-end lagi: foto → prapemrosesan → ML Kit →
  koreksi teks → parser → klasifikasi kategori (`ItemClassifier` baru) →
  layar review.
- **Mengurangi item yang hilang akibat kolom harga bergeser**, diukur sebagai
  kenaikan `item count exact` dan penurunan CER/WER pada set held-out.
- **Mengurangi nama sampah yang lolos jadi item**, diukur sebagai kenaikan
  `jumlah item tepat` tanpa menurunkan `item ketemu`.
- **Tidak ada regresi**: pada set yang sama, CER/WER/item-ketemu tidak boleh
  lebih buruk daripada baseline yang diukur ulang dari kode yang dipulihkan.
- Semua klaim memakai protokol pengukuran yang sama dengan riset sebelumnya
  (`OCR_TESTING.md`), sehingga angka sebelum/sesudah sebanding.

## Non-goals

- **Tidak merombak parser menjadi geometri-first.** Pendekatan itu (lihat
  Approaches) membuang 2.492 baris yang sudah teruji dan tidak bisa dibandingkan
  dengan baseline mana pun.
- **Tidak mengganti mesin OCR.** Tetap Google ML Kit `text_recognition` offline,
  model Latin. Mengganti mesin (Tesseract/Paddle) akan mengubah domain error dan
  membatalkan seluruh baseline.
- **Tidak memulihkan `correction_training_service` / tabel `CategoryCorrection`.**
  Fitur "belajar dari koreksi pengguna" terpisah dari OCR, butuh migrasi skema
  database, dan tidak punya angka manfaat. Menjadi follow-up tersendiri.
- **Tidak memulihkan `tfidf_classifier.dart`, `ml_classifier_service.dart`,
  `receipt_classifier.dart`, `model_evaluator.dart`, `text_normalizer.dart`
  lama.** Semuanya sudah digantikan: `lib/ml/item_classifier.dart`,
  `lib/ml/text_normalizer.dart` (teruji 326 kasus paritas), dan
  `assets/model_kategori_linear.json`.
- **Tidak menambah kategori aplikasi** di luar 9 yang ada — akan membatalkan
  migrasi database.
- **Tidak menuning ambang review berdasarkan set held-out.** Ambang 0.37 sudah
  dikalibrasi di validasi; OCR tidak boleh mengubahnya.

## Anti-goals

- Menurunkan `item ketemu` demi menaikkan presisi. Item yang hilang lebih mahal
  daripada item yang salah kategori: yang hilang tidak pernah bisa dikoreksi
  pengguna, yang salah kategori bisa.
- Menambal `valc_05`/`valc_09`/`vald_08` secara khusus (per-struk). Itu hafalan,
  bukan perbaikan.
- Mengklaim perbaikan dari set yang dipakai untuk tuning.

## Constraints

- **Tanpa dependensi Flutter baru.** Yang dikembalikan hanya dependensi yang
  dulu memang ada: `google_mlkit_text_recognition ^0.14.0`, `image ^4.2.0`,
  `path_provider ^2.1.0`.
- **Aset tetap ≤ 6 MB gabungan** untuk model + katalog. OCR tidak menambah aset
  terbundel (foto uji tidak masuk APK).
- **Satu sumber normalisasi teks**: `lib/ml/text_normalizer.dart` +
  `assets/text_normalization_id.json`. Kode OCR wajib memakai itu, bukan
  salinan baru.
- **Klasifikasi hanya lewat `ItemClassifier`.** Tidak ada jalur klasifikasi
  kedua.
- **Pengukuran hanya bisa dijalankan di perangkat/emulator** karena memakai ML
  Kit asli. Emulator `campus_pixel` tersedia.
- **Domain data**: struk CORD adalah struk restoran berbahasa Inggris
  (lisensi CC-BY-4.0); struk minimarket Indonesia hanya 3 foto sendiri. Klaim
  harus menyebut ini.

## Approaches

### A. Pulihkan + tambal titik sakit terukur (dipilih)

Pulihkan `lib/ocr/`, 3 layar scan, navigasi, dan harness pengukuran dari
`7fb4809`. Jalankan ulang baseline untuk memastikan reproduksi. Lalu kerjakan
dua perbaikan yang penyebabnya sudah terdokumentasi: pelurusan kolom harga, dan
validasi nama item memakai katalog + confidence.

- **Trade-off**: parser lama tetap rapuh secara struktural — perbaikannya
  menambal dua mode kegagalan, bukan menghilangkan kelas masalahnya. Tapi
  setiap langkah punya angka sebelum/sesudah, dan tidak ada baseline yang hilang.
- **Kenapa dipilih**: parser sudah melalui 5 ronde bug dari data held-out;
  membuangnya berarti mengulang seluruh pekerjaan itu tanpa pembanding.

### B. Rombak parser menjadi geometri-first

Ganti parser kosakata dengan pengelompokan baris berbasis posisi (kolom
terdeteksi dari histogram `left`/`right`, baris dari klaster `centerY`), lalu
baca item murni dari geometri tanpa daftar kata.

- **Trade-off**: lebih kokoh jangka panjang untuk format struk baru, tapi
  kerjaan besar, membuang 2.492 baris teruji, dan **tidak punya baseline** —
  angka 66,7% / CER 18,2% tidak bisa dipakai membandingkan karena parser lama
  yang menghasilkannya.
- **Kenapa tidak dipilih sekarang**: risikonya besar dan hasilnya tidak bisa
  dinyatakan sebagai perbaikan terukur. Bisa dipertimbangkan setelah A selesai
  dan ada baseline baru yang stabil.

### C. Ganti mesin OCR (Tesseract/Paddle on-device)

- **Kenapa tidak dipilih**: mengubah domain error sepenuhnya, membatalkan semua
  baseline, menambah ukuran aplikasi puluhan MB, dan ML Kit sudah offline serta
  memadai. Tidak ada bukti mesin lain lebih baik pada struk termal Indonesia.

**Keputusan**: A. Alasan utamanya bukan "A lebih mudah", tapi "A adalah
satu-satunya pilihan yang hasilnya bisa dinyatakan sebagai perbaikan terukur
terhadap baseline yang ada".

## Rancangan teknis

### 1. Lokasi Fase 1 — klasifikasi kategori ada di layar, validasi item di parser

Pemisahan ini menjawab pertanyaan "di mana validasi berjalan" dengan tegas:

- **Klasifikasi kategori** (untuk mengisi chip kategori) tetap di layar, lewat
  `ItemClassifier` dari `Provider` — seperti sekarang. Harness tidak mengukurnya.
- **Validasi nama item** (fase 3), bila ada sinyal yang dipakai, dijalankan di
  dalam `ReceiptParser` supaya terukur oleh harness. Konsekuensinya:
  `ReceiptParser` menerima `ItemClassifier?` opsional; bila `null` (mis. di unit
  test lama), validasi dilewati dan perilaku kembali ke baseline. Ini yang
  menjaga `receipt_parser_test.dart` tetap hijau dan menjaga parser tetap murni
  terhadap input.

> Catatan biaya: `parse()` membangun ~7 kandidat dan `_retryOcr` bisa menambah 2
> pass, jadi validasi di dalam `_parseRows` berjalan 7–21× per struk. Dengan ~20
> item dan ~1 ms/item, itu puluhan ms — dapat diterima, tapi disebut agar tidak
> mengagetkan.

Dipulihkan apa adanya dari `7fb4809` (daftar lengkap hasil audit builder —
tabel versi pertama melewatkan enam baris ini):

| Berkas | Baris | Perubahan yang diperlukan |
|---|---|---|
| `lib/ocr/ocr_engine.dart` | 103 | tidak ada |
| `lib/ocr/ocr_raw_text.dart` | 61 | tidak ada |
| `lib/ocr/ocr_accuracy.dart` | 131 | tidak ada |
| `lib/ocr/ocr_abbreviations.dart` | 218 | tidak ada |
| `lib/ocr/image_quality.dart` | 1.284 | tidak ada |
| `lib/ocr/ocr_text_corrector.dart` | 420 | tidak ada |
| `lib/ocr/ocr_voting.dart` | 175 | tidak ada |
| `lib/ocr/receipt_parser.dart` | 2.492 | tidak ada (dasar Fase 2) |
| `lib/ocr/ocr_service.dart` | 388 | tidak ada |
| `lib/screens/scan_receipt.dart` | 404 | tidak ada |
| `lib/screens/ocr_processing.dart` | 608 | **tidak ada perubahan classifier** — file ini tidak memanggil classifier sama sekali; hanya jalur navigasi |
| `lib/screens/category_classification.dart` | 609 | **ditulis ulang sebagian** — bukan sekadar ganti pemanggilan: `_classifyOne`, `_ModelCard`, `_PredictionCard` memakai `MLClassifierService`/`TfidfNaiveBayesEngine`/`ReceiptClassifier` yang tidak dipulihkan; semua diganti `ItemClassifier` (field `margin` dan `category` tidak ada di `ItemPrediction` baru) |
| `lib/screens/transaction_saved.dart` | 169 | dipulihkan — layar review lama menavigasi ke sini |
| `lib/widgets/app_widgets.dart` | — | kembalikan `AppBottomNav.onScan` + `_ScanButton` (~50 baris); 5 layar (`analysis`, `empty_state`, `home_dashboard`, `settings`, `transaction_history`) memakai parameter itu |
| `lib/navigation/app_nav.dart` | — | kembalikan `openScan` |
| `lib/screens/review_transaction.dart` | — | kembalikan **mode scan** (`ReviewTransactionScreen(scan:, predictions:)`) di samping mode edit yang sekarang ada; dua mode digabung |
| `lib/services/receipt_image_store.dart` | 97 | tidak ada |
| `pubspec.yaml` | — | `google_mlkit_text_recognition ^0.14.0`, `image ^4.2.0`, dan `integration_test` di dev_dependencies (`path_provider` sudah ada) |
| `integration_test/` (6 file) | — | tidak ada |
| `tool/ocr_assets.sh` | — | tidak ada |
| `smart_receipt/test_assets/struk/` | — | dipulihkan (set dev: 3 foto Indonesia + 8 struk CORD + `ground_truth.json`) |
| `.gitignore` | — | kembalikan 4 baris `/test_assets/struk/heldout*/` |
| `OCR_TESTING.md` | — | dipulihkan, ditulis ulang setelah angka baru |

Test yang dipulihkan (9 file): `ocr_abbreviations_test`, `ocr_accuracy_test`,
`ocr_text_corrector_test`, `ocr_voting_test`, `receipt_parser_test` (bersih),
plus `ocr_pipeline_test` yang impor `receipt_classifier.dart`-nya diganti
`ml/item_classifier.dart` dan asersi lexicon-nya dibuang.

Test yang **tidak** dipulihkan (sudah digantikan): `text_preprocessing_test`,
`shipped_model_test`, `category_taxonomy_test`, `model_parity_test`,
`model_evaluator_test`, `correction_training_test`, `widget_test` (versi lama
mengetes alur scan lama).

### 2. Fase 2 — diagnosis dulu, bukan tambalan (menggantikan "perbaikan 1")

**Fakta yang membatalkan rencana lama.** Parser sudah membangun 7 kandidat
(geometri, lima varian `extraRows` −2..+2, urutan teks) dan memilih lewat
`scoreOf`. Mekanisme pelurusan kolom **sudah ada dan sudah dites**. Jadi
menambah tahap H0/H1 berarti menduplikasi mekanisme yang sudah ada — tidak
boleh.

**Yang dikerjakan: diagnosis terukur atas tiga struk yang gagal.**

1. Instrumen: catat **kandidat mana yang menang** untuk tiap struk
   (`ParsedReceipt.source`), skor masing-masing kandidat, dan berapa baris item
   hilang per kandidat. Karena CORD menyimpan ground truth, bisa dihitung
   kandidat mana yang seharusnya menang tapi kalah.
2. Dari situ ada tiga kemungkinan akar masalah, masing-masing dengan perbaikan
   berbeda:
   - **(a) `_measureColumnShift` salah pilih ofset** — memindai dari
     `−2.2·pitch` dan mengambil minimum *pertama*; pada jarak baris yang seragam
     beberapa ofset menghasilkan cost 0 dan yang terpilih bisa salah satu pitch.
     Perbaikan: pilih minimum dengan tie-break aritmetika (`scoreOf`), bukan
     urutan pemindaian.
   - **(b) Kandidat benar ada tapi kalah skor** — perbaikan: `scoreOf`, bukan
     pelurusan.
   - **(c) Tidak ada kandidat yang benar** (mis. `Δy` > ±2 baris) — perbaikan:
     perluas jangkauan `extraRows` ATAU perbaiki pengukuran per-kolom; ini satu
     satu-satunya kasus yang benar-benar "belum tertangani".
3. Perbaikan hanya ditulis setelah diagnosis menyebut (a), (b), atau (c) dengan
   bukti. Tiap perbaikan wajib punya minimal satu test yang gagal tanpa
   perbaikan itu.

**Batas**: bila diagnosis menunjukkan penyebabnya kualitas foto (OCR keluar
sampah di awal), itu bukan masalah parser dan dilaporkan sebagai batas yang
diketahui — bukan ditambal paksa.

### 3. Fase 3 — sinyal baru untuk nama sampah (menggantikan "perbaikan 2")

**Fakta yang membatalkan rencana lama.** Semua item yang sampai ke filter sudah
punya harga (`_readItem` menolak baris tanpa angka), dan confidence softmax
tidak memisahkan sampah dari nama asli (0.371–0.388 untuk `GRAD TOTAL`/
`KEEALI`/`SUS TBTAL` vs 0.9576 untuk `Chicken Baked Rice` — rentangnya
tumpang tindih di sekitar ambang 0.37).

**Sinyal kandidat yang akan diuji** (dipilih berdasarkan diagnosis, bukan semua
sekaligus):

| Sinyal | Ide | Risiko |
|---|---|---|
| **Angka di dalam nama** | `SOT0 MEDAN`, `85G→856` — nama item asli jarang punya digit ditengah-tengah kata | bisa membuang `MIE SEDAP 2` |
| **Posisi region ringkasan** | baris setelah subtotal/tax adalah ringkasan, apapun teksnya | bergantung dulu pada subtotal terbaca |
| **Katalog** | satu-satunya bukti kuat (tier "Kuat") — tapi di CORD tidak ada yang cocok, jadi hanya berguna untuk struk Indonesia | tidak mengubah angka CORD |
| **Panjang + pola karakter** | `KEEALI`, `TUHAI` — rasio vokal/konsonan janggal untuk bahasa apapun | heuristik rapuh |

Mekanisme yang tetap berlaku dari rencana lama: sinyal hanya boleh membuang
baris di **fase kandidat** (sebelum jadi `ParsedItem`), dan aturannya wajib
punya test yang gagal tanpa itu. Bila tidak ada sinyal yang memisahkan sampah
dari nama asli dengan andal, **fase ini dinyatakan tidak layak dan dilaporkan
begitu saja** — memaksakan heuristik yang tidak andal lebih buruk daripada
menerima 7/10 `jumlah item tepat`.

**Batas**: klaim perbaikan `jumlah item tepat` hanya sah bila sinyal terpilih
berhasil di dev/A/B/C **tanpa** menurunkan `item ketemu` di set yang sama.

### 4. Protokol pengukuran penuh

Set lama sudah "terbakar" sebagian: A, B, C dipakai menemukan 10 bug; D diukur
sekali dan masih bersih. Karena perbaikan ini akan diiterasi, D tidak boleh
dipakai untuk tuning.

**Urutan:**

1. **Reproduksi baseline.** Setelah pemulihan dan sebelum perbaikan apa pun,
   ukur dev (10) + A + B + C + D. Target: D harus mendekati CER 18,2%. Kalau
   tidak, pemulihan belum benar dan itu harus dibereskan dulu. Ini juga
   mengukur ulang dev/A/B/C sebagai baseline baru.
2. **Iterasi hanya di dev + A + B + C** (sudah terbakar).
3. **Set E baru, bersih.** `draw_heldout_set.py` masih menyisakan 14 struk
   validation yang belum dipakai. Ambil 10 dengan seed baru, jangan dilihat
   sampai final.
4. **Final sekali**: ukur D + E setelah semua perbaikan. Klaim resmi memakai
   **E** (benar-benar bersih). D dilaporkan sebagai perbandingan
   sebelum/sesudah pada set yang sama, dengan catatan bahwa D sudah pernah
   diukur dan perbaikannya tidak dituning terhadapnya.

**Yang diukur**: CER, WER, item ketemu, jumlah item tepat, total tepat — sama
persis dengan `OCR_TESTING.md`. Ditambah dua diagnostik baru untuk mengukur
efektivitas perbaikan:

- `harga hilang` — jumlah item yang namanya terbaca tetapi tanpa harga (target
  perbaikan 1).
- `label lolos` — jumlah baris non-item yang masuk daftar item (target
  perbaikan 2).

**Unduhan**: set held-out dibuat dari split *validation* CORD
(`cord_validation_0.parquet`, 242 MB). `import_cord.py` default mengunduh
test **dan** validation; untuk pengukuran OCR hanya validation yang perlu —
unduh langsung lewat URL di `import_cord.py` (`HF_BASE` +
`validation-00000-of-00001-...parquet`) ke `ML/.cord_cache/cord_validation_0.parquet`.
CSV ML tidak perlu dibuat ulang.

**Tambahan wajib supaya harness jalan** (audit builder; tidak ada di versi
pertama dokumen):

- `integration_test` di `dev_dependencies` `pubspec.yaml`.
- `smart_receipt/test_assets/struk/` dipulihkan dari `7fb4809` (set dev).
- Emulator: `campus_pixel` (arm64-v8a, API 36, google_apis_playstore) — ABI
  sudah cocok untuk ML Kit. `emulator` tidak ada di `PATH`; pakai
  `~/Library/Android/sdk/emulator/emulator`.
- `draw_heldout_set.py` punya `SETS` hardcoded 4 entri tanpa opsi `--name`/
  `--seed`: mengambil set E berarti menambah satu entri, lalu `--check` akan
  gagal sampai set E ada di disk. `tool/ocr_assets.sh::test_file_for` perlu
  cabang `heldout_e`, dan perlu `integration_test/ocr_heldout_e_test.dart`.
- `ground_truth.json` **tidak** mencatat baris non-item, jadi diagnostik
  "label lolos" tidak punya ground truth. Keputusan: pakai proksi
  `got.length − matched` (yaitu insertion, yang sudah tercermin di CER) dan
  sebutkan proksi ini di laporan, bukan mengklaim presisi yang tidak ada.
- Diagnostik "harga hilang" secara struktural 0 karena baris tanpa harga tidak
  pernah jadi item. Untuk mengukurnya, instrumentasi penghitung di
  `_readItem` (jumlah baris yang ditolak gerbang `numbers.isEmpty`) dan
  ekspos di `ParsedReceipt`.

**Batas reproduksi baseline**: `OCR_TESTING.md` hanya mencatat "emulator API
36" untuk ronde voting, bukan untuk set D. Keluaran ML Kit bergantung versi
plugin dan perangkat, jadi bila D keluar 22% bukan 18,2%, kita tidak bisa
membedakan pemulihan salah dari perangkat/versi berbeda. Karena itu gerbang
"harus mendekati 18,2%" dilunakkan menjadi: **D harus berada dalam ±3 poin
persen**, dan selisih di luar itu dilaporkan sebagai perbedaan
perangkat/versi — bukan otomatis dianggap pemulihan salah.

### 5. Urutan kerja

1. **Fase 1** — pemulihan mekanis (tabel lengkap di §1), rewiring klasifikasi
   ke `ItemClassifier`, `category_classification` ditulis ulang sebagian, mode
   scan `review_transaction` digabung dengan mode edit.
2. **Fase 1b** — harness hidup: `integration_test` dep, `test_assets`
   dipulihkan, `.cord_cache` validation diunduh, emulator dinyalakan.
3. **Baseline** — ukur dev + A + B + C + D dari kode yang dipulihkan. Ini
   baseline resmi pengganti angka `OCR_TESTING.md` lama.
4. **Fase 2** — diagnosis tiga struk yang gagal (kandidat mana menang, kenapa),
   lalu perbaikan sesuai temuan (a)/(b)/(c). Ukur di dev/A/B/C.
5. **Fase 3** — uji sinyal kandidat untuk nama sampah; terapkan hanya yang
   memisahkan dengan andal. Ukur di dev/A/B/C. Bila tidak ada yang andal,
   laporkan dan hentikan fase ini.
6. **Final** — set E diambil dan diukur sekali; D diukur ulang.
7. `OCR_TESTING.md` ditulis ulang dengan angka baru dan batas yang diketahui.

### 6. Keputusan produk yang sudah diambil (jawaban atas pertanyaan builder)

| Pertanyaan | Keputusan |
|---|---|
| Perbaikan kolom: diagnosis atau langsung ubah `_measureColumnShift`? | **Diagnosis dulu (Fase 2)**, dengan instrumen `ParsedReceipt.source` + skor kandidat. Tidak menambah tahap duplikat. |
| Sinyal untuk nama sampah? | **Diuji di Fase 3**, bukan ditentukan sekarang. Bila tidak ada yang andal → dilaporkan tidak layak. |
| Layar review: pulihkan mode scan lama, atau tulis ulang lewat `ReceiptProvider`? | **Pulihkan mode scan lama** dan gabung dengan mode edit, supaya alur scan tetap sama seperti yang diukur dulu. `correction_training_service`/`CategoryCorrection` tetap tidak dipulihkan (lihat non-goals) — mode scan lama harus di-strip dari ketergantungan itu. |
| Di mana validasi nama berjalan? | **Di `ReceiptParser`** (lewat `ItemClassifier?` opsional) supaya terukur harness; `null` → perilaku baseline. Klasifikasi kategori tetap di layar. |
| "label lolos": proksi atau anotasi ground truth? | **Proksi insertion** (`got.length − matched`), disebut sebagai proksi di laporan. |

## Yang diserahkan ke pelaksana

- Bentuk persis struktur data hipotesis pelurusan (H0/H1) dan di mana tahap itu
  disisipkan di `ReceiptParser` — apakah di dalam `_pairByProximity` atau sebagai
  tahap baru setelahnya.
- Ambang "pergeseran seragam" (25% tinggi baris) masih tebakan terdidik; boleh
  disesuaikan, tapi harus dilaporkan bila diubah dan diukur dampaknya.
- Apakah `ocr_voting` perlu disesuaikan setelah pelurusan kolom berubah.
- Perlu tidaknya asersi baru di `receipt_parser_test.dart` untuk tiap perbaikan
  (harus ada setidaknya satu test yang gagal tanpa perbaikan).

## Risiko

| Risiko | Mitigasi |
|---|---|
| Diagnosis Fase 2 menemukan penyebab yang tidak bisa ditambal tanpa merombak parser | Hentikan dan laporkan; menerima baseline apa adanya lebih baik daripada merombak tanpa pembanding |
| Fase 3 tidak menemukan sinyal yang andal | Hentikan fase itu dan laporkan; 7/10 diterima sebagai batas yang diketahui |
| Perbaikan apa pun menurunkan `item ketemu` | Gerbang wajib: item ketemu tidak boleh turun di set yang sama |
| Baseline tidak mereproduksi 18,2% | Toleransi ±3 poin persen, selisih lebih besar dilaporkan sebagai beda perangkat/versi ML Kit |
| Set E terbakar karena iterasi | E diambil dan diukur hanya di langkah 6 |
| Klaim berlebihan dari domain CORD | Klaim dipisah: CORD (restoran, Inggris) vs 3 struk minimarket Indonesia |
| Validasi di parser mengubah `_isWeak` dan memicu retry tambahan | `_isWeak` diukur sebelum dan sesudah; bila berubah, itu dilaporkan sebagai efek samping yang diukur, bukan diabaikan |
