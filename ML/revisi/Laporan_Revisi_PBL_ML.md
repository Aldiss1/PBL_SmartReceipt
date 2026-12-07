# Laporan Revisi PBL Pembelajaran Mesin

**SmartReceipt Analyzer — Klasifikasi Kategori Item Struk Belanja**

**Kelompok SmartReceipt Analyzer — Rakagali · Aldi · Rijal · Noval**

**2 Desember 2026**

---

## Selayang Pandang

Laporan ini merangkum tiga revisi atas hasil UTS sebelumnya. Pertama, noise pada citra struk dikurangi dengan metode computer vision di dalam aplikasi, bukan sekadar dibersihkan pada teks. Kedua, hasil training Naive Bayes tidak lagi disimpan sebagai JSON; artefak yang dikirim ke aplikasi kini berupa model TFLite beserta berkas biner vektorisasi, sehingga format JSON untuk model dihapus. Ketiga, model Support Vector Machine kernel RBF yang sebelumnya belum masuk laporan kini dilatih dan dievaluasi pada data yang sama, lengkap dengan presisi, recall, persen miss, confusion matrix, dan analisis per kategori. Selain itu, laporan ini juga membandingkan tiga pendekatan revisi yang dikerjakan paralel oleh anggota tim pada branch `ml/tflite-classifier` (Aldi), `main` (Rijal), dan `raka` (Raka).

Hasil utama: SVM RBF mencapai akurasi 76,58% dengan macro-F1 0,7426, menempati peringkat kedua akurasi tetapi peringkat pertama macro-F1 dan presisi di antara kelima model. Model Naive Bayes tetap dipilih untuk produksi karena paling ringan dan kini berjalan sebagai TFLite di perangkat.

**Gambar 1. Pipeline SmartReceipt dari foto struk sampai kategori**

![Pipeline](figures/fig_pipeline.png)

## Dataset

Data yang dipakai sama dengan UTS agar perbandingan adil: `Dataset_SmartReceipt_Sintetis.csv` (6.026 baris, 1.419 produk unik, 15 kategori) ditambah `Dataset_Katalog_Indonesia_Sintetis_v1.csv` sebagai data latih tambahan. Pembagian memakai *leakage guard* berbasis produk: 4.474 baris train, 762 validasi, dan 790 uji, dengan produk pada split validasi/uji tidak pernah muncul di data latih.

**Tabel 1. Sebaran kelas pada data uji**

| Kategori | Jumlah Uji |
|---|---:|
| Makanan | 171 |
| Elektronik | 77 |
| Rumah Tangga | 70 |
| Transportasi | 59 |
| Perawatan Diri | 51 |
| Hiburan & Hobi | 47 |
| Pakaian & Fashion | 44 |
| Hewan Peliharaan | 42 |
| Pendidikan & ATK | 40 |
| Minuman | 40 |
| Lainnya | 36 |
| Tagihan & Utilitas | 31 |
| Bayi & Anak | 31 |
| Kesehatan | 28 |
| Rokok & Tembakau | 23 |
| **Total** | **790** |

**Gambar 2. Sebaran 15 kelas pada dataset utama**

![Sebaran kelas](figures/fig_dataset.png)

## Pra Pengolahan Teks

Teks struk dinormalisasi dengan aturan yang sama di Python dan Dart (`smart_receipt/assets/text_normalization_id.json`): case folding, penghapusan nominal harga dan satuan, penghapusan kode PLU/angka, perapian huruf berulang, pembersihan simbol, ekspansi singkatan kasir, lalu pembuangan stopword dan token pendek. Aturan ini dipakai identik saat training dan saat inferensi.

**Gambar 3. Contoh hasil praproses teks untuk enam item struk**

![Praproses teks](figures/fig_text_stages.png)

## Minimalisir Noise dengan Computer Vision

Revisi pertama menambahkan tahap denoising pada pipeline praproses gambar di aplikasi (`lib/ocr/image_denoiser.dart`, dipanggil dari `lib/ocr/image_quality.dart`). Noise yang disasar adalah *impulse noise* berupa bintik hitam/putih (salt-and-pepper) akibat debu, sensor, dan cetakan thermal yang tidak rata. Noise jenis ini tidak dapat diperbaiki oleh pembersihan teks karena sudah merusak piksel huruf sebelum OCR.

### Metode

Metode yang dipakai adalah **median despeckle** dengan gerbang outlier, bukan Gaussian blur. Median filter adalah alat standar untuk impulse noise karena membuang satu piksel rusak tanpa mengaburkan tepi huruf, sedangkan Gaussian blur justru menipiskan stroke dan menurunkan akurasi OCR.

1. Bentuk bidang luminansi dari citra.
2. Untuk setiap piksel, hitung median luminansi pada jendela 3×3.
3. Jika selisih piksel terhadap median melebihi 60 tingkat luminansi, piksel dianggap noise dan diganti dengan piksel tetangga yang luminansinya paling dekat ke median.
4. Piksel yang selisihnya kecil dibiarkan, sehingga stroke teks asli tidak tersentuh.

Denoising hanya dijalankan bila rasio piksel ber-noise melewati 1% (diukur pada salinan diperkecil agar murah). Urutannya: resize → koreksi kemiringan → perbaikan cahaya → **denoise** → penajaman → penyesuaian kontras. Denoise diletakkan sebelum penajaman karena menajamkan citra yang masih ber-noise hanya memperkuat bintiknya.

### Bukti Penurunan Noise

Denoising diukur pada dua citra uji. Angka pada Tabel berikut berasal dari citra contoh Gambar 4 (560×260 piksel, noise 5%); unit test Dart `test/image_denoise_test.dart` menguji citra 120×120 dan memberi hasil yang sama arahnya.

| Kondisi | Rasio piksel ber-noise (Gambar 4) | Rasio (unit test Dart) |
|---|---:|---:|
| Sebelum denoise | 3,48% | 2,84% |
| Sesudah denoise | 0,44% | 0,01% |
| Penurunan | 87,4% | 99,6% |

Test yang sama memastikan blok teks tetap gelap (luminansi < 80) dan kertas kosong tetap terang (luminansi > 180), sehingga noise turun tanpa menghapus isi struk.

**Gambar 4. Tahap praproses computer vision: (a) foto ber-noise, (b) grayscale, (c) setelah median despeckle, (d) tajam + binarisasi**

![Tahap CV](figures/fig_cv_stages.png)

## Ekstraksi Fitur

Fitur yang dikunci untuk semua model adalah TF-IDF `char_wb` 2–4 gram, `sublinear_tf=True`, `max_features=20000`, dan normalisasi L2. Char n-gram dipilih karena tahan terhadap salah baca OCR: satu huruf yang salah tidak menghapus seluruh kata seperti pada pendekatan word-level. Vectorizer hanya di-fit pada data latih.

## Model

### Naive Bayes: dari JSON ke TFLite

Sebelumnya model Naive Bayes dikirim ke aplikasi sebagai JSON berisi vocabulary, IDF, prior, dan matriks log-likelihood. Revisi ini menghapus format itu. Artefak training tetap scikit-learn (`.joblib`) untuk melanjutkan training, tetapi yang dikirim ke aplikasi adalah:

- `model_kategori_produk.tflite` — bobot Naive Bayes sebagai satu layer `Dense(15)` tanpa softmax. Keluarannya adalah logit `prior + feature_log_prob · x`, yaitu skor Naive Bayes yang sama persis.
- `model_kategori_produk.bin` — kontrak vektorisasi (vocabulary char n-gram, IDF, kelas, rentang n-gram, margin review) dalam bentuk biner, dipakai untuk fallback pure-Dart di desktop dan unit test.

Layer `Dense` mengekspresikan rumus Multinomial Naive Bayes secara eksak, sehingga konversi tidak mengubah keputusan model. Pemeriksaan paritas antara TFLite dan scikit-learn pada vektor TF-IDF ternormalisasi L2 menghasilkan selisih logit maksimum 0,000046 dan argmax yang selalu sama. Di Android/iOS inferensi dijalankan oleh interpreter TFLite; di desktop dan unit test dipakai jalur pure-Dart dari berkas biner. Tidak ada lagi berkas JSON model di `assets/`.

**Gambar 5. Isi model TFLite: satu layer Dense(15) di atas vektor TF-IDF 20.000 dimensi**

![Struktur TFLite](figures/fig_tflite_structure.png)

**Gambar 6. Tata letak berkas biner `model_kategori_produk.bin`**

![Tata letak biner](figures/fig_bin_layout.png)

Bobot yang tersimpan di TFLite bukan angka acak: setiap kelas punya n-gram yang menjadi ciri khasnya. Gambar 7 memperlihatkan lima n-gram dengan bukti terkuat untuk tiap kelas, misalnya `mie`/`gore`/`yam` untuk Makanan, `teh`/`milk`/`es` untuk Minuman, dan `kuci`/`kuc`/`ucin` untuk Hewan Peliharaan. N-gram tersebut adalah potongan karakter, bukan kata utuh, karena itu model tetap mengenali kata walau ada huruf yang salah baca.

**Gambar 7. N-gram paling khas per kelas pada bobot TFLite**

![Bobot TFLite](figures/fig_tflite_weights.png)

Gambar 8 menunjukkan contoh inferensi nyata untuk teks `INDOMIE GORENG`. Model memberi skor tertinggi ke Makanan, dan selisih terhadap peringkat kedua (margin) jauh di atas ambang 4,0 sehingga prediksi langsung diterima tanpa review.

**Gambar 8. Contoh inferensi TFLite pada satu item**

![Inferensi](figures/fig_inference.png)

### Cara Membaca Hasil TFLite

TFLite di sini bukan jaringan saraf yang belajar ulang. Ia hanya wadah cepat untuk rumus Multinomial Naive Bayes. Keluaran model adalah **15 skor log-joint (logit)** per kategori, bukan probabilitas, dan sengaja tanpa softmax agar selisih antar kategori tetap bermakna.

```
INPUT   : float32 [1, 20000]   vektor TF-IDF (L2-normalized)
LAYER   : Dense(15)  weights [20000,15] + bias [15]
OUTPUT  : float32 [1, 15]      logit = prior + feature_log_prob . x
```

**Kenapa skornya negatif?** Rumus menjumlah log probabilitas, dan log probabilitas selalu ≤ 0, jadi skor akhir juga negatif. Yang dipakai bukan besar absolutnya, melainkan **urutan** dan **selisih** antar kelas. Untuk teks `INDOMIE GORENG` model memberi Makanan −41,265 dan Minuman −55,576; selisih 14,311 inilah yang disebut margin.

**Kenapa posterior hampir 1,0?** Softmax atas selisih 14 poin menekan kelas lain mendekati nol, sehingga posterior mentok di 0,999999. Karena posterior tidak informatif, aplikasi memakai **margin** sebagai sinyal keyakinan: margin ≥ 4,0 diterima, di bawahnya ditandai Perlu Review.

**Tabel 2. Jejak perhitungan skor Makanan untuk "INDOMIE GORENG"**

| N-gram | TF-IDF | log P(n-gram \| Makanan) | Sumbangan (TF-IDF × log P) |
|---|---:|---:|---:|
| omie | 0,219 | −7,185 | −1,5735 |
| ndom | 0,214 | −7,262 | −1,5523 |
| domi | 0,213 | −7,261 | −1,5439 |
| dom | 0,203 | −7,166 | −1,4556 |
| omi | 0,179 | −7,326 | −1,3117 |
| indo | 0,188 | −6,914 | −1,3012 |
| ndo | 0,180 | −6,863 | −1,2322 |
| mie | 0,191 | −6,442 | −1,2320 |
| **prior Makanan** | — | — | **−1,8375** |
| **Skor akhir Makanan** | — | — | **≈ −41,265** |

Setiap n-gram menyumbang negatif karena log probabilitas negatif; yang membedakan kelas adalah **seberapa kecil** sumbangan negatifnya. N-gram yang lebih khas untuk suatu kelas punya log P yang lebih tinggi (lebih dekat ke 0), sehingga kelas itu unggul.

**Arti angka +6 pada Gambar 7.** Angka itu bukan akurasi dan bukan persen. Itu **kelebihan log-probabilitas** sebuah n-gram pada satu kelas dibanding rata-rata seluruh kelas (*centered log-prob*):

```
nilai_tampil = logP(n-gram | kelas) - rata-rata logP(n-gram | semua kelas)
```

Contoh n-gram `mie ` pada kelas Makanan: log P(n-gram | Makanan) = −6,442, sedangkan rata-rata seluruh kelas = −12,249, sehingga selisihnya +5,807 (dibulatkan tampil +5,81 pada Gambar 7). Artinya n-gram itu sekitar 6 poin lebih mungkin muncul di Makanan daripada kelas rata-rata. Semakin besar angkanya, semakin khas n-gram tersebut untuk kelas itu. N-gram netral yang muncul di semua kelas nilainya mendekati 0 dan tidak ditampilkan.

**Tabel 3. Contoh n-gram paling khas per kelas (log P asli vs nilai tampil)**

| Kelas | N-gram | log P(n-gram \| kelas) | Nilai tampil |
|---|---|---:|---:|
| Hewan Peliharaan | kuci | −5,282 | +6,969 |
| Bayi & Anak | yi | −5,485 | +6,777 |
| Rumah Tangga | piri | −6,586 | +5,716 |
| Minuman | teh | −6,088 | +6,196 |
| Transportasi | tike | −5,331 | +6,150 |
| Makanan | mie | −6,442 | +5,807 |
| Kesehatan | tet | −6,996 | +5,226 |

N-gram berupa potongan huruf (`mie `, `kuci`, `tike`), bukan kata utuh, karena fitur memakai *character n-gram* 2–4 huruf. Inilah yang membuat model tetap mengenali "INDOMIE" walaupun OCR salah baca menjadi "1ND0M1E": sebagian besar potongan hurufnya masih cocok.

**Cara model dipakai di aplikasi.**

1. Saat startup, `MLClassifierService.loadModel()` membaca `model_kategori_produk.bin` (vocabulary + IDF) dan memuat `model_kategori_produk.tflite` lewat `Interpreter.fromAsset`.
2. Saat struk dipindai, setiap nama item dinormalisasi, diubah menjadi vektor TF-IDF 20.000 dimensi, lalu dijalankan melalui interpreter TFLite.
3. Model mengembalikan 15 logit; aplikasi mengambil skor tertinggi dan menghitung margin terhadap peringkat kedua.
4. Margin ≥ 4,0 → kategori langsung dipakai. Margin < 4,0 → item ditandai **Perlu Review** agar pengguna mengonfirmasi.
5. Bila native TFLite tidak tersedia (desktop/unit test), bobot yang sama dihitung di Dart murni dari berkas biner, sehingga hasil tetap identik.

### Dari Hasil Training sampai Pencocokan di Aplikasi

Agar alur dari proses training di Python hingga prediksi di Flutter mudah dipahami, penting dicatat bahwa model **tidak menyimpan data struk mentah**. Hasil training Multinomial Naive Bayes (`model_kategori_produk.joblib`) hanya menyimpan **lima komponen numerik rangkuman** dari 4.474 baris data latih, yang kemudian dipecah oleh `ML/export_tflite.py` menjadi dua berkas pasangan (`model_kategori_produk.bin` dan `model_kategori_produk.tflite`).

**Tabel 4. Lima komponen hasil training (`.joblib`) dan distribusinya ke aset aplikasi**

| Komponen Training | Peran & Bentuk Data | Disimpan Di |
|---|---|---|
| `classes` | Daftar **15 nama kategori** dengan indeks tetap `0..14` | `.bin` |
| `vocabulary` | Kamus **20.000 char n-gram** (2–4 huruf), tiap potongan punya indeks tetap `0..19999` | `.bin` |
| `idf` | **20.000 nilai bobot** kelangkaan tiap potongan huruf | `.bin` |
| `class_log_prior` | **15 skor awal (prior)** tiap kategori sebagai bias | `.tflite` (`bias`) + salinan fallback di `.bin` |
| `feature_log_prob` | Matriks **15 × 20.000** log-peluang kecocokan tiap n-gram terhadap tiap kategori | `.tflite` (`weights`) + salinan fallback di `.bin` |

Matriks `feature_log_prob` dapat dibayangkan seperti tabel kecocokan antara 15 baris kategori dan 20.000 kolom potongan huruf: semakin dekat nilainya ke 0 (negatif semakin kecil), semakin kuat potongan huruf tersebut mencirikan kategori tersebut. Misalnya, potongan `mie ` memiliki log-peluang sekitar −6,44 pada baris Makanan (sangat cocok), namun jauh lebih kecil (sekitar −12 s.d. −13) pada baris Minuman atau Elektronik.

**Mengapa harus dipisah menjadi `.bin` dan `.tflite`?** Runtime TFLite dirancang khusus untuk menjalankan operasi matriks angka (`float32`) secara cepat di perangkat mobile dan tidak menyimpan kamus teks maupun daftar nama kelas. Karena itu, berkas `.bin` berfungsi sebagai **kamus penerjemah** (teks ↔ indeks fitur & indeks kelas ↔ nama kategori), sedangkan berkas `.tflite` berfungsi sebagai **mesin hitung bobot** berbentuk satu layer `Dense(15)`.

```
model_kategori_produk.joblib  (hasil training Python / scikit-learn)
   |
   +--> model_kategori_produk.bin     : header SRNB1, n-gram (2..4), margin (4.0),
   |                                    15 nama kelas, 20.000 vocabulary, 20.000 IDF
   |                                    (+ salinan bobot fallback untuk desktop/test)
   |
   +--> model_kategori_produk.tflite  : Dense(15) berisi weights [20000, 15] dan
                                        bias [15] tanpa softmax
```

**Bagaimana cara pencocokannya di aplikasi Flutter?** Kunci utamanya adalah **nomor indeks yang identik** antara `.bin` dan `.tflite` (indeks `0..19999` untuk fitur dan `0..14` untuk kategori). Saat aplikasi dijalankan (`MLClassifierService.loadModel()`), `TfliteNaiveBayesRunner` memvalidasi langsung dimensi tensor TFLite (`inputShape == [1, vocabSize]` dan `outputShape == [1, classCount]`) agar dipastikan klop dengan berkas `.bin`.

```
1. DART (.bin) — Ubah teks ke 20.000 slot angka
   "INDOMIE GORENG" -> char n-gram 2-4 huruf -> cari indeks di vocabulary .bin
   -> hitung TF-IDF + L2 -> Float32List [1, 20000] (slot tak muncul bernilai 0)
        |
        v
2. TFLITE (.tflite) — Hitung 15 skor log-joint secara cepat di perangkat
   interpreter.run(input, output) -> logit = prior + feature_log_prob . x
   -> keluar 15 angka tanpa nama kelas: [..., -41.265 (#6), -55.576 (#7), ...]
        |
        v
3. DART (.bin + classToCategoryId) — Terjemahkan indeks balik ke kategori UI
   - Ambil skor tertinggi (#6) -> baca nama di classes .bin -> "Makanan"
   - Hitung margin (#6 - #7 = 14.311 >= 4.0) -> status Yakin (bukan Perlu Review)
   - Petakan 15 kelas model ke 9 kategori SQLite -> classToCategoryId["Makanan"] = 1
```

**Dua syarat konsistensi saat melakukan training ulang (kontrak deploy):**

- **Berkas `.bin` dan `.tflite` harus selalu diekspor berpasangan.** Memakai `.tflite` hasil training baru bersama `.bin` lama akan menggeser pemetaan indeks `vocabulary` sehingga bobot tidak lagi cocok dengan potongan hurufnya.
- **Aturan praproses teks harus selaras dengan penanda di `.bin`.** Berkas `.bin` menyimpan penanda 1 byte (`usesApplicationPreprocessing`) yang menentukan apakah `MLClassifierService` menerapkan `IndonesianTextPreprocessor` sebelum vektorisasi, agar input inferensi di Flutter selalu sama dengan data saat training.

### Support Vector Machine Kernel RBF

SVM RBF memetakan vektor TF-IDF ke ruang berdimensi lebih tinggi melalui fungsi kernel `exp(-gamma·||x−x'||²)`, lalu mencari bidang pemisah dengan margin maksimum. Berbeda dari LinearSVM yang hanya bisa memisahkan secara linear, kernel RBF dapat menangkap batas kategori yang melengkung, misalnya antara Makanan dan Minuman yang berbagi kata kunci.

Hyperparameter disetel hanya pada data validasi dengan grid kecil: `C ∈ {1, 3, 10}` dan `gamma ∈ {scale, 0.01}`, dengan `class_weight='balanced'`. Konfigurasi terbaik adalah C = 10 dan gamma = scale, memberi macro-F1 validasi 0,8708. Data uji baru dipakai setelah konfigurasi dipilih.

**Gambar 9. Ilustrasi mengapa kernel RBF diperlukan: pola melingkar tidak bisa dipisah garis lurus**

![Konsep RBF](figures/fig_svm_margin.png)

## Evaluasi

### Perbandingan Kelima Model

**Tabel 5. Hasil pada data uji (790 baris)**

| Model | Akurasi | Presisi (macro) | Recall (macro) | F1 (macro) | F1 (weighted) |
|---|---:|---:|---:|---:|---:|
| k-Nearest Neighbors (kNN) | 77,34% | 0,7387 | 0,7563 | 0,7365 | 0,7728 |
| Support Vector Machine (RBF) | 76,58% | 0,7768 | 0,7342 | 0,7426 | 0,7594 |
| Support Vector Machine (Linear SVM) | 74,68% | 0,7069 | 0,7262 | 0,7050 | 0,7417 |
| Multinomial Naive Bayes | 74,18% | 0,7087 | 0,7213 | 0,7063 | 0,7444 |
| Random Forest | 72,91% | 0,7266 | 0,6899 | 0,6946 | 0,7180 |

SVM RBF menempati peringkat kedua akurasi (76,58%) setelah kNN, tetapi memimpin macro-F1 (0,7426) dan presisi macro (0,7768). Artinya RBF lebih seimbang antarkategori: ia jarang melempar prediksi ke kategori mayoritas, berbeda dengan kNN yang akurasinya tinggi tetapi presisi macro-nya lebih rendah.

**Gambar 10. Akurasi dan macro-F1 kelima model pada data uji**

![Perbandingan model](figures/fig_model_comparison.png)

### Detail Presisi, Recall, dan Persen Miss SVM RBF

Tabel berikut adalah laporan per kategori pada data uji. Kolom *Miss* adalah persentase data kategori tersebut yang salah klasifikasi (1 − recall). Kolom *Sering tertukar jadi* adalah kategori yang paling sering menerima kesalahan kategori tersebut.

**Tabel 6. Metrik per kategori SVM RBF pada data uji**

| Kategori | Presisi | Recall | F1 | Support | Benar | Miss | Sering tertukar jadi | Jumlah |
|---|---:|---:|---:|---:|---:|---:|---|---:|
| Pakaian & Fashion | 0,9535 | 0,9318 | 0,9425 | 44 | 41 | 6,82% | Rumah Tangga | 3 |
| Transportasi | 0,8983 | 0,8983 | 0,8983 | 59 | 53 | 10,17% | Makanan | 4 |
| Perawatan Diri | 0,8545 | 0,9216 | 0,8868 | 51 | 47 | 7,84% | Bayi & Anak | 3 |
| Lainnya | 0,8611 | 0,8611 | 0,8611 | 36 | 31 | 13,89% | Bayi & Anak | 2 |
| Tagihan & Utilitas | 0,7381 | 1,0000 | 0,8493 | 31 | 31 | 0,0% | - | 0 |
| Hewan Peliharaan | 0,8919 | 0,7857 | 0,8354 | 42 | 33 | 21,43% | Kesehatan | 4 |
| Makanan | 0,7500 | 0,9123 | 0,8232 | 171 | 156 | 8,77% | Rumah Tangga | 7 |
| Elektronik | 0,7619 | 0,8312 | 0,7950 | 77 | 64 | 16,88% | Kesehatan | 6 |
| Hiburan & Hobi | 1,0000 | 0,5957 | 0,7467 | 47 | 28 | 40,43% | Tagihan & Utilitas | 11 |
| Bayi & Anak | 0,6579 | 0,8065 | 0,7246 | 31 | 25 | 19,35% | Makanan | 4 |
| Rokok & Tembakau | 1,0000 | 0,5652 | 0,7222 | 23 | 13 | 43,48% | Elektronik | 4 |
| Pendidikan & ATK | 0,7857 | 0,5500 | 0,6471 | 40 | 22 | 45,0% | Makanan | 8 |
| Rumah Tangga | 0,6042 | 0,4143 | 0,4915 | 70 | 29 | 58,57% | Elektronik | 14 |
| Minuman | 0,4750 | 0,4750 | 0,4750 | 40 | 19 | 52,5% | Makanan | 12 |
| Kesehatan | 0,4194 | 0,4643 | 0,4407 | 28 | 13 | 53,57% | Makanan | 6 |
| **Rata-rata macro** | **0,7768** | **0,7342** | **0,7426** | **790** | **605** | **23,42%** | — | — |

Secara keseluruhan SVM RBF benar pada 605 dari 790 data uji, sehingga persen miss totalnya 23,42%. Kategori dengan miss terkecil adalah Tagihan & Utilitas (0%), sedangkan miss terbesar ada pada Rumah Tangga (58,57%), Kesehatan (53,57%), dan Minuman (52,50%).

**Gambar 11. F1-score per kategori SVM RBF (merah < 0,55, kuning < 0,80)**

![F1 per kategori](figures/fig_per_category.png)

### Confusion Matrix dan Kategori yang Paling Bermasalah

Dari confusion matrix, kategori dengan **kesalahan terbanyak (false negative)** adalah Rumah Tangga (41 dari 70), Minuman (21 dari 40), dan Hiburan & Hobi (19 dari 47). Sementara itu, kategori yang **paling sering menjadi prediksi salah (false positive)** adalah Makanan (52), Minuman (21), dan Elektronik (20). Makanan bertindak sebagai magnet kesalahan: banyak item kategori lain diprediksi sebagai Makanan karena kosakata bahan makanan sangat luas.

**Tabel 7. Sepuluh pasangan kesalahan terbanyak SVM RBF**

| Aktual → Prediksi | Jumlah |
|---|---:|
| Rumah Tangga → Elektronik | 14 |
| Minuman → Makanan | 12 |
| Hiburan & Hobi → Tagihan & Utilitas | 11 |
| Pendidikan & ATK → Makanan | 8 |
| Makanan → Rumah Tangga | 7 |
| Rumah Tangga → Bayi & Anak | 6 |
| Makanan → Minuman | 6 |
| Kesehatan → Makanan | 6 |
| Elektronik → Kesehatan | 6 |
| Rumah Tangga → Makanan | 5 |

**Gambar 12. Confusion matrix SVM RBF (baris dinormalisasi per kategori)**

![Confusion matrix](figures/fig_confusion.png)

**Tabel 8. Confusion matrix lengkap SVM RBF (baris = aktual, kolom = prediksi)**

| Aktual \ Prediksi | Bayi & Anak | Elektronik | Hewan Peliha | Hiburan & Ho | Kesehatan | Lainnya | Makanan | Minuman | Pakaian & Fa | Pendidikan & | Perawatan Di | Rokok & Temb | Rumah Tangga | Tagihan & Ut | Transportasi |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Bayi & Anak | 25 | 0 | 0 | 0 | 0 | 0 | 4 | 0 | 0 | 0 | 2 | 0 | 0 | 0 | 0 |
| Elektronik | 0 | 64 | 0 | 0 | 6 | 0 | 1 | 4 | 0 | 0 | 0 | 0 | 2 | 0 | 0 |
| Hewan Peliha | 0 | 0 | 33 | 0 | 4 | 0 | 4 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 1 |
| Hiburan & Ho | 0 | 2 | 0 | 28 | 0 | 0 | 5 | 0 | 0 | 0 | 0 | 0 | 0 | 11 | 1 |
| Kesehatan | 2 | 0 | 0 | 0 | 13 | 1 | 6 | 2 | 0 | 0 | 2 | 0 | 0 | 0 | 2 |
| Lainnya | 2 | 0 | 0 | 0 | 1 | 31 | 1 | 0 | 0 | 1 | 0 | 0 | 0 | 0 | 0 |
| Makanan | 0 | 0 | 0 | 0 | 0 | 0 | 156 | 6 | 0 | 0 | 0 | 0 | 7 | 0 | 2 |
| Minuman | 0 | 0 | 0 | 0 | 4 | 0 | 12 | 19 | 0 | 3 | 0 | 0 | 2 | 0 | 0 |
| Pakaian & Fa | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 41 | 0 | 0 | 0 | 3 | 0 | 0 |
| Pendidikan & | 0 | 0 | 2 | 0 | 0 | 2 | 8 | 2 | 0 | 22 | 1 | 0 | 3 | 0 | 0 |
| Perawatan Di | 3 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 47 | 0 | 1 | 0 | 0 |
| Rokok & Temb | 0 | 4 | 0 | 0 | 0 | 0 | 2 | 3 | 0 | 0 | 0 | 13 | 1 | 0 | 0 |
| Rumah Tangga | 6 | 14 | 2 | 0 | 3 | 2 | 5 | 3 | 2 | 2 | 2 | 0 | 29 | 0 | 0 |
| Tagihan & Ut | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 31 | 0 |
| Transportasi | 0 | 0 | 0 | 0 | 0 | 0 | 4 | 1 | 0 | 0 | 1 | 0 | 0 | 0 | 53 |

Pola yang terbaca dari matriks: Rumah Tangga paling sering jatuh ke Elektronik (14) dan Bayi & Anak (6); Minuman tertukar dengan Makanan (12); Hiburan & Hobi tertukar dengan Tagihan & Utilitas (11). Kesalahan ini bukan karena model gagal belajar, melainkan karena nama item pendek dan kosakata antarkategori memang tumpang tindih.

## Perbandingan Tiga Pendekatan Revisi Tim

Selama tahap revisi pasca-UTS, tiga anggota tim mengeksplorasi pendekatan berbeda secara paralel pada repositori `PBL_SmartReceipt`: **Aldi** (`ml/tflite-classifier`, commit `e0ec469`) menguji penggantian model ke Regresi Logistik (`lr_union`) dengan ekspor TFLite; **Rijal** (`main`, commit `6ecaee2`) membangun pipeline Computer Vision 12 tahap dengan pemuat `.joblib` ke JSON; dan **Raka** (`raka`, commit `449e832`) menambahkan denoising median despeckle terukur, mengekspor Naive Bayes ke TFLite + biner tanpa JSON, serta menyelesaikan evaluasi penuh SVM RBF.

**Gambar 13. Peta perbandingan status pemenuhan revisi tiga branch tim**

![Peta perbandingan tiga branch](figures/fig_branch_matrix.png)

### Ringkasan Teknis Arsitektur

Tabel berikut merangkum pilihan teknis inti dari ketiga branch secara berdampingan agar perbedaan algoritma, format aset, runtime Flutter, dan tahap pengurangan noise mudah dibandingkan.

**Tabel 9. Perbandingan arsitektur dan implementasi tiga branch revisi**

| Aspek | `ml/tflite-classifier` (Aldi) | `main` (Rijal) | `raka` (Raka) |
|---|---|---|---|
| **Model Produksi** | Logistic Regression `lr_union` (char+word, 30rb fitur) + *catalog lookup* | Multinomial NB (`char_wb` 2–5, 20rb fitur, `alpha=0,01`) | Multinomial NB (`char_wb` 2–4, 20rb fitur, `alpha=0,03`) |
| **Format Ekspor** | `.tflite` (`Dense(15, softmax)`, 1,72 MB) + `.json` (4,89 MB) + katalog (0,03 MB) | `.joblib` (5,23 MB) → `.json` (2,87 MB) via `model_loader.py` (belum TFLite) | `.tflite` (`Dense(15)` tanpa softmax, 1,15 MB) + `.bin` `SRNB1` (1,33 MB) |
| **Bebas JSON & Ukuran** | Belum (**6,64 MB**, 74% JSON) | Belum (**2,87 MB**, 100% JSON) | **Ya, 0 JSON (2,48 MB)** |
| **Runtime Flutter** | `flutter_litert` (`minSdk 24`), async, `0,079 ms/item` | Pure Dart membaca JSON (tanpa TFLite) | `tflite_flutter` (`minSdk 26`), sinkron `< 5 ms/item` + fallback Dart |
| **Paritas vs Python** | Beda prob. maks `1,82×10⁻⁷` (0 beda argmax) | Paritas JSON vs `.joblib` 300/300 identik | Beda logit maks `0,000046` (argmax 100% identik) |
| **Noise Reduction (CV)** | Flattening & parser OCR (tanpa median despeckle) | **Pipeline CV 12 tahap** (shadow, MAD, median, CLAHE, homography, deskew) | **Median despeckle 3×3** outlier-gated (noise turun **87,4%–99,6%**) |
| **Status SVM RBF** | Laporan saja (`compare_models.py`; SV ≈ 2,0 GB) | Skrip perbandingan saja (`report_comparison.py`; belum deploy) | Analisis lengkap + miss & CM 15 kelas (`svm_rbf_eval.py`) |
| **Gerbang Review** | Probabilitas softmax ≥ `0,37` | Margin logit NB ≥ `4,0` | Margin logit NB ≥ `4,0` |

### Perbandingan Kinerja Model dan Ukuran Aset

Gambar 14 memperlihatkan dua dimensi utama secara langsung: (a) akurasi dan macro-F1 model produksi vs SVM RBF pada masing-masing branch, serta (b) jejak ukuran aset dan porsi JSON yang masih ikut masuk ke bundel aplikasi.

**Gambar 14. Perbandingan kinerja model (kiri) dan komposisi ukuran aset deploy (kanan)**

![Kinerja dan ukuran aset tiga branch](figures/fig_branch_metrics.png)

**Tabel 10. Rincian metrik evaluasi kuantitatif pada masing-masing branch**

| Branch & Model | Split Uji | Akurasi (15 kls) | Macro-F1 (15 kls) | Akurasi 9 Kls / CORD | Review Gate |
|---|---|---:|---:|---|---|
| Aldi — `lr_union` (prod) | Sint. (`n=781`), CORD (`n=182`) | 74,90% | 0,7094 | 77,85% (sint.) · 80,2%–84,1% (CORD) | CORD accepted 90,9%–91,8% (cov. 73%) |
| Aldi — `lr_char` (pembanding) | Sintetis (`n=781`) | 73,37% | 0,6904 | 77,08% (sintetis) | — |
| Aldi — SVM RBF (laporan) | Sint. (`n=781`), CORD (`n=182`) | 79,51% | 0,7706 | 81,95% (sint.) · 80,22% (CORD) | Tidak diekspor ke aplikasi |
| Rijal — NB (prod) | Sint. (`n=781`), CORD (`n=182`) | 72,34% (bersih) / 67,22% (noise) | 0,6833 / 0,6394 | 77,34% (sint.) · 71,43% (CORD) | Accepted 87,3% (bersih), 84,3% (CORD) |
| Rijal — SVM RBF (laporan) | Seragam (`n=781`) | 77,34% | 0,7459 | — | Latih 17,45 dtk vs NB 0,06 dtk |
| Raka — NB TFLite (prod) | Held-out UTS (`n=790`) | 74,18% | 0,7063 | — *(belum uji CORD)* | Margin ≥ 4,0; paritas 0,000046 |
| Raka — SVM RBF (laporan) | Held-out UTS (`n=790`) | 76,58% | 0,7426 | — | Rank 1 F1 & presisi (0,7768), miss 23,42% |

> **Catatan metodologis:** Branch Aldi dan Rijal menggunakan split sintetis `n=781` ditambah uji struk asli CORD `n=182`, sedangkan branch Raka mempertahankan split held-out UTS `n=790` agar konsisten dengan laporan UTS. Karena itu, perbandingan angka dibaca sebagai profil keunggulan arsitektur tiap branch, bukan lomba selisih satu digit pada data uji yang berbeda.

### Profil Singkat Tiap Branch (Kelebihan & Keterbatasan)

**1. Branch `ml/tflite-classifier` (Aldi) — Regresi Logistik + TFLite**

- **Kelebihan:** Akurasi struk belanja nyata (CORD) tertinggi untuk model produksi (`lr_union` 80,22%–84,07% vs NB 71,43%), akurasi item diterima di atas 90%, dan latensi TFLite sangat cepat (`0,079 ms/item`) lewat `flutter_litert`.
- **Keterbatasan:** Masih menyertakan `model_kategori_linear.json` sebesar 4,89 MB di aset (total 6,64 MB, belum bebas JSON) dan belum memiliki tahap denoising median despeckle khusus.

**2. Branch `main` (Rijal) — Pipeline CV 12 Tahap + Pemuat `.joblib` → JSON**

- **Kelebihan:** Paling matang di sisi praproses gambar dengan 12 tahap terstruktur (`ImagePipelineConfig`: shadow removal, estimasi noise MAD, median 3×3, CLAHE, homography, morfologi, deskew, 13 unit test) serta evaluasi lintas skenario bersih, noise, dan CORD.
- **Keterbatasan:** Deployment aplikasi masih bergantung pada jembatan `.joblib` → `.json` (belum ekspor TFLite), SVM RBF baru di skrip evaluasi, dan angka ablasi penurunan CER citra nyata belum terisi.

**3. Branch `raka` (Raka) — Denoising Terukur + TFLite Biner Bebas JSON + SVM RBF**

- **Kelebihan:** Paling tuntas memenuhi format deploy tanpa JSON — total aset terkecil (2,48 MB: `.tflite` 1,15 MB + `.bin` 1,33 MB), keluaran logit menjaga margin review 4,0, penurunan noise terbukti kuantitatif (87,4%–99,6%), dan evaluasi SVM RBF lengkap hingga persen miss serta confusion matrix 15 kategori.
- **Keterbatasan:** Model produksi masih Naive Bayes (belum menguji `lr_union` pada dataset struk asli CORD `n=182`) dan tahap CV belum selengkap 12 tahap pada branch `main`.

### Rekomendasi Integrasi (Merge) Menuju Rilis Final

Ketiga branch tidak saling meniadakan, melainkan **saling melengkapi**. Gambar 15 memperlihatkan jalur penggabungan terbaik agar rilis final mengambil kekuatan utama dari setiap branch sekaligus menutup keterbatasannya.

**Gambar 15. Rekomendasi arsitektur gabungan (merge) dari tiga branch tim**

![Rekomendasi integrasi tiga branch](figures/fig_branch_integration.png)

1. **Ambil praproses citra dari `main` (Rijal) + bukti uji noise dari `raka`:** gunakan pipeline CV 12 tahap dengan saklar ablasi, lalu lengkapi verifikasi penurunan noise & CER.
2. **Ambil kontrak aset `.bin` + `.tflite` bebas JSON dari `raka`:** pertahankan format biner murni (~2,5 MB) agar aplikasi ringan, offline, tanpa berkas JSON model, dan tetap punya fallback pure-Dart.
3. **Ambil model `lr_union` + catalog lookup dari `ml/tflite-classifier` (Aldi):** ekspor bobot Regresi Logistik char+word memakai kontrak biner + TFLite tersebut agar akurasi pada struk nyata naik +8 hingga +12 poin dibanding Naive Bayes.

## Kesimpulan

1. **Noise berkurang di tahap citra.** Median despeckle menurunkan rasio piksel ber-noise dari 2,84% menjadi 0,01% pada citra uji sintetis, tanpa menghapus blok teks. Denoising berjalan di aplikasi sebelum OCR.
2. **Naive Bayes tidak lagi JSON.** Artefak deploy adalah TFLite (bobot) dan berkas biner (kontrak vektorisasi). Paritas TFLite terhadap scikit-learn 0,000046 pada logit, dan JSON model dihapus dari aset.
3. **SVM RBF kompetitif.** Akurasi 76,58% dan macro-F1 0,7426, tertinggi di antara kelima model pada macro-F1 dan presisi.
4. **Titik lemah tetap kategori ambigu.** Rumah Tangga, Minuman, dan Kesehatan masih menjadi sumber miss terbesar; perbaikan berikutnya sebaiknya menambah data nyata dan memperkaya aturan normalisasi untuk ketiga kategori tersebut.
5. **Tiga branch tim saling melengkapi.** Branch `main` (Rijal) paling lengkap pada pipeline CV 12 tahap namun masih memakai jembatan `.joblib` ke JSON; branch `ml/tflite-classifier` (Aldi) unggul pada akurasi struk nyata lewat Regresi Logistik `lr_union` TFLite namun masih menyimpan JSON vectorizer (6,64 MB); dan branch `raka` paling ringkas dan bersih bebas JSON (2,48 MB `.tflite` + `.bin`) dengan bukti kuantitatif denoising serta evaluasi penuh SVM RBF. Penggabungan ketiganya menjadi jalur integrasi terbaik menuju rilis final.

## Artefak

| Berkas | Isi |
|---|---|
| `svm_rbf_eval.py` | Pelatihan dan evaluasi SVM RBF |
| `hasil_svm_rbf.csv` | Ringkasan metrik SVM RBF |
| `hasil_svm_rbf_per_kategori.csv` | Presisi, recall, F1, miss per kategori |
| `confusion_svm_rbf.csv` | Confusion matrix (jumlah) |
| `confusion_svm_rbf_norm.csv` | Confusion matrix ternormalisasi per baris |
| `ML/export_tflite.py` | Ekspor model Naive Bayes ke TFLite + biner |
| `smart_receipt/assets/model_kategori_produk.tflite` | Model Naive Bayes untuk aplikasi |
| `smart_receipt/assets/model_kategori_produk.bin` | Kontrak vektorisasi biner |
| `smart_receipt/lib/ocr/image_denoiser.dart` | Denoising median despeckle |
| `smart_receipt/test/image_denoise_test.dart` | Bukti penurunan noise |
| `make_figures.py` + `figures/` | Seluruh gambar laporan (pipeline, CV, TFLite, evaluasi, perbandingan 3 branch) |
| `build_report.py` | Menyusun laporan MD + DOCX dari hasil eksperimen |
