# SmartReceipt Machine Learning: Klasifikasi Kategori Item Struk

Dokumentasi pipeline Machine Learning untuk klasifikasi otomatis nama item struk belanja pada aplikasi **SmartReceipt**.

Model ini dirancang untuk berjalan secara lokal (*on-device*) di dalam aplikasi Flutter (offline), tanpa memerlukan server cloud atau koneksi internet.

```text
Teks Item Hasil OCR
  -> Preprocessing (flutter_id_v1)
  -> Katalog produk (exact / token-set / fuzzy) -- cocok --> Kategori
  -> jika tidak cocok: TF-IDF word 1-2gram + char_wb 2-5gram
  -> Regresi Logistik (softmax) -> Kategori / Perlu Review
```

---

## 0. Satu jalur reproduksi, satu artefak

| Peran | Berkas |
|---|---|
| Aturan preprocessing (satu-satunya) | `preprocessing.py` ≡ `smart_receipt/lib/ml/text_normalizer.dart` |
| Ekstraksi fitur | `features.py` (union `word` + `char_wb`) |
| Resep pelatihan | `training.py` |
| Ekspor JSON + oracle paritas | `export_linear.py` |
| Ekspor kontrak vektorisasi biner `SRLR1` | `export_binary.py` (`.bin` + `--verify`) |
| Konversi bobot ke TFLite | `export_tflite.py` |
| CLI pembangkit artefak | `train_real_model.py` |
| Lapisan katalog | `catalog_lookup.py` + `katalog_produk_indonesia_v1.json` |
| Pemuat model seragam (joblib **atau** JSON) | `model_loader.py` |
| Konversi `.joblib` → JSON aplikasi | `export_from_joblib.py` |
| Pembangkit fixture uji | `make_fixtures.py` |
| Pengukur gate akhir | `gate_akhir.py` |
| Pembanding varian | `compare_models.py` |
| Pengambil struk asli (CORD v2) | `import_cord.py` → `real_struk_train.csv`, `real_struk_indonesia.csv` |
| Model produksi | `model_kategori_linear.json` → sumber ekspor `.bin` + `.tflite` di `smart_receipt/assets/` |

Notebook `SmartReceipt_Klasifikasi_Kategori_v2.ipynb` dan notebook di `uts/`
**masih mendokumentasikan model Naive Bayes lama** dan bersifat historis, bukan
deskripsi pipeline yang dikirim. Sumber kebenaran sekarang adalah `training.py`
dan `export_linear.py`.

```bash
cd ML
python -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python import_cord.py        # sekali saja: unduh CORD, tulis 2 CSV
.venv/bin/python train_real_model.py \
  --base Dataset_SmartReceipt_Sintetis.csv \
  --catalog Dataset_Katalog_Indonesia_Sintetis_v1.csv \
  --real-train real_struk_train.csv \
  --real-test real_struk_indonesia.csv \
  --output model_kategori_linear.json
.venv/bin/python export_binary.py      # .bin (kontrak SRLR1) + verifikasi paritas
.venv/bin/python export_tflite.py      # .tflite (bobot) + verifikasi paritas
.venv/bin/python make_fixtures.py      # segarkan fixture uji Dart
```

CLI juga menulis `model_kategori_linear.joblib` di sebelah JSON untuk inspeksi;
yang dikirim ke aplikasi hanya `.bin` + `.tflite`, tanpa JSON. Artefak yang
dikirim **wajib** dilatih dengan `--real-train`; tanpa flag itu model kembali
runtuh pada struk asli.

---

## 1. Deskripsi Dataset

Dataset utama: `Dataset_SmartReceipt_Sintetis.csv`, diperkaya
`Dataset_Katalog_Indonesia_Sintetis_v1.csv`.

| Karakteristik | Nilai |
|---|---:|
| Total baris dataset utama | 6.026 |
| Produk / kata kunci unik | 1.419 |
| Baris katalog tambahan | 1.190 |
| Kategori target (model) | 15 |
| Kategori aplikasi | 9 |
| Train / Val / Test (mentah) | 4.474 / 762 / 790 |
| Train / Val / Test (setelah dedup) | 4.473 / 755 / 781 |

### Kolom
* `nama_produk` — nama baku produk.
* `receipt_text` — teks menyerupai keluaran OCR (singkatan, typo, noise thermal). Fitur input.
* `kategori` — label target.
* `split` — `train` / `val` / `test`.

### 15 kategori model → 9 kategori aplikasi

| Label model | Kategori aplikasi |
|---|---|
| Makanan, Minuman, Rumah Tangga, Perawatan Diri, Kesehatan, Transportasi, Elektronik, Pakaian & Fashion | id 1–8 (sama) |
| Bayi & Anak, Hewan Peliharaan, Hiburan & Hobi, Pendidikan & ATK, Rokok & Tembakau, Tagihan & Utilitas, Lainnya | `Lainnya` (id 9) |

Pemetaan ini ada di `training.LABEL_TO_CATEGORY_ID` dan disalin per kelas ke
kunci `label_to_category_id` di artefak. Konsekuensinya **31,6% baris uji
(247/781) berada di kategori `Lainnya`**, jadi laporan memuat metrik 15 kelas
dan 9 kelas sekaligus.

### Leakage guard
1. Split berbasis **produk unik**: produk val/test tidak pernah ada di train.
2. Baris val/test yang `receipt_text`-nya **identik** dengan baris train dibuang
   (9 baris uji, 7 baris validasi).
3. Produk test tidak pernah masuk data latih model ekspor (dijaga `assert`).
4. Metrik dilaporkan dari model yang dilatih pada `train` saja; artefak kiriman
   dilatih pada `train + val` dan tidak pernah menyentuh `test`.

---

## 2. Preprocessing (`flutter_id_v1`)

Satu implementasi saja: `ML/preprocessing.py` (Python) dan
`IndonesianTextPreprocessor` di `smart_receipt/lib/ml/text_normalizer.dart`
(Dart), keduanya membaca `smart_receipt/assets/text_normalization_id.json`.

1. Case folding + normalisasi karakter unicode mirip.
2. Buang persen, nominal uang, ukuran kemasan (`600ml`, `2pcs`), angka, PLU.
3. Rapatkan huruf berulang berlebihan (`aquaaa` → `aqua`).
4. Buang simbol non-alfanumerik, rapikan spasi.
5. Ekspansi singkatan (termasuk frasa multi-kata), buang satuan dan stopword.
6. Rapatkan token kembar bersebelahan (`sabun sabun` → `sabun`).

Contoh:

| Input | Hasil |
|---|---|
| `AQUA BTL 600ML` | `air mineral btl` |
| `INDOMIE GRG SPL 85G` | `mie instan grg spl` |
| `2 PERTAMAX 5,2 L` | `bensin` |
| `SABUN LIFEBUOY` | `sabun` |

> Versi lama punya tiga implementasi preprocessing berbeda. Model yang dilatih
> dengan aturan notebook hanya mencapai **56%** saat dijalankan di Dart, padahal
> laporan mengklaim 93%. Kesalahan itu sudah ditutup dan dijaga
> `test/ml_text_normalizer_test.dart` (326 kasus paritas).

---

## 3. Ekstraksi Fitur

Teks yang sudah dinormalkan diubah menjadi **satu vektor** dari union dua blok
`TfidfVectorizer` (`features.build_features`):

| Blok | Analyzer | N-gram | Fitur maks. |
|---|---|---|---:|
| `word` | `word` | 1–2 kata | 10.000 |
| `char_wb` | `char_wb` | 2–5 karakter | 20.000 |

Keduanya memakai `sublinear_tf=True` (`1 + ln(tf)`) dan `lowercase=True`.
Tiap blok dinormalkan L2 oleh vektorisernya, lalu dikalikan `1/√2` sebelum
digabung; konkatenasi akhirnya bernorma 1. Urutan blok adalah **kontrak**:
`word` lebih dulu, baru `char_wb`, sehingga dimensi total D = 30.000 dan offset
koefisien dihitung dari urutan itu.

`word` menangkap frasa seperti `mie instan`; `char_wb` menjaga kemiripan pola
saat OCR salah baca (`INDOMIE` → `1ND0M1E`, `aquaa` → `aqua`).

---

## 4. Algoritma

**Regresi Logistik multinomial (softmax)**, `C=1.0`, `max_iter=3000`,
`solver="lbfgs"`:

```text
probabilitas = softmax(coef @ x + intercept)
```

`x` adalah vektor TF-IDF union di atas; `coef` berukuran 15 × 30.000.

### Pemilihan `C`

`C=1.0` dipilih lewat 3-fold `StratifiedKFold(seed=42)` pada
`real_struk_train.csv` **saja**; `real_struk_indonesia.csv` tidak pernah dibaca
saat seleksi. Rata-rata akurasi CV:

| C | Akurasi CV struk asli |
|---:|---:|
| 0.5 | 0.8244 |
| **1.0** | **0.8398** |
| 2.0 | 0.8296 |
| 4.0 | 0.8192 |
| 8.0 | 0.8038 |

Standar deviasi lipatan ≈ 0.05, jadi kurvanya datar: `C` bukan tombol ajaib di
sini, dan `C=1.0` dipilih karena rata-rata CV tertinggi.

### Mekanisme "Perlu Review"

Ambang sekarang **berbasis probabilitas**, bukan margin log-odds:

```text
needs_review = probabilitas_top1 < review_threshold
```

`review_threshold = 0.37`, dipilih sebagai ambang **terkecil** yang memenuhi
cakupan otomatis ≥ 0.60 dan akurasi item yang diterima ≥ 0.92 pada data
validasi. Nilai ini menggantikan `margin 4.0` versi Naive Bayes; margin itu ada
hanya untuk mengakali posterior NB yang saturasi mendekati 1.000.

---

## 5. Hasil Evaluasi

Ada dua model yang mudah tertukar, dan perbedaannya penting (tabel juga
memuat kolom ketiga, SVM RBF, yang **tidak** dikirim ke aplikasi):

* **Resep eval** — dilatih pada `train` saja dengan seed 1, inilah yang
  dilaporkan `compare_models.py` dan `hasil_perbandingan_model.csv`.
* **Artefak kiriman** — dilatih pada `train + val` dengan seed 3 (akurasi
  produksi lebih tinggi) dan diukur pada 182 baris CORD held-out yang sama.

| Pengukuran | Baseline NB | LR (resep eval, seed 1) | SVM RBF (resep eval, seed 1) | LR (artefak kiriman) |
|---|---:|---:|---:|---:|
| Akurasi sintetis 15 kelas | 0.721 | 0.7490 | 0.7951 | — |
| Akurasi sintetis 9 kelas | 0.771 | 0.7785 | 0.8195 | — |
| Akurasi CORD 9 kelas (n=182) | 0.7143 | 0.8407 | 0.8022 | **0.8022** (model telanjang) / 0.7967 (dengan katalog) |
| Macro-F1-9 CORD (9 kelas) | 0.3238¹ | 0.3862 | 0.3078 | 0.3931 / 0.3837 |
| Macro-F1-9 CORD (5 kelas yang ada) | 0.518 | — | — | 0.7076 / 0.6907 |
| Cakupan review CORD @ ambang | 0.698 (margin 4.0) | — | — | 0.7363 |
| Akurasi item diterima CORD @ ambang | 0.843 (margin 4.0) | — | — | 0.9179 / 0.9104 |
| Gate review validasi (n=755) | — | — | — | cakupan 0.7192, diterima 0.9411 (9 kategori) / 0.9319 (15 label) |

¹ Angka 0.3238 milik `nb_char` di `hasil_perbandingan_model.csv` memakai
definisi *observed classes* (8 kelas). Pada definisi 9 kelas penuh nilainya
0.2878; lihat `hasil_gate_akhir.json`.

Pada baris "artefak kiriman", format `model telanjang / dengan katalog`
menunjukkan jalur `replay` tanpa lapisan katalog versus jalur orkestrator
aplikasi (normalisasi → katalog → model → fallback).

**SVM RBF hanya pembanding, bukan model kiriman.** Pada resep eval yang sama,
`svm_rbf` mengungguli `lr_union` di data sintetis (akurasi 15 kelas 0.795 vs
0.749) tetapi **kalah** di 182 baris CORD held-out (0.802 vs 0.841) dan
macro-F1-9-nya jatuh (0.308 vs 0.386). Artefak produksi tetap LR union karena
(1) lebih akurat pada struk nyata, (2) berukuran ~5 MB vs ~9 MB sparse support
vectors, dan (3) inferensinya dot-product, bukan kernel ke 16.678 support
vector per item. Jangan mengutip angka sintetis SVM sebagai akurasi produk.

### 0.841 vs 0.8022 — jangan tertukar

**0.841 adalah angka resep eval pada seed terbaik. Yang dikirim ke aplikasi
mencetak 0.8022 pada 182 baris CORD yang sama.** Jangan menyebut 0.841 sebagai
akurasi produk. Sweep seed resep eval: 0.8407 / 0.8132 / 0.8022 / 0.8077 /
0.8077 (seed 1–5); baseline `nb_char` stabil di 0.7143. Artinya kenaikan
terhadap NB tetap nyata di semua seed, tetapi 0.841 adalah ujung atas, bukan
titik operasi.

### Gate rilis dan status jujurnya

| Gate | Target | Status |
|---|---|---|
| Akurasi CORD 9 kelas | ≥ 0.78 | **MET** — 0.8022 |
| Cakupan review ≥ 0.60 + akurasi diterima ≥ 0.92 | validasi | **MET** — 0.7192 / 0.9411 |
| Cakupan + akurasi diterima di CORD | ≥ 0.60 / ≥ 0.92 | 0.7363 / 0.9179 — cakupan lulus, akurasi diterima sedikit di bawah 0.92 |
| Macro-F1-9 | ≥ 0.40 | **MISSED** — 0.3931 (9 kelas) |
| Ukuran aset | ≤ 6 MB | **MET** — 4.91 MiB |
| Latensi | ≤ 10 ms/item | **MET** — 0.079 ms/item (Dart, artefak kiriman) |

Celah 0.9179 < 0.92 pada CORD adalah **celah generalisasi yang didokumentasikan**,
bukan gate yang dilonggarkan diam-diam. Uji Dart menjaganya dengan lantai
regresi **0.88**, bukan 0.92; gate 0.92 hanya berlaku di validasi.

Macro-F1-9 0.40 **tidak terpenuhi** pada definisi 9 kelas penuh. Penyebabnya
struktural: hanya 5 dari 9 kategori aplikasi muncul di 182 baris CORD
(Makanan, Minuman, Rumah Tangga, Kesehatan, Pakaian), sehingga 4 kelas lain
(Elektronik, Transportasi, Perawatan Diri, Lainnya) tidak punya true positive
dan F1-nya 0. Pada 5 kelas yang benar-benar diuji, artefak kiriman mencapai
0.7076 versus NB 0.518 — kenaikan nyata, tetapi tidak boleh dipakai untuk
mengklaim lantai 0.40 terpenuhi. Ini deviasi yang dicatat.

### Riwayat: baseline Naive Bayes

Model lama adalah TF-IDF `char_wb` 2–5gram + Multinomial Naive Bayes
(`alpha=0.01`), dengan gerbang review berupa margin log-odds 4.0. Angka
terukurnya (182 item CORD, `baseline_metrics.json`):

| Metrik | NB |
|---|---:|
| Akurasi sintetis 15 kelas | 0.721 |
| Akurasi sintetis 9 kelas | 0.771 |
| Akurasi CORD 9 kelas | 0.7143 |
| Macro-F1-9 CORD (5 kelas ada) | 0.518 |
| Cakupan review @ margin 4.0 | 0.698 |
| Akurasi item diterima @ margin 4.0 | 0.843 |

Angka inilah justifikasi rebuild: akurasi CORD tertinggal ~13 poin dari LR,
dan posterior NB saturasi sehingga gerbang review harus memakai margin
log-odds, bukan probabilitas.

---

## 6. Integrasi ke Aplikasi (on-device)

Model diekspor oleh `export_linear.export_linear_model` ke JSON, lalu JSON itu
menjadi **sumber tunggal** dua artefak aplikasi: kontrak biner `.bin`
(`export_binary.py`) dan bobot `.tflite` (`export_tflite.py`). Tidak ada JSON
model di `smart_receipt/assets/`.

* **`ML/model_kategori_linear.json`** — sumber kebenaran (5.122.913 byte, sha256
  `e8c0b27a230dbba54eb84b333aca9a1e9087c7c13a8ad1ce7ea557db83186729`), hanya
  dipakai skrip Python.
* **`smart_receipt/assets/model_kategori_linear.bin`** — 452.638 byte, format
  `SRLR1` (little-endian, tanpa padding).
* **`smart_receipt/assets/model_kategori_linear.tflite`** — 1.801.380 byte,
  graf `Dense(15, softmax)`.

Kontrak `SRLR1` memuat semua yang dibutuhkan mesin Dart untuk menghitung fitur,
tanpa bobot:

| Bagian | Isi |
|---|---|
| header | magic `SRLR1`, versi, flag preprocessing `flutter_id_v1`, jumlah blok |
| per blok (`word`, `char_wb`) | nama, analyzer, `minN`/`maxN`, flag `sublinear_tf`/`lowercase`, bobot blok, `token_pattern`, kosakata (indeks + term), IDF float32 |
| metadata | daftar 15 kelas, peta label → id kategori, `review_threshold` 0.37, label fallback `Perlu Review` |

`coef`/`intercept` **tidak** ada di `.bin`; keduanya hanya hidup di `.tflite`.

`export_linear.replay(payload, raw)` adalah implementasi referensi inferensi
on-device **tanpa scikit-learn**: ia menormalkan teks, menghitung kedua blok
TF-IDF, menggabungkannya dengan bobot, lalu softmax. Fungsi ini juga oracle
paritas Python↔Dart. `export_binary.py --verify` merekonstruksi payload dari
`.bin` lalu membandingkannya dengan JSON pada 300 sampel eval (max diff
1,43e-08, 0 argmax berbeda).

`smart_receipt/lib/ml/item_classifier.dart` (`ItemClassifier`) memuat aset

### Jalur TFLite (konversi 2026-12-03)

Bobot yang sama dikonversi ke `.tflite` oleh `ML/export_tflite.py`:

* `smart_receipt/assets/model_kategori_linear.tflite` — **1.801.380 byte**,
  graf `Dense(15, softmax)` dari `coef`/`intercept` JSON.
* Paritas Python-side: `softmax(intercept)` TFLite vs replay JSON,
  max diff **2,98e-08**.
* Paritas 300 sampel eval: max probabilitas diff **1,82e-07**,
  0 ketidaksesuaian argmax (`test/fixtures/tflite_parity.json`).

SVM RBF **tidak** dikonversi: dense-nya 17.784 × 30.000 float32 ≈ 2,0 GB, dan
TFLite builtins tidak punya operator RBF kernel + voting one-vs-one. SVM tetap
varian laporan di `hasil_perbandingan_model.csv`, bukan aset aplikasi.
sekali saat startup lalu menjalankan urutan yang sama: normalisasi → katalog →
model → fallback. Latensi terukur **0.079 ms/item**, tanpa jaringan.

### Anggaran aset

| Aset | Ukuran |
|---|---:|
| `model_kategori_linear.bin` | 452.638 B (≈ 0,43 MiB) |
| `model_kategori_linear.tflite` | 1.801.380 B (≈ 1,72 MiB) |
| `katalog_produk.json` | 28.713 B |
| **Total** | **≈ 2,18 MiB** dari plafon 6 MB |

`assets/eval_dataset_dummy.json` (300 baris uji sintetis) juga dibundel untuk
uji regresi, tetapi bukan bagian dari anggaran model.

### Lapisan katalog

`catalog_lookup.py` (Python, oracle) dan
`smart_receipt/lib/ml/catalog_matcher.dart` (Dart) membaca
`katalog_produk.json`: **462 entri** dari 170 produk Indonesia beserta alias,
28.713 byte.

Urutan pencocokan, berhenti di tingkat pertama yang menghasilkan kandidat:

1. **exact** — teks ternormalisasi sama dengan `name` entri (skor 1.0),
2. **token-set** — himpunan token kueri = himpunan token entri (skor 0.9);
   ini kesamaan himpunan, bukan himpunan bagian,
3. **fuzzy** — jarak Levenshtein ≤ 1 (skor 0.8), hanya bila kueri **satu
   token** dan entri juga **satu token**, keduanya ≥ 6 karakter
   (`min_fuzzy_token_length`, diekspor di blok `matching` aset).

Tie-break deterministik: `category_id` terkecil, lalu `name` terkecil.

**Manfaatnya belum terbukti.** Pada CORD, katalog hanya mengenai ~1,6–2% item
dan menurunkan akurasi sekitar −0.005: satu kecocokan exact, `PLASTIK 25`,
justru berbeda dari label CORD. Lapisan ini dipertahankan karena menyasar domain
asli aplikasi (produk bermerek Indonesia yang kurang terwakili di CORD) dan
karena presisinya aman. **Jangan klaim katalog menaikkan akurasi.**

### Uji yang menjaga kontrak ini

Dart memiliki lebih dari 390 uji. Yang menjaga batas Python↔Dart dan artefak
kiriman:

| Berkas | Menjaga apa |
|---|---|
| `test/ml_parity_test.dart` | 324/324 kesepakatan Python↔Dart pada `source`, `topLabel`, `categoryId`, `confidence` (toleransi 1e-4, float32 TFLite), dan `needsReview` |
| `test/ml_shipped_model_test.dart` | gate akurasi CORD 182 baris, gate review validasi, regresi set uji, dan latensi |
| `test/ml_item_classifier_test.dart` | orkestrasi katalog→model, paritas TFLite vs fixture, degradasi aset |
| `test/ml_feature_extractor_test.dart` | vektorisasi word + char_wb dan bobot blok dari kontrak `.bin` |
| `test/model_contract_test.dart` | parser `SRLR1`: dimensi, metadata, magic/versi/berkas terpotong |
| `test/ml_tflite_host_test.dart` | `LiteRtRunner.fromBuffer` memuat `.tflite` dan mengeluarkan 15 probabilitas |
| `test/ml_catalog_matcher_test.dart` | urutan exact → token-set → fuzzy dan tie-break |
| `test/ml_text_normalizer_test.dart` | 326 kasus paritas preprocessing |

Fixture **dibangkitkan, tidak ditulis tangan**: `ML/make_fixtures.py`
(`--only-preprocessing` untuk fixture preprocessing saja). Regenerasinya
deterministik — jalankan ulang lalu cek `git status`; tidak boleh ada diff.
Jalankan ulang setiap kali model dilatih ulang, kalau tidak uji paritas akan
gagal (dan itu memang tujuannya).

---

## 7. Notebook UTS (`uts/`) — historis

Empat notebook perbandingan algoritma (Naive Bayes, kNN, SVM, Random Forest)
mengimplementasikan pipeline tanpa `scikit-learn`. Kelas `TextPreprocessor` di
dalamnya adalah salinan aturan yang sama dengan `ML/preprocessing.py`, jadi
perbandingan antar model adil: satu-satunya yang berbeda adalah algoritmanya.

| Model | Akurasi uji (versi library) | Macro-F1 |
|---|---:|---:|
| k-Nearest Neighbors | 0,773 | 0,736 |
| Support Vector Machine | 0,747 | 0,705 |
| Multinomial Naive Bayes | 0,742 | 0,706 |
| Random Forest | 0,729 | 0,695 |

> Angka ini berasal dari `uts/hasil_perbandingan.csv` (protokol sebelum dedup
> verbatim) dan notebook-nya masih memakai model NB lama. Setelah dedup,
> selisihnya < 1 poin persentase dan urutan model tidak berubah. Perlakukan
> bagian ini sebagai catatan sejarah, bukan hasil pipeline sekarang. SVM RBF
> sudah masuk pipeline resmi sebagai varian `svm_rbf`; angkanya ada di §5
> (0.802 pada CORD), bukan angka 0.747 di tabel ini.

---

## 8. Keterbatasan & langkah berikutnya

1. **Data latih asli baru 4 dari 15 kelas.** CORD v2 (§9) menaikkan akurasi
   struk asli, tetapi isinya hanya Makanan, Minuman, Rumah Tangga, dan
   Perawatan Diri (data ujinya menyentuh 5 kelas). Kategori lain masih murni
   sintetis. Kumpulkan 30–50 struk fisik sendiri (minimarket, SPBU, apotek) →
   `struk_asli.csv` (`receipt_text,kategori`, ≥100 baris), lalu evaluasi dengan
   `--real-test`.
2. **Kategori `Lainnya` menampung 31,6% data uji.** Bila kategori seperti Rokok
   dan Tagihan perlu dibedakan di UI, tambahkan kategori aplikasi baru alih-alih
   memetakannya ke `Lainnya`.
3. **Macro-F1-9 lantai 0.40 tidak tercapai** (0.3931) karena 4 dari 9 kategori
   tidak muncul di CORD. Jangan menyembunyikan deviasi ini; lihat
   `hasil_gate_akhir.json`.
4. **Celah generalisasi gerbang review.** Validasi memberi akurasi diterima
   0.9411, CORD 0.9179. Lantai regresi 0.88 menjaga agar tidak memburuk, tetapi
   tidak menutup celahnya.
5. **Ambang review dan katalog perlu diukur ulang** setiap model dilatih ulang;
   nilai 0.37 hanya valid untuk artefak saat ini.
6. **Manfaat katalog belum terbukti.** Ia dipertahankan karena alasan domain dan
   keamanan presisi, bukan karena angka akurasi.

## 9. Struk Indonesia asli: CORD v2

Seluruh angka sintetis di §5 berasal dari nama produk katalog. Untuk mengukur
perilaku pada teks struk sungguhan, `import_cord.py` mengambil dataset publik
[CORD v2](https://github.com/clovaai/cord) (CC-BY-4.0): struk Indonesia beranotasi
dari NAVER CLOVA, di mana setiap baris `menu.nm` adalah nama item persis seperti
tercetak di struk, lengkap dengan singkatan kasir.

```bash
cd ML
.venv/bin/python import_cord.py     # unduh ke .cord_cache/ lalu tulis dua CSV
```

Split resmi CORD dipakai apa adanya, sehingga tidak ada kebocoran:

| File | Isi | Untuk |
|---|---|---|
| `real_struk_train.csv` | split `validation`, 218 baris / 206 item unik | `--real-train` |
| `real_struk_indonesia.csv` | split `test`, 208 baris / 198 item unik | `--real-test` |

43 baris uji dibuang karena teksnya persis sama dengan data latihan (kebijakan
verbatim dedup yang sama dengan `training.split_dataset`). Setelah itu tersisa
**182 item uji** yang benar-benar belum pernah dilihat.

### Pelabelan: aturan kata kunci + koreksi manusia

`kategori` diisi aturan kata kunci, lalu 8 baris yang keliru dikoreksi manual dan
disimpan di `cord_label_corrections.json` agar regenerasi deterministik. Pola
kesalahannya konsisten: kata rasa (`caramel`, `choco`, `hazelnut`) diperiksa
sebelum kata minuman, sehingga `S-Caramel Milk Tea` menjadi Makanan. Urutan aturan
sudah diperbaiki; koreksi manual menang atas aturan dan ditandai
`label_source=koreksi_manual`.

27 baris sisa (14 item ambigu + 13 promo/ukuran) ditandai `perlu_dicek=ya` dan
dibuang otomatis oleh `load_csv` karena `kategori`-nya kosong. **Label ini tetap
bukan anotasi penuh**: ia berasal dari aturan, jadi jangan mengutip angkanya
sebagai hasil yang diaudit manusia baris per baris.

### Hasil

Semua angka diukur oleh `gate_akhir.py` dan disimpan di `hasil_gate_akhir.json`
(lihat §5 untuk tabel lengkap dan perbedaan resep eval vs artefak kiriman).

| | Baseline NB | Artefak kiriman (model telanjang) | Artefak kiriman (dengan katalog) |
|---|---:|---:|---:|
| Akurasi CORD 9 kelas (n=182) | 0.7143 | **0.8022** | 0.7967 |
| Macro-F1-9 (5 kelas ada) | 0.518 | 0.7076 | 0.6907 |
| Cakupan review | 0.698 | 0.7363 | 0.7363 |
| Akurasi item diterima | 0.843 | **0.9179** | 0.9104 |

Sebelum data CORD ditambahkan, model benar-benar runtuh pada struk asli:
`BULGOGI RICE` → Elektronik, `BLACK PEPPER MEATBALL` → Kesehatan, `BLUS WANITA` →
Perawatan Diri. Penyebabnya masuk akal: model dilatih pada **nama produk katalog**
(Indomie, Aqua, Sunlight), sedangkan CORD berisi **menu restoran** dengan kosakata
dan singkatan kasir yang berbeda.

### Augmentasi noise pada data asli

`DEFAULT_REAL_NOISE_COPIES = 10`: setiap baris `--real-train` diperbanyak dengan
salinan ber-noise OCR. Tabel sweep yang memilih 10 masih tercatat di
`training.py`, tetapi angka sweep itu berasal dari resep sebelum rebuild, jadi
jangan dikutip sebagai hasil model sekarang. Augmentasi hanya dipakai saat
training, tidak pernah saat inferensi.

### Batasan yang harus disebut di laporan

CORD adalah struk restoran/kafe: 95% isinya Makanan dan Minuman, sehingga data
latih asli hanya mencakup **4 dari 15 kelas** (Makanan, Minuman, Rumah Tangga,
Perawatan Diri) dan data ujinya 5 kelas. Dataset ini membuktikan model bisa
belajar kosakata struk nyata, tetapi **tidak** bisa menggantikan data sintetis
untuk kategori seperti Elektronik, Transportasi, atau Tagihan. Untuk itu tetap
perlu 30–50 struk fisik sendiri (minimarket, SPBU, apotek) sesuai §8 poin 1.

Split `train` CORD (800 struk) belum dipakai; `import_cord.py --train-splits train`
sudah mendukungnya bila diinginkan, tetapi unduhannya ~1,8 GB.

---

## 10. Memuat model dari `.joblib` (dan menjalankannya di Flutter)

Ada dua artefak dengan isi yang sama:

| Berkas | Format | Dibaca oleh |
|---|---|---|
| `model_kategori_produk.joblib` | pipeline scikit-learn (pickle) | Python (`model_loader.py`, `evaluate_noise.py`) |
| `model_kategori_produk.json` | vocabulary + IDF + bobot NB | `TfidfNaiveBayesEngine` (Dart, on-device) |

`model_loader.load_model` menerima keduanya dan mengembalikan antarmuka yang
sama (`predict`, `predict_log_proba`, `margins`, `predict_with_review`), jadi
skrip evaluasi tidak perlu tahu asal artefaknya:

```python
from model_loader import load_model

model = load_model("model_kategori_produk.joblib")
model.predict(["INDOMIE GRG 85G", "AQUA BTL 600ML"])
```

### Kenapa Flutter tidak membaca `.joblib` langsung

`joblib` menyimpan objek Python sebagai pickle. Dart tidak punya parser pickle,
dan menulisnya sendiri rapuh karena formatnya bergantung pada versi
scikit-learn. Jembatannya adalah **satu kali konversi** di sisi Python:

```bash
.venv/bin/python export_from_joblib.py \
  --model model_kategori_produk.joblib \
  --output model_kategori_produk.json \
  --verify ../smart_receipt/assets/eval_dataset_dummy.json
```

Skrip itu memakai `training.export_model` (implementasi ekspor yang sama dengan
`train_real_model.py`), menulis kunci `source_format: "joblib"`, lalu memverifikasi
bahwa JSON hasil konversi memprediksi sama dengan joblib sumbernya. Pada
artefak saat ini hasilnya **300/300 prediksi identik** dengan joblib maupun
dengan JSON yang sudah dikirim ke aplikasi.

Kunci `source_format` hanya informatif. Mesin Dart mengeksposnya lewat
`TfidfNaiveBayesEngine.sourceFormat` dan tidak mengubah perhitungan apa pun;
`test/model_provenance_test.dart` menjaga sifat itu.

### Kompatibilitas versi

Joblib bergantung pada versi scikit-learn yang melatihnya. Artefak saat ini
dilatih dengan scikit-learn 1.9.1; memuatnya dengan versi lain memunculkan
`InconsistentVersionWarning` dan berpotensi mengubah hasil. `requirements.txt`
karena itu sebaiknya dipin saat artefak dibekukan. Uji
`test_model_loader.py` membandingkan prediksi joblib dengan JSON, sehingga
pergeseran akibat versi akan terlihat sebagai penurunan kecocokan.
