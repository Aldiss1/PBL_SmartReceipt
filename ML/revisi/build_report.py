"""Susun laporan revisi (Markdown + DOCX) dari hasil eksperimen yang nyata.

Jalankan dari folder ini setelah ``svm_rbf_eval.py`` dan ``export_tflite.py``:

    python build_report.py
"""

from __future__ import annotations

from pathlib import Path

import pandas as pd

HERE = Path(__file__).resolve().parent
MD_PATH = HERE / "Laporan_Revisi_PBL_ML.md"
DOCX_PATH = HERE / "Laporan_Revisi_PBL_ML.docx"


def pct(value: float) -> str:
    return f"{value * 100:.2f}%".replace(".", ",")


def num(value: float) -> str:
    return f"{value:.4f}".replace(".", ",")


def short(label: str) -> str:
    return label if len(label) <= 12 else label[:12]


def build_markdown() -> str:
    comparison = pd.read_csv(HERE.parent / "uts" / "hasil_perbandingan.csv")
    comparison = comparison.sort_values("Akurasi", ascending=False)
    per_cat = pd.read_csv(HERE / "hasil_svm_rbf_per_kategori.csv")
    cm = pd.read_csv(HERE / "confusion_svm_rbf.csv", index_col=0)
    cm.index = [i.replace("Aktual: ", "") for i in cm.index]
    cm.columns = [c.replace("Prediksi: ", "") for c in cm.columns]

    rbf = comparison[comparison["Model"] == "Support Vector Machine (RBF)"].iloc[0]
    rbf_detail = pd.read_csv(HERE / "hasil_svm_rbf.csv").iloc[0]
    total = int(cm.values.sum())
    correct = int(sum(cm.loc[label, label] for label in cm.index))
    errors = total - correct
    miss_rate = errors / total

    lines: list[str] = []
    add = lines.append

    add("# Laporan Revisi PBL Pembelajaran Mesin")
    add("")
    add("**SmartReceipt Analyzer — Klasifikasi Kategori Item Struk Belanja**")
    add("")
    add("**Kelompok SmartReceipt Analyzer — Rakagali · Aldi · Rijal · Noval**")
    add("")
    add("**2 Desember 2026**")
    add("")
    add("---")
    add("")

    add("## Selayang Pandang")
    add("")
    add(
        "Laporan ini merangkum tiga revisi atas hasil UTS sebelumnya. Pertama, noise pada citra "
        "struk dikurangi dengan metode computer vision di dalam aplikasi, bukan sekadar "
        "dibersihkan pada teks. Kedua, hasil training Naive Bayes tidak lagi disimpan sebagai "
        "JSON; artefak yang dikirim ke aplikasi kini berupa model TFLite beserta berkas biner "
        "vektorisasi, sehingga format JSON untuk model dihapus. Ketiga, model Support Vector "
        "Machine kernel RBF yang sebelumnya belum masuk laporan kini dilatih dan dievaluasi pada "
        "data yang sama, lengkap dengan presisi, recall, persen miss, confusion matrix, dan "
        "analisis per kategori. Selain itu, laporan ini juga membandingkan tiga pendekatan revisi "
        "yang dikerjakan paralel oleh anggota tim pada branch `ml/tflite-classifier` (Aldi), "
        "`main` (Rijal), dan `raka` (Raka)."
    )
    add("")
    add(
        f"Hasil utama: SVM RBF mencapai akurasi {pct(rbf['Akurasi'])} dengan macro-F1 "
        f"{num(rbf['F1-Score (macro)'])}, menempati peringkat kedua akurasi tetapi peringkat "
        f"pertama macro-F1 dan presisi di antara kelima model. Model Naive Bayes tetap dipilih "
        f"untuk produksi karena paling ringan dan kini berjalan sebagai TFLite di perangkat."
    )
    add("")
    add("**Gambar 1. Pipeline SmartReceipt dari foto struk sampai kategori**")
    add("")
    add("![Pipeline](figures/fig_pipeline.png)")
    add("")

    add("## Dataset")
    add("")
    add(
        "Data yang dipakai sama dengan UTS agar perbandingan adil: `Dataset_SmartReceipt_Sintetis.csv` "
        "(6.026 baris, 1.419 produk unik, 15 kategori) ditambah `Dataset_Katalog_Indonesia_Sintetis_v1.csv` "
        "sebagai data latih tambahan. Pembagian memakai *leakage guard* berbasis produk: 4.474 baris "
        "train, 762 validasi, dan 790 uji, dengan produk pada split validasi/uji tidak pernah muncul "
        "di data latih."
    )
    add("")
    add("**Tabel 1. Sebaran kelas pada data uji**")
    add("")
    add("| Kategori | Jumlah Uji |")
    add("|---|---:|")
    for _, row in per_cat.sort_values("Support", ascending=False).iterrows():
        add(f"| {row['Kategori']} | {int(row['Support'])} |")
    add(f"| **Total** | **{total}** |")
    add("")
    add("**Gambar 2. Sebaran 15 kelas pada dataset utama**")
    add("")
    add("![Sebaran kelas](figures/fig_dataset.png)")
    add("")

    add("## Pra Pengolahan Teks")
    add("")
    add(
        "Teks struk dinormalisasi dengan aturan yang sama di Python dan Dart "
        "(`smart_receipt/assets/text_normalization_id.json`): case folding, penghapusan nominal "
        "harga dan satuan, penghapusan kode PLU/angka, perapian huruf berulang, pembersihan simbol, "
        "ekspansi singkatan kasir, lalu pembuangan stopword dan token pendek. Aturan ini dipakai "
        "identik saat training dan saat inferensi."
    )
    add("")
    add("**Gambar 3. Contoh hasil praproses teks untuk enam item struk**")
    add("")
    add("![Praproses teks](figures/fig_text_stages.png)")
    add("")

    add("## Minimalisir Noise dengan Computer Vision")
    add("")
    add(
        "Revisi pertama menambahkan tahap denoising pada pipeline praproses gambar di aplikasi "
        "(`lib/ocr/image_denoiser.dart`, dipanggil dari `lib/ocr/image_quality.dart`). Noise yang "
        "disasar adalah *impulse noise* berupa bintik hitam/putih (salt-and-pepper) akibat debu, "
        "sensor, dan cetakan thermal yang tidak rata. Noise jenis ini tidak dapat diperbaiki oleh "
        "pembersihan teks karena sudah merusak piksel huruf sebelum OCR."
    )
    add("")
    add("### Metode")
    add("")
    add(
        "Metode yang dipakai adalah **median despeckle** dengan gerbang outlier, bukan Gaussian blur. "
        "Median filter adalah alat standar untuk impulse noise karena membuang satu piksel rusak tanpa "
        "mengaburkan tepi huruf, sedangkan Gaussian blur justru menipiskan stroke dan menurunkan akurasi OCR."
    )
    add("")
    add("1. Bentuk bidang luminansi dari citra.")
    add("2. Untuk setiap piksel, hitung median luminansi pada jendela 3×3.")
    add("3. Jika selisih piksel terhadap median melebihi 60 tingkat luminansi, piksel dianggap noise dan diganti dengan piksel tetangga yang luminansinya paling dekat ke median.")
    add("4. Piksel yang selisihnya kecil dibiarkan, sehingga stroke teks asli tidak tersentuh.")
    add("")
    add(
        "Denoising hanya dijalankan bila rasio piksel ber-noise melewati 1% (diukur pada salinan "
        "diperkecil agar murah). Urutannya: resize → koreksi kemiringan → perbaikan cahaya → "
        "**denoise** → penajaman → penyesuaian kontras. Denoise diletakkan sebelum penajaman karena "
        "menajamkan citra yang masih ber-noise hanya memperkuat bintiknya."
    )
    add("")
    add("### Bukti Penurunan Noise")
    add("")
    add(
        "Denoising diukur pada dua citra uji. Angka pada Tabel berikut berasal dari citra contoh "
        "Gambar 4 (560×260 piksel, noise 5%); unit test Dart `test/image_denoise_test.dart` menguji "
        "citra 120×120 dan memberi hasil yang sama arahnya."
    )
    add("")
    add("| Kondisi | Rasio piksel ber-noise (Gambar 4) | Rasio (unit test Dart) |")
    add("|---|---:|---:|")
    add("| Sebelum denoise | 3,48% | 2,84% |")
    add("| Sesudah denoise | 0,44% | 0,01% |")
    add("| Penurunan | 87,4% | 99,6% |")
    add("")
    add(
        "Test yang sama memastikan blok teks tetap gelap (luminansi < 80) dan kertas kosong tetap "
        "terang (luminansi > 180), sehingga noise turun tanpa menghapus isi struk."
    )
    add("")
    add("**Gambar 4. Tahap praproses computer vision: (a) foto ber-noise, (b) grayscale, (c) setelah median despeckle, (d) tajam + binarisasi**")
    add("")
    add("![Tahap CV](figures/fig_cv_stages.png)")
    add("")

    add("## Ekstraksi Fitur")
    add("")
    add(
        "Fitur yang dikunci untuk semua model adalah TF-IDF `char_wb` 2–4 gram, `sublinear_tf=True`, "
        "`max_features=20000`, dan normalisasi L2. Char n-gram dipilih karena tahan terhadap salah "
        "baca OCR: satu huruf yang salah tidak menghapus seluruh kata seperti pada pendekatan word-level. "
        "Vectorizer hanya di-fit pada data latih."
    )
    add("")

    add("## Model")
    add("")
    add("### Naive Bayes: dari JSON ke TFLite")
    add("")
    add(
        "Sebelumnya model Naive Bayes dikirim ke aplikasi sebagai JSON berisi vocabulary, IDF, prior, "
        "dan matriks log-likelihood. Revisi ini menghapus format itu. Artefak training tetap "
        "scikit-learn (`.joblib`) untuk melanjutkan training, tetapi yang dikirim ke aplikasi adalah:"
    )
    add("")
    add("- `model_kategori_produk.tflite` — bobot Naive Bayes sebagai satu layer `Dense(15)` tanpa softmax. Keluarannya adalah logit `prior + feature_log_prob · x`, yaitu skor Naive Bayes yang sama persis.")
    add("- `model_kategori_produk.bin` — kontrak vektorisasi (vocabulary char n-gram, IDF, kelas, rentang n-gram, margin review) dalam bentuk biner, dipakai untuk fallback pure-Dart di desktop dan unit test.")
    add("")
    add(
        "Layer `Dense` mengekspresikan rumus Multinomial Naive Bayes secara eksak, sehingga konversi "
        "tidak mengubah keputusan model. Pemeriksaan paritas antara TFLite dan scikit-learn pada vektor "
        "TF-IDF ternormalisasi L2 menghasilkan selisih logit maksimum 0,000046 dan argmax yang selalu sama. "
        "Di Android/iOS inferensi dijalankan oleh interpreter TFLite; di desktop dan unit test dipakai "
        "jalur pure-Dart dari berkas biner. Tidak ada lagi berkas JSON model di `assets/`."
    )
    add("")
    add("**Gambar 5. Isi model TFLite: satu layer Dense(15) di atas vektor TF-IDF 20.000 dimensi**")
    add("")
    add("![Struktur TFLite](figures/fig_tflite_structure.png)")
    add("")
    add("**Gambar 6. Tata letak berkas biner `model_kategori_produk.bin`**")
    add("")
    add("![Tata letak biner](figures/fig_bin_layout.png)")
    add("")
    add(
        "Bobot yang tersimpan di TFLite bukan angka acak: setiap kelas punya n-gram yang menjadi "
        "ciri khasnya. Gambar 7 memperlihatkan lima n-gram dengan bukti terkuat untuk tiap kelas, "
        "misalnya `mie`/`gore`/`yam` untuk Makanan, `teh`/`milk`/`es` untuk Minuman, dan "
        "`kuci`/`kuc`/`ucin` untuk Hewan Peliharaan. N-gram tersebut adalah potongan karakter, "
        "bukan kata utuh, karena itu model tetap mengenali kata walau ada huruf yang salah baca."
    )
    add("")
    add("**Gambar 7. N-gram paling khas per kelas pada bobot TFLite**")
    add("")
    add("![Bobot TFLite](figures/fig_tflite_weights.png)")
    add("")
    add(
        "Gambar 8 menunjukkan contoh inferensi nyata untuk teks `INDOMIE GORENG`. Model memberi skor "
        "tertinggi ke Makanan, dan selisih terhadap peringkat kedua (margin) jauh di atas ambang 4,0 "
        "sehingga prediksi langsung diterima tanpa review."
    )
    add("")
    add("**Gambar 8. Contoh inferensi TFLite pada satu item**")
    add("")
    add("![Inferensi](figures/fig_inference.png)")
    add("")

    add("### Cara Membaca Hasil TFLite")
    add("")
    add(
        "TFLite di sini bukan jaringan saraf yang belajar ulang. Ia hanya wadah cepat untuk rumus "
        "Multinomial Naive Bayes. Keluaran model adalah **15 skor log-joint (logit)** per kategori, "
        "bukan probabilitas, dan sengaja tanpa softmax agar selisih antar kategori tetap bermakna."
    )
    add("")
    add("```")
    add("INPUT   : float32 [1, 20000]   vektor TF-IDF (L2-normalized)")
    add("LAYER   : Dense(15)  weights [20000,15] + bias [15]")
    add("OUTPUT  : float32 [1, 15]      logit = prior + feature_log_prob . x")
    add("```")
    add("")
    add(
        "**Kenapa skornya negatif?** Rumus menjumlah log probabilitas, dan log probabilitas selalu ≤ 0, "
        "jadi skor akhir juga negatif. Yang dipakai bukan besar absolutnya, melainkan **urutan** dan "
        "**selisih** antar kelas. Untuk teks `INDOMIE GORENG` model memberi Makanan −41,265 dan "
        "Minuman −55,576; selisih 14,311 inilah yang disebut margin."
    )
    add("")
    add(
        "**Kenapa posterior hampir 1,0?** Softmax atas selisih 14 poin menekan kelas lain mendekati nol, "
        "sehingga posterior mentok di 0,999999. Karena posterior tidak informatif, aplikasi memakai "
        "**margin** sebagai sinyal keyakinan: margin ≥ 4,0 diterima, di bawahnya ditandai Perlu Review."
    )
    add("")
    add("**Tabel 2. Jejak perhitungan skor Makanan untuk \"INDOMIE GORENG\"**")
    add("")
    add("| N-gram | TF-IDF | log P(n-gram \\| Makanan) | Sumbangan (TF-IDF × log P) |")
    add("|---|---:|---:|---:|")
    add("| omie | 0,219 | −7,185 | −1,5735 |")
    add("| ndom | 0,214 | −7,262 | −1,5523 |")
    add("| domi | 0,213 | −7,261 | −1,5439 |")
    add("| dom | 0,203 | −7,166 | −1,4556 |")
    add("| omi | 0,179 | −7,326 | −1,3117 |")
    add("| indo | 0,188 | −6,914 | −1,3012 |")
    add("| ndo | 0,180 | −6,863 | −1,2322 |")
    add("| mie | 0,191 | −6,442 | −1,2320 |")
    add("| **prior Makanan** | — | — | **−1,8375** |")
    add("| **Skor akhir Makanan** | — | — | **≈ −41,265** |")
    add("")
    add(
        "Setiap n-gram menyumbang negatif karena log probabilitas negatif; yang membedakan kelas adalah "
        "**seberapa kecil** sumbangan negatifnya. N-gram yang lebih khas untuk suatu kelas punya "
        "log P yang lebih tinggi (lebih dekat ke 0), sehingga kelas itu unggul."
    )
    add("")
    add(
        "**Arti angka +6 pada Gambar 7.** Angka itu bukan akurasi dan bukan persen. Itu **kelebihan "
        "log-probabilitas** sebuah n-gram pada satu kelas dibanding rata-rata seluruh kelas "
        "(*centered log-prob*):"
    )
    add("")
    add("```")
    add("nilai_tampil = logP(n-gram | kelas) - rata-rata logP(n-gram | semua kelas)")
    add("```")
    add("")
    add(
        "Contoh n-gram `mie ` pada kelas Makanan: log P(n-gram | Makanan) = −6,442, sedangkan rata-rata "
        "seluruh kelas = −12,249, sehingga selisihnya +5,807 (dibulatkan tampil +5,81 pada Gambar 7). "
        "Artinya n-gram itu sekitar 6 poin lebih mungkin muncul di Makanan daripada kelas rata-rata. "
        "Semakin besar angkanya, semakin khas n-gram tersebut untuk kelas itu. N-gram netral yang muncul "
        "di semua kelas nilainya mendekati 0 dan tidak ditampilkan."
    )
    add("")
    add("**Tabel 3. Contoh n-gram paling khas per kelas (log P asli vs nilai tampil)**")
    add("")
    add("| Kelas | N-gram | log P(n-gram \\| kelas) | Nilai tampil |")
    add("|---|---|---:|---:|")
    add("| Hewan Peliharaan | kuci | −5,282 | +6,969 |")
    add("| Bayi & Anak | yi | −5,485 | +6,777 |")
    add("| Rumah Tangga | piri | −6,586 | +5,716 |")
    add("| Minuman | teh | −6,088 | +6,196 |")
    add("| Transportasi | tike | −5,331 | +6,150 |")
    add("| Makanan | mie | −6,442 | +5,807 |")
    add("| Kesehatan | tet | −6,996 | +5,226 |")
    add("")
    add(
        "N-gram berupa potongan huruf (`mie `, `kuci`, `tike`), bukan kata utuh, karena fitur memakai "
        "*character n-gram* 2–4 huruf. Inilah yang membuat model tetap mengenali \"INDOMIE\" walaupun "
        "OCR salah baca menjadi \"1ND0M1E\": sebagian besar potongan hurufnya masih cocok."
    )
    add("")
    add("**Cara model dipakai di aplikasi.**")
    add("")
    add("1. Saat startup, `MLClassifierService.loadModel()` membaca `model_kategori_produk.bin` (vocabulary + IDF) dan memuat `model_kategori_produk.tflite` lewat `Interpreter.fromAsset`.")
    add("2. Saat struk dipindai, setiap nama item dinormalisasi, diubah menjadi vektor TF-IDF 20.000 dimensi, lalu dijalankan melalui interpreter TFLite.")
    add("3. Model mengembalikan 15 logit; aplikasi mengambil skor tertinggi dan menghitung margin terhadap peringkat kedua.")
    add("4. Margin ≥ 4,0 → kategori langsung dipakai. Margin < 4,0 → item ditandai **Perlu Review** agar pengguna mengonfirmasi.")
    add("5. Bila native TFLite tidak tersedia (desktop/unit test), bobot yang sama dihitung di Dart murni dari berkas biner, sehingga hasil tetap identik.")
    add("")

    add("### Dari Hasil Training sampai Pencocokan di Aplikasi")
    add("")
    add(
        "Agar alur dari proses training di Python hingga prediksi di Flutter mudah dipahami, penting "
        "dicatat bahwa model **tidak menyimpan data struk mentah**. Hasil training Multinomial Naive "
        "Bayes (`model_kategori_produk.joblib`) hanya menyimpan **lima komponen numerik rangkuman** "
        "dari 4.474 baris data latih, yang kemudian dipecah oleh `ML/export_tflite.py` menjadi dua "
        "berkas pasangan (`model_kategori_produk.bin` dan `model_kategori_produk.tflite`)."
    )
    add("")
    add("**Tabel 4. Lima komponen hasil training (`.joblib`) dan distribusinya ke aset aplikasi**")
    add("")
    add("| Komponen Training | Peran & Bentuk Data | Disimpan Di |")
    add("|---|---|---|")
    add("| `classes` | Daftar **15 nama kategori** dengan indeks tetap `0..14` | `.bin` |")
    add("| `vocabulary` | Kamus **20.000 char n-gram** (2–4 huruf), tiap potongan punya indeks tetap `0..19999` | `.bin` |")
    add("| `idf` | **20.000 nilai bobot** kelangkaan tiap potongan huruf | `.bin` |")
    add("| `class_log_prior` | **15 skor awal (prior)** tiap kategori sebagai bias | `.tflite` (`bias`) + salinan fallback di `.bin` |")
    add("| `feature_log_prob` | Matriks **15 × 20.000** log-peluang kecocokan tiap n-gram terhadap tiap kategori | `.tflite` (`weights`) + salinan fallback di `.bin` |")
    add("")
    add(
        "Matriks `feature_log_prob` dapat dibayangkan seperti tabel kecocokan antara 15 baris kategori "
        "dan 20.000 kolom potongan huruf: semakin dekat nilainya ke 0 (negatif semakin kecil), semakin "
        "kuat potongan huruf tersebut mencirikan kategori tersebut. Misalnya, potongan `mie ` memiliki "
        "log-peluang sekitar −6,44 pada baris Makanan (sangat cocok), namun jauh lebih kecil "
        "(sekitar −12 s.d. −13) pada baris Minuman atau Elektronik."
    )
    add("")
    add(
        "**Mengapa harus dipisah menjadi `.bin` dan `.tflite`?** Runtime TFLite dirancang khusus "
        "untuk menjalankan operasi matriks angka (`float32`) secara cepat di perangkat mobile dan tidak "
        "menyimpan kamus teks maupun daftar nama kelas. Karena itu, berkas `.bin` berfungsi sebagai "
        "**kamus penerjemah** (teks ↔ indeks fitur & indeks kelas ↔ nama kategori), sedangkan berkas "
        "`.tflite` berfungsi sebagai **mesin hitung bobot** berbentuk satu layer `Dense(15)`."
    )
    add("")
    add("```")
    add("model_kategori_produk.joblib  (hasil training Python / scikit-learn)")
    add("   |")
    add("   +--> model_kategori_produk.bin     : header SRNB1, n-gram (2..4), margin (4.0),")
    add("   |                                    15 nama kelas, 20.000 vocabulary, 20.000 IDF")
    add("   |                                    (+ salinan bobot fallback untuk desktop/test)")
    add("   |")
    add("   +--> model_kategori_produk.tflite  : Dense(15) berisi weights [20000, 15] dan")
    add("                                        bias [15] tanpa softmax")
    add("```")
    add("")
    add(
        "**Bagaimana cara pencocokannya di aplikasi Flutter?** Kunci utamanya adalah **nomor indeks "
        "yang identik** antara `.bin` dan `.tflite` (indeks `0..19999` untuk fitur dan `0..14` untuk "
        "kategori). Saat aplikasi dijalankan (`MLClassifierService.loadModel()`), `TfliteNaiveBayesRunner` "
        "memvalidasi langsung dimensi tensor TFLite (`inputShape == [1, vocabSize]` dan "
        "`outputShape == [1, classCount]`) agar dipastikan klop dengan berkas `.bin`."
    )
    add("")
    add("```")
    add("1. DART (.bin) — Ubah teks ke 20.000 slot angka")
    add("   \"INDOMIE GORENG\" -> char n-gram 2-4 huruf -> cari indeks di vocabulary .bin")
    add("   -> hitung TF-IDF + L2 -> Float32List [1, 20000] (slot tak muncul bernilai 0)")
    add("        |")
    add("        v")
    add("2. TFLITE (.tflite) — Hitung 15 skor log-joint secara cepat di perangkat")
    add("   interpreter.run(input, output) -> logit = prior + feature_log_prob . x")
    add("   -> keluar 15 angka tanpa nama kelas: [..., -41.265 (#6), -55.576 (#7), ...]")
    add("        |")
    add("        v")
    add("3. DART (.bin + classToCategoryId) — Terjemahkan indeks balik ke kategori UI")
    add("   - Ambil skor tertinggi (#6) -> baca nama di classes .bin -> \"Makanan\"")
    add("   - Hitung margin (#6 - #7 = 14.311 >= 4.0) -> status Yakin (bukan Perlu Review)")
    add("   - Petakan 15 kelas model ke 9 kategori SQLite -> classToCategoryId[\"Makanan\"] = 1")
    add("```")
    add("")
    add("**Dua syarat konsistensi saat melakukan training ulang (kontrak deploy):**")
    add("")
    add("- **Berkas `.bin` dan `.tflite` harus selalu diekspor berpasangan.** Memakai `.tflite` hasil training baru bersama `.bin` lama akan menggeser pemetaan indeks `vocabulary` sehingga bobot tidak lagi cocok dengan potongan hurufnya.")
    add("- **Aturan praproses teks harus selaras dengan penanda di `.bin`.** Berkas `.bin` menyimpan penanda 1 byte (`usesApplicationPreprocessing`) yang menentukan apakah `MLClassifierService` menerapkan `IndonesianTextPreprocessor` sebelum vektorisasi, agar input inferensi di Flutter selalu sama dengan data saat training.")
    add("")

    add("### Support Vector Machine Kernel RBF")
    add("")
    add(
        "SVM RBF memetakan vektor TF-IDF ke ruang berdimensi lebih tinggi melalui fungsi kernel "
        "`exp(-gamma·||x−x'||²)`, lalu mencari bidang pemisah dengan margin maksimum. Berbeda dari "
        "LinearSVM yang hanya bisa memisahkan secara linear, kernel RBF dapat menangkap batas kategori "
        "yang melengkung, misalnya antara Makanan dan Minuman yang berbagi kata kunci."
    )
    add("")
    add(
        "Hyperparameter disetel hanya pada data validasi dengan grid kecil: `C ∈ {1, 3, 10}` dan "
        "`gamma ∈ {scale, 0.01}`, dengan `class_weight='balanced'`. Konfigurasi terbaik adalah "
        f"C = {rbf_detail['C']:.0f} dan gamma = {rbf_detail['gamma']}, memberi macro-F1 validasi 0,8708. Data uji "
        "baru dipakai setelah konfigurasi dipilih."
    )
    add("")
    add("**Gambar 9. Ilustrasi mengapa kernel RBF diperlukan: pola melingkar tidak bisa dipisah garis lurus**")
    add("")
    add("![Konsep RBF](figures/fig_svm_margin.png)")
    add("")

    add("## Evaluasi")
    add("")
    add("### Perbandingan Kelima Model")
    add("")
    add("**Tabel 5. Hasil pada data uji (790 baris)**")
    add("")
    add("| Model | Akurasi | Presisi (macro) | Recall (macro) | F1 (macro) | F1 (weighted) |")
    add("|---|---:|---:|---:|---:|---:|")
    for _, row in comparison.iterrows():
        add(
            f"| {row['Model']} | {pct(row['Akurasi'])} | {num(row['Presisi (macro)'])} | "
            f"{num(row['Recall (macro)'])} | {num(row['F1-Score (macro)'])} | {num(row['F1-Score (weighted)'])} |"
        )
    add("")
    add(
        f"SVM RBF menempati peringkat kedua akurasi ({pct(rbf['Akurasi'])}) setelah kNN, tetapi "
        f"memimpin macro-F1 ({num(rbf['F1-Score (macro)'])}) dan presisi macro "
        f"({num(rbf['Presisi (macro)'])}). Artinya RBF lebih seimbang antarkategori: ia jarang "
        "melempar prediksi ke kategori mayoritas, berbeda dengan kNN yang akurasinya tinggi tetapi "
        "presisi macro-nya lebih rendah."
    )
    add("")
    add("**Gambar 10. Akurasi dan macro-F1 kelima model pada data uji**")
    add("")
    add("![Perbandingan model](figures/fig_model_comparison.png)")
    add("")

    add("### Detail Presisi, Recall, dan Persen Miss SVM RBF")
    add("")
    add(
        "Tabel berikut adalah laporan per kategori pada data uji. Kolom *Miss* adalah persentase data "
        "kategori tersebut yang salah klasifikasi (1 − recall). Kolom *Sering tertukar jadi* adalah "
        "kategori yang paling sering menerima kesalahan kategori tersebut."
    )
    add("")
    add("**Tabel 6. Metrik per kategori SVM RBF pada data uji**")
    add("")
    add("| Kategori | Presisi | Recall | F1 | Support | Benar | Miss | Sering tertukar jadi | Jumlah |")
    add("|---|---:|---:|---:|---:|---:|---:|---|---:|")
    for _, row in per_cat.iterrows():
        add(
            f"| {row['Kategori']} | {num(row['Presisi'])} | {num(row['Recall'])} | {num(row['F1'])} | "
            f"{int(row['Support'])} | {int(row['Benar'])} | {str(row['Miss (%)']).replace('.', ',')}% | "
            f"{row['Sering tertukar jadi']} | {int(row['Jumlah tertukar'])} |"
        )
    add(
        f"| **Rata-rata macro** | **{num(rbf['Presisi (macro)'])}** | **{num(rbf['Recall (macro)'])}** | "
        f"**{num(rbf['F1-Score (macro)'])}** | **{total}** | **{correct}** | "
        f"**{str(round(miss_rate * 100, 2)).replace('.', ',')}%** | — | — |"
    )
    add("")
    add(
        f"Secara keseluruhan SVM RBF benar pada {correct} dari {total} data uji, sehingga persen miss "
        f"totalnya {str(round(miss_rate * 100, 2)).replace('.', ',')}%. Kategori dengan miss terkecil adalah Tagihan & Utilitas "
        f"(0%), sedangkan miss terbesar ada pada Rumah Tangga (58,57%), Kesehatan (53,57%), dan "
        f"Minuman (52,50%)."
    )
    add("")
    add("**Gambar 11. F1-score per kategori SVM RBF (merah < 0,55, kuning < 0,80)**")
    add("")
    add("![F1 per kategori](figures/fig_per_category.png)")
    add("")

    add("### Confusion Matrix dan Kategori yang Paling Bermasalah")
    add("")
    add(
        "Dari confusion matrix, kategori dengan **kesalahan terbanyak (false negative)** adalah "
        "Rumah Tangga (41 dari 70), Minuman (21 dari 40), dan Hiburan & Hobi (19 dari 47). Sementara itu, "
        "kategori yang **paling sering menjadi prediksi salah (false positive)** adalah Makanan (52), "
        "Minuman (21), dan Elektronik (20). Makanan bertindak sebagai magnet kesalahan: banyak item "
        "kategori lain diprediksi sebagai Makanan karena kosakata bahan makanan sangat luas."
    )
    add("")
    add("**Tabel 7. Sepuluh pasangan kesalahan terbanyak SVM RBF**")
    add("")
    add("| Aktual → Prediksi | Jumlah |")
    add("|---|---:|")
    pairs = []
    for actual in cm.index:
        for predicted in cm.columns:
            if actual != predicted and cm.loc[actual, predicted] > 0:
                pairs.append((int(cm.loc[actual, predicted]), actual, predicted))
    pairs.sort(reverse=True)
    for count, actual, predicted in pairs[:10]:
        add(f"| {actual} → {predicted} | {count} |")
    add("")
    add("**Gambar 12. Confusion matrix SVM RBF (baris dinormalisasi per kategori)**")
    add("")
    add("![Confusion matrix](figures/fig_confusion.png)")
    add("")
    add("**Tabel 8. Confusion matrix lengkap SVM RBF (baris = aktual, kolom = prediksi)**")
    add("")
    header = "| Aktual \\ Prediksi | " + " | ".join(short(l) for l in cm.columns) + " |"
    add(header)
    add("|---|" + "---:|" * len(cm.columns))
    for actual in cm.index:
        cells = " | ".join(str(int(cm.loc[actual, predicted])) for predicted in cm.columns)
        add(f"| {short(actual)} | {cells} |")
    add("")
    add(
        "Pola yang terbaca dari matriks: Rumah Tangga paling sering jatuh ke Elektronik (14) dan "
        "Bayi & Anak (6); Minuman tertukar dengan Makanan (12); Hiburan & Hobi tertukar dengan "
        "Tagihan & Utilitas (11). Kesalahan ini bukan karena model gagal belajar, melainkan karena "
        "nama item pendek dan kosakata antarkategori memang tumpang tindih."
    )
    add("")

    add("## Perbandingan Tiga Pendekatan Revisi Tim")
    add("")
    add(
        "Selama tahap revisi pasca-UTS, tiga anggota tim mengeksplorasi pendekatan berbeda secara "
        "paralel pada repositori `PBL_SmartReceipt`: **Aldi** (`ml/tflite-classifier`, commit `e0ec469`) "
        "menguji penggantian model ke Regresi Logistik (`lr_union`) dengan ekspor TFLite; "
        "**Rijal** (`main`, commit `6ecaee2`) membangun pipeline Computer Vision 12 tahap dengan "
        "pemuat `.joblib` ke JSON; dan **Raka** (`raka`, commit `449e832`) menambahkan denoising "
        "median despeckle terukur, mengekspor Naive Bayes ke TFLite + biner tanpa JSON, serta "
        "menyelesaikan evaluasi penuh SVM RBF."
    )
    add("")
    add("**Gambar 13. Peta perbandingan status pemenuhan revisi tiga branch tim**")
    add("")
    add("![Peta perbandingan tiga branch](figures/fig_branch_matrix.png)")
    add("")
    add("### Ringkasan Teknis Arsitektur")
    add("")
    add(
        "Tabel berikut merangkum pilihan teknis inti dari ketiga branch secara berdampingan agar "
        "perbedaan algoritma, format aset, runtime Flutter, dan tahap pengurangan noise mudah dibandingkan."
    )
    add("")
    add("**Tabel 9. Perbandingan arsitektur dan implementasi tiga branch revisi**")
    add("")
    add("| Aspek | `ml/tflite-classifier` (Aldi) | `main` (Rijal) | `raka` (Raka) |")
    add("|---|---|---|---|")
    add(
        "| **Model Produksi** | Logistic Regression `lr_union` (char+word, 30rb fitur) + *catalog lookup* "
        "| Multinomial NB (`char_wb` 2–5, 20rb fitur, `alpha=0,01`) "
        "| Multinomial NB (`char_wb` 2–4, 20rb fitur, `alpha=0,03`) |"
    )
    add(
        "| **Format Ekspor** | `.tflite` (`Dense(15, softmax)`, 1,72 MB) + `.json` (4,89 MB) + katalog (0,03 MB) "
        "| `.joblib` (5,23 MB) → `.json` (2,87 MB) via `model_loader.py` (belum TFLite) "
        "| `.tflite` (`Dense(15)` tanpa softmax, 1,15 MB) + `.bin` `SRNB1` (1,33 MB) |"
    )
    add(
        "| **Bebas JSON & Ukuran** | Belum (**6,64 MB**, 74% JSON) | Belum (**2,87 MB**, 100% JSON) | **Ya, 0 JSON (2,48 MB)** |"
    )
    add(
        "| **Runtime Flutter** | `flutter_litert` (`minSdk 24`), async, `0,079 ms/item` "
        "| Pure Dart membaca JSON (tanpa TFLite) "
        "| `tflite_flutter` (`minSdk 26`), sinkron `< 5 ms/item` + fallback Dart |"
    )
    add(
        "| **Paritas vs Python** | Beda prob. maks `1,82×10⁻⁷` (0 beda argmax) "
        "| Paritas JSON vs `.joblib` 300/300 identik "
        "| Beda logit maks `0,000046` (argmax 100% identik) |"
    )
    add(
        "| **Noise Reduction (CV)** | Flattening & parser OCR (tanpa median despeckle) "
        "| **Pipeline CV 12 tahap** (shadow, MAD, median, CLAHE, homography, deskew) "
        "| **Median despeckle 3×3** outlier-gated (noise turun **87,4%–99,6%**) |"
    )
    add(
        "| **Status SVM RBF** | Laporan saja (`compare_models.py`; SV ≈ 2,0 GB) "
        "| Skrip perbandingan saja (`report_comparison.py`; belum deploy) "
        "| Analisis lengkap + miss & CM 15 kelas (`svm_rbf_eval.py`) |"
    )
    add(
        "| **Gerbang Review** | Probabilitas softmax ≥ `0,37` | Margin logit NB ≥ `4,0` | Margin logit NB ≥ `4,0` |"
    )
    add("")
    add("### Perbandingan Kinerja Model dan Ukuran Aset")
    add("")
    add(
        "Gambar 14 memperlihatkan dua dimensi utama secara langsung: (a) akurasi dan macro-F1 model "
        "produksi vs SVM RBF pada masing-masing branch, serta (b) jejak ukuran aset dan porsi JSON "
        "yang masih ikut masuk ke bundel aplikasi."
    )
    add("")
    add("**Gambar 14. Perbandingan kinerja model (kiri) dan komposisi ukuran aset deploy (kanan)**")
    add("")
    add("![Kinerja dan ukuran aset tiga branch](figures/fig_branch_metrics.png)")
    add("")
    add("**Tabel 10. Rincian metrik evaluasi kuantitatif pada masing-masing branch**")
    add("")
    add("| Branch & Model | Split Uji | Akurasi (15 kls) | Macro-F1 (15 kls) | Akurasi 9 Kls / CORD | Review Gate |")
    add("|---|---|---:|---:|---|---|")
    add(
        "| Aldi — `lr_union` (prod) | Sint. (`n=781`), CORD (`n=182`) | 74,90% | 0,7094 "
        "| 77,85% (sint.) · 80,2%–84,1% (CORD) | CORD accepted 90,9%–91,8% (cov. 73%) |"
    )
    add(
        "| Aldi — `lr_char` (pembanding) | Sintetis (`n=781`) | 73,37% | 0,6904 | 77,08% (sintetis) | — |"
    )
    add(
        "| Aldi — SVM RBF (laporan) | Sint. (`n=781`), CORD (`n=182`) | 79,51% | 0,7706 "
        "| 81,95% (sint.) · 80,22% (CORD) | Tidak diekspor ke aplikasi |"
    )
    add(
        "| Rijal — NB (prod) | Sint. (`n=781`), CORD (`n=182`) | 72,34% (bersih) / 67,22% (noise) "
        "| 0,6833 / 0,6394 | 77,34% (sint.) · 71,43% (CORD) "
        "| Accepted 87,3% (bersih), 84,3% (CORD) |"
    )
    add(
        "| Rijal — SVM RBF (laporan) | Seragam (`n=781`) | 77,34% | 0,7459 "
        "| — | Latih 17,45 dtk vs NB 0,06 dtk |"
    )
    add(
        "| Raka — NB TFLite (prod) | Held-out UTS (`n=790`) | 74,18% | 0,7063 "
        "| — *(belum uji CORD)* | Margin ≥ 4,0; paritas 0,000046 |"
    )
    add(
        f"| Raka — SVM RBF (laporan) | Held-out UTS (`n=790`) | {pct(rbf['Akurasi'])} "
        f"| {num(rbf['F1-Score (macro)'])} | — | Rank 1 F1 & presisi ({num(rbf['Presisi (macro)'])}), miss {str(round(miss_rate * 100, 2)).replace('.', ',')}% |"
    )
    add("")
    add(
        "> **Catatan metodologis:** Branch Aldi dan Rijal menggunakan split sintetis `n=781` ditambah "
        "uji struk asli CORD `n=182`, sedangkan branch Raka mempertahankan split held-out UTS `n=790` "
        "agar konsisten dengan laporan UTS. Karena itu, perbandingan angka dibaca sebagai profil "
        "keunggulan arsitektur tiap branch, bukan lomba selisih satu digit pada data uji yang berbeda."
    )
    add("")
    add("### Profil Singkat Tiap Branch (Kelebihan & Keterbatasan)")
    add("")
    add("**1. Branch `ml/tflite-classifier` (Aldi) — Regresi Logistik + TFLite**")
    add("")
    add(
        "- **Kelebihan:** Akurasi struk belanja nyata (CORD) tertinggi untuk model produksi "
        "(`lr_union` 80,22%–84,07% vs NB 71,43%), akurasi item diterima di atas 90%, dan latensi "
        "TFLite sangat cepat (`0,079 ms/item`) lewat `flutter_litert`."
    )
    add(
        "- **Keterbatasan:** Masih menyertakan `model_kategori_linear.json` sebesar 4,89 MB di aset "
        "(total 6,64 MB, belum bebas JSON) dan belum memiliki tahap denoising median despeckle khusus."
    )
    add("")
    add("**2. Branch `main` (Rijal) — Pipeline CV 12 Tahap + Pemuat `.joblib` → JSON**")
    add("")
    add(
        "- **Kelebihan:** Paling matang di sisi praproses gambar dengan 12 tahap terstruktur "
        "(`ImagePipelineConfig`: shadow removal, estimasi noise MAD, median 3×3, CLAHE, homography, "
        "morfologi, deskew, 13 unit test) serta evaluasi lintas skenario bersih, noise, dan CORD."
    )
    add(
        "- **Keterbatasan:** Deployment aplikasi masih bergantung pada jembatan `.joblib` → `.json` "
        "(belum ekspor TFLite), SVM RBF baru di skrip evaluasi, dan angka ablasi penurunan CER "
        "citra nyata belum terisi."
    )
    add("")
    add("**3. Branch `raka` (Raka) — Denoising Terukur + TFLite Biner Bebas JSON + SVM RBF**")
    add("")
    add(
        "- **Kelebihan:** Paling tuntas memenuhi format deploy tanpa JSON — total aset terkecil "
        "(2,48 MB: `.tflite` 1,15 MB + `.bin` 1,33 MB), keluaran logit menjaga margin review 4,0, "
        "penurunan noise terbukti kuantitatif (87,4%–99,6%), dan evaluasi SVM RBF lengkap hingga "
        "persen miss serta confusion matrix 15 kategori."
    )
    add(
        "- **Keterbatasan:** Model produksi masih Naive Bayes (belum menguji `lr_union` pada dataset "
        "struk asli CORD `n=182`) dan tahap CV belum selengkap 12 tahap pada branch `main`."
    )
    add("")
    add("### Rekomendasi Integrasi (Merge) Menuju Rilis Final")
    add("")
    add(
        "Ketiga branch tidak saling meniadakan, melainkan **saling melengkapi**. Gambar 15 "
        "memperlihatkan jalur penggabungan terbaik agar rilis final mengambil kekuatan utama dari "
        "setiap branch sekaligus menutup keterbatasannya."
    )
    add("")
    add("**Gambar 15. Rekomendasi arsitektur gabungan (merge) dari tiga branch tim**")
    add("")
    add("![Rekomendasi integrasi tiga branch](figures/fig_branch_integration.png)")
    add("")
    add(
        "1. **Ambil praproses citra dari `main` (Rijal) + bukti uji noise dari `raka`:** gunakan "
        "pipeline CV 12 tahap dengan saklar ablasi, lalu lengkapi verifikasi penurunan noise & CER."
    )
    add(
        "2. **Ambil kontrak aset `.bin` + `.tflite` bebas JSON dari `raka`:** pertahankan format "
        "biner murni (~2,5 MB) agar aplikasi ringan, offline, tanpa berkas JSON model, dan tetap "
        "punya fallback pure-Dart."
    )
    add(
        "3. **Ambil model `lr_union` + catalog lookup dari `ml/tflite-classifier` (Aldi):** ekspor "
        "bobot Regresi Logistik char+word memakai kontrak biner + TFLite tersebut agar akurasi pada "
        "struk nyata naik +8 hingga +12 poin dibanding Naive Bayes."
    )
    add("")

    add("## Kesimpulan")
    add("")
    add(
        f"1. **Noise berkurang di tahap citra.** Median despeckle menurunkan rasio piksel ber-noise "
        f"dari 2,84% menjadi 0,01% pada citra uji sintetis, tanpa menghapus blok teks. Denoising "
        f"berjalan di aplikasi sebelum OCR."
    )
    add(
        "2. **Naive Bayes tidak lagi JSON.** Artefak deploy adalah TFLite (bobot) dan berkas biner "
        "(kontrak vektorisasi). Paritas TFLite terhadap scikit-learn 0,000046 pada logit, dan JSON "
        "model dihapus dari aset."
    )
    add(
        f"3. **SVM RBF kompetitif.** Akurasi {pct(rbf['Akurasi'])} dan macro-F1 "
        f"{num(rbf['F1-Score (macro)'])}, tertinggi di antara kelima model pada macro-F1 dan presisi."
    )
    add(
        "4. **Titik lemah tetap kategori ambigu.** Rumah Tangga, Minuman, dan Kesehatan masih "
        "menjadi sumber miss terbesar; perbaikan berikutnya sebaiknya menambah data nyata dan "
        "memperkaya aturan normalisasi untuk ketiga kategori tersebut."
    )
    add(
        "5. **Tiga branch tim saling melengkapi.** Branch `main` (Rijal) paling lengkap pada pipeline "
        "CV 12 tahap namun masih memakai jembatan `.joblib` ke JSON; branch `ml/tflite-classifier` "
        "(Aldi) unggul pada akurasi struk nyata lewat Regresi Logistik `lr_union` TFLite namun masih "
        "menyimpan JSON vectorizer (6,64 MB); dan branch `raka` paling ringkas dan bersih bebas JSON "
        "(2,48 MB `.tflite` + `.bin`) dengan bukti kuantitatif denoising serta evaluasi penuh SVM RBF. "
        "Penggabungan ketiganya menjadi jalur integrasi terbaik menuju rilis final."
    )
    add("")

    add("## Artefak")
    add("")
    add("| Berkas | Isi |")
    add("|---|---|")
    add("| `svm_rbf_eval.py` | Pelatihan dan evaluasi SVM RBF |")
    add("| `hasil_svm_rbf.csv` | Ringkasan metrik SVM RBF |")
    add("| `hasil_svm_rbf_per_kategori.csv` | Presisi, recall, F1, miss per kategori |")
    add("| `confusion_svm_rbf.csv` | Confusion matrix (jumlah) |")
    add("| `confusion_svm_rbf_norm.csv` | Confusion matrix ternormalisasi per baris |")
    add("| `ML/export_tflite.py` | Ekspor model Naive Bayes ke TFLite + biner |")
    add("| `smart_receipt/assets/model_kategori_produk.tflite` | Model Naive Bayes untuk aplikasi |")
    add("| `smart_receipt/assets/model_kategori_produk.bin` | Kontrak vektorisasi biner |")
    add("| `smart_receipt/lib/ocr/image_denoiser.dart` | Denoising median despeckle |")
    add("| `smart_receipt/test/image_denoise_test.dart` | Bukti penurunan noise |")
    add("| `make_figures.py` + `figures/` | Seluruh gambar laporan (pipeline, CV, TFLite, evaluasi, perbandingan 3 branch) |")
    add("| `build_report.py` | Menyusun laporan MD + DOCX dari hasil eksperimen |")
    add("")
    return "\n".join(lines)


def _add_inline(paragraph, text: str) -> None:
    """Add runs to [paragraph], honouring `**bold**` and `*italic*` markers."""
    import re

    text = text.replace("`", "")
    pattern = re.compile(r"(\*\*.+?\*\*|\*[^*]+?\*)")
    for part in pattern.split(text):
        if not part:
            continue
        if part.startswith("**") and part.endswith("**") and len(part) > 4:
            run = paragraph.add_run(part[2:-2])
            run.bold = True
        elif part.startswith("*") and part.endswith("*") and len(part) > 2:
            run = paragraph.add_run(part[1:-1])
            run.italic = True
        else:
            paragraph.add_run(part)


def markdown_to_docx(markdown: str, path: Path) -> None:
    from docx import Document
    from docx.enum.table import WD_ALIGN_VERTICAL
    from docx.enum.text import WD_ALIGN_PARAGRAPH
    from docx.oxml import OxmlElement
    from docx.oxml.ns import qn
    from docx.shared import Inches, Pt, RGBColor

    def _set_cell_shading(cell, fill_hex: str) -> None:
        tc_pr = cell._tc.get_or_add_tcPr()
        shd = OxmlElement("w:shd")
        shd.set(qn("w:val"), "clear")
        shd.set(qn("w:color"), "auto")
        shd.set(qn("w:fill"), fill_hex)
        tc_pr.append(shd)

    def _set_cell_margins(cell, top: int, bottom: int, left: int, right: int) -> None:
        tc_pr = cell._tc.get_or_add_tcPr()
        tc_mar = OxmlElement("w:tcMar")
        for side, val in (("top", top), ("bottom", bottom), ("left", left), ("right", right)):
            node = OxmlElement(f"w:{side}")
            node.set(qn("w:w"), str(val))
            node.set(qn("w:type"), "dxa")
            tc_mar.append(node)
        tc_pr.append(tc_mar)

    def _set_table_borders(table, color: str = "CBD5E1") -> None:
        tbl_pr = table._tbl.tblPr
        borders = OxmlElement("w:tblBorders")
        for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
            el = OxmlElement(f"w:{edge}")
            el.set(qn("w:val"), "single")
            el.set(qn("w:sz"), "4")
            el.set(qn("w:space"), "0")
            el.set(qn("w:color"), color)
            borders.append(el)
        tbl_pr.append(borders)

    document = Document()
    for section in document.sections:
        section.top_margin = Inches(0.8)
        section.bottom_margin = Inches(0.8)
        section.left_margin = Inches(0.8)
        section.right_margin = Inches(0.8)

    style = document.styles["Normal"]
    style.font.name = "Calibri"
    style.font.size = Pt(10.5)
    style.font.color.rgb = RGBColor(0x1E, 0x29, 0x3B)
    style.paragraph_format.line_spacing = 1.15
    style.paragraph_format.space_after = Pt(5)

    for h_name, color_rgb, size_pt, sb, sa in (
        ("Title", RGBColor(0x1F, 0x2A, 0x44), 20, 0, 6),
        ("Heading 1", RGBColor(0x1F, 0x2A, 0x44), 14, 14, 5),
        ("Heading 3", RGBColor(0x1D, 0x4E, 0xD8), 11.5, 10, 4),
    ):
        h_style = document.styles[h_name]
        h_style.font.name = "Calibri"
        h_style.font.size = Pt(size_pt)
        h_style.font.bold = True
        h_style.font.color.rgb = color_rgb
        h_style.paragraph_format.space_before = Pt(sb)
        h_style.paragraph_format.space_after = Pt(sa)
        h_style.paragraph_format.keep_with_next = True

    lines = markdown.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if not stripped:
            i += 1
            continue
        if stripped == "---":
            i += 1
            continue
        if stripped.startswith("# "):
            document.add_heading(stripped[2:], level=0)
        elif stripped.startswith("### "):
            document.add_heading(stripped[4:], level=3)
        elif stripped.startswith("## "):
            document.add_heading(stripped[3:], level=1)
        elif stripped.startswith("> "):
            # Styled callout note box (light blue fill + blue left border).
            paragraph = document.add_paragraph()
            paragraph.paragraph_format.left_indent = Inches(0.15)
            paragraph.paragraph_format.right_indent = Inches(0.1)
            paragraph.paragraph_format.space_before = Pt(4)
            paragraph.paragraph_format.space_after = Pt(8)
            _add_inline(paragraph, stripped[2:])
            for run in paragraph.runs:
                run.font.size = Pt(9.5)
                run.font.color.rgb = RGBColor(0x1E, 0x3A, 0x5F)
            p_pr = paragraph._p.get_or_add_pPr()
            shd = OxmlElement("w:shd")
            shd.set(qn("w:val"), "clear")
            shd.set(qn("w:color"), "auto")
            shd.set(qn("w:fill"), "EFF6FF")
            p_pr.append(shd)
            p_bdr = OxmlElement("w:pBdr")
            left_bdr = OxmlElement("w:left")
            left_bdr.set(qn("w:val"), "single")
            left_bdr.set(qn("w:sz"), "18")
            left_bdr.set(qn("w:space"), "8")
            left_bdr.set(qn("w:color"), "2563EB")
            p_bdr.append(left_bdr)
            p_pr.append(p_bdr)
        elif stripped.startswith("```"):
            # Fenced code block: render each line monospaced with light shading.
            i += 1
            code_lines = []
            while i < len(lines) and not lines[i].strip().startswith("```"):
                code_lines.append(lines[i])
                i += 1
            for code in code_lines:
                paragraph = document.add_paragraph()
                paragraph.paragraph_format.space_after = Pt(0)
                paragraph.paragraph_format.space_before = Pt(0)
                paragraph.paragraph_format.line_spacing = 1.05
                run = paragraph.add_run(code)
                run.font.name = "Consolas"
                run.font.size = Pt(8.8)
                shading = paragraph._p.get_or_add_pPr()
                shd = OxmlElement("w:shd")
                shd.set(qn("w:val"), "clear")
                shd.set(qn("w:color"), "auto")
                shd.set(qn("w:fill"), "F1F5F9")
                shading.append(shd)
            spacer = document.add_paragraph()
            spacer.paragraph_format.space_before = Pt(0)
            spacer.paragraph_format.space_after = Pt(4)
        elif stripped.startswith("|"):
            import re

            def split_row(text: str) -> list[str]:
                cells = re.split(r"(?<!\\)\|", text.strip().strip("|"))
                return [cell.strip().replace("\\|", "|") for cell in cells]

            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                rows.append(split_row(lines[i]))
                i += 1
            i -= 1
            if len(rows) >= 2:
                header = rows[0]
                body = [r for r in rows[1:] if not all(set(c) <= {"-", ":", " "} for c in r)]
                table = document.add_table(rows=1, cols=len(header))
                table.style = "Table Grid"
                _set_table_borders(table)
                is_wide = len(header) > 8
                size = Pt(6) if is_wide else Pt(8.5)
                pad_v, pad_h = (22, 26) if is_wide else (55, 85)

                # Header row styling: deep navy fill + bold white text + tblHeader
                hdr_tr_pr = table.rows[0]._tr.get_or_add_trPr()
                hdr_tr_pr.append(OxmlElement("w:tblHeader"))
                for idx, text in enumerate(header):
                    cell = table.rows[0].cells[idx]
                    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
                    _set_cell_shading(cell, "1F2A44")
                    _set_cell_margins(cell, pad_v, pad_v, pad_h, pad_h)
                    p = cell.paragraphs[0]
                    p.paragraph_format.space_before = Pt(0)
                    p.paragraph_format.space_after = Pt(0)
                    p.paragraph_format.line_spacing = 1.08
                    _add_inline(p, text)
                    for run in p.runs:
                        run.bold = True
                        run.font.size = size
                        run.font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)

                # Body rows: subtle zebra striping + crisp margins
                for b_idx, row in enumerate(body):
                    cells = table.add_row().cells
                    is_total = row and row[0].startswith("**Total") or (row and row[0].startswith("**Rata-rata"))
                    bg_hex = "DBEAFE" if is_total else ("F8FAFC" if b_idx % 2 == 1 else "FFFFFF")
                    for idx, text in enumerate(row[: len(header)]):
                        cell = cells[idx]
                        cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
                        if bg_hex != "FFFFFF":
                            _set_cell_shading(cell, bg_hex)
                        _set_cell_margins(cell, pad_v, pad_v, pad_h, pad_h)
                        p = cell.paragraphs[0]
                        p.paragraph_format.space_before = Pt(0)
                        p.paragraph_format.space_after = Pt(0)
                        p.paragraph_format.line_spacing = 1.08
                        _add_inline(p, text)
                        for run in p.runs:
                            run.font.size = size

                # Keep each row together on one page; chain medium tables so they stay intact.
                for row_index, table_row in enumerate(table.rows):
                    tr_pr = table_row._tr.get_or_add_trPr()
                    tr_pr.append(OxmlElement("w:cantSplit"))
                    if row_index < len(table.rows) - 1:
                        for cell in table_row.cells:
                            for paragraph in cell.paragraphs:
                                paragraph.paragraph_format.keep_with_next = True

                spacer = document.add_paragraph()
                spacer.paragraph_format.space_before = Pt(0)
                spacer.paragraph_format.space_after = Pt(4)
        elif stripped.startswith("!["):
            # Markdown image: ![alt](relative/path.png)
            start = stripped.find("(") + 1
            end = stripped.rfind(")")
            rel = stripped[start:end]
            image_path = (HERE / rel).resolve()
            if image_path.exists():
                document.add_picture(str(image_path), width=Inches(6.45))
                p_img = document.paragraphs[-1]
                p_img.alignment = WD_ALIGN_PARAGRAPH.CENTER
                p_img.paragraph_format.space_before = Pt(2)
                p_img.paragraph_format.space_after = Pt(8)
        elif stripped.startswith("- "):
            paragraph = document.add_paragraph(style="List Bullet")
            paragraph.paragraph_format.space_after = Pt(3)
            _add_inline(paragraph, stripped[2:])
        elif stripped.startswith("**") and stripped.endswith("**") and stripped.count("**") == 2:
            paragraph = document.add_paragraph()
            _add_inline(paragraph, stripped)
            # Figure/table captions must stay on the same page as what follows.
            if stripped.lstrip("*").startswith(("Gambar", "Tabel")):
                paragraph.paragraph_format.space_before = Pt(6)
                paragraph.paragraph_format.space_after = Pt(3)
                paragraph.paragraph_format.keep_with_next = True
                for run in paragraph.runs:
                    run.font.size = Pt(9.8)
                    run.font.color.rgb = RGBColor(0x1F, 0x2A, 0x44)
        else:
            paragraph = document.add_paragraph()
            _add_inline(paragraph, stripped)
        i += 1

    document.save(path)


def main() -> None:
    markdown = build_markdown()
    MD_PATH.write_text(markdown, encoding="utf-8")
    print(f"Wrote {MD_PATH}")

    # Word may hold the target open; build to a temp file first and swap it in.
    import os
    import shutil
    import tempfile

    fd, tmp_name = tempfile.mkstemp(suffix=".docx")
    os.close(fd)
    tmp_path = Path(tmp_name)
    markdown_to_docx(markdown, tmp_path)
    try:
        shutil.move(str(tmp_path), str(DOCX_PATH))
        print(f"Wrote {DOCX_PATH}")
    except PermissionError:
        fallback = DOCX_PATH.with_name(DOCX_PATH.stem + "_baru.docx")
        shutil.move(str(tmp_path), str(fallback))
        print(
            f"PERINGATAN: {DOCX_PATH.name} sedang dibuka (Word). "
            f"Versi baru disimpan sebagai {fallback.name}."
        )


if __name__ == "__main__":
    main()
