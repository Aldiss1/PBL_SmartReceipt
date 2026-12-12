# SVM RBF sebagai Varian Pembanding — Design

**Tanggal:** 2026-12-02
**Branch:** `ml/svm-rbf-comparison` (dibuat dari `rebuild/ocr`)
**Ukuran pekerjaan:** perubahan kecil

## Intent

Masukkan SVM RBF milik Rijal (`ML/uts/rijal_svm_rbf.ipynb`) ke pipeline
perbandingan resmi `compare_models.py`, supaya angkanya bisa dipakai di laporan
dengan protokol yang sama seperti varian lain. **Model produksi tidak berubah**:
aplikasi tetap memakai `assets/model_kategori_linear.json` (LR union).

## Kenapa bukan mengganti model produksi

Probe pada resep eval yang sama (`fit_eval_model`, seed 1, train+katalog+CORD):

| Varian | Sintetis acc15 | CORD acc9 | CORD macro-F1-9 | Ukuran | Latih |
|---|---:|---:|---:|---:|---:|
| `lr_union` (produksi) | 0.7490 | **0.8407** | **0.3862** | 5,1 MB | ~60 s |
| `svm_rbf` | **0.7951** | 0.8022 | 0.3078 | ~9,4 MB (sparse SV) | 277 s |

SVM menang di data sintetis, tetapi kalah 3,9 poin pada struk asli held-out dan
macro-F1-nya jatuh 0,386 → 0,308. Menukar model produksi akan membuat aplikasi
lebih buruk di struk nyata. Karena itu SVM hanya masuk sebagai pembanding.

## Goals

1. `training.build_svm_rbf_model()` ada dan terdaftar di `MODEL_VARIANTS` sebagai
   `"svm_rbf"`, memakai hyperparameter yang sama dengan notebook Rijal
   (`kernel="rbf"`, `C=10`, `gamma="scale"`, `cache_size=2000`).
2. `compare_models.py` menghasilkan satu baris `svm_rbf` tambahan tanpa perubahan
   alur: varian non-`--c-grid` diambil langsung dari `MODEL_VARIANTS`.
3. Angka `svm_rbf` masuk `hasil_perbandingan_model.csv` beserta kolom `d_*`
   terhadap baseline NB, dan didokumentasikan di `ML/README.md` §5.

## Non-goals

- Tidak mengubah artefak yang dikirim ke aplikasi (`model_kategori_linear.json`),
  eksportir JSON, atau kode Dart apa pun.
- Tidak mengubah `--c-grid` (jalur pemilihan `C` untuk LR) maupun gerbang rilis.
- Tidak mengekspor SVM ke JSON / menulis engine SVM di Dart.
- Tidak menambah lapisan katalog ke pengukuran `svm_rbf` secara khusus;
  `--use-catalog` tetap berlaku seragam untuk semua varian.

## Anti-goals

- Angka `svm_rbf` yang lebih tinggi di sintetis **tidak boleh** dipakai untuk
  mengklaim model produksi lebih baik. Laporan wajib menyebut bahwa CORD adalah
  set uji nyata dan di sana SVM kalah.

## Constraints

- `fit_eval_model` / `fit_production_model` memanggil `build_model(**params)`
  secara hardcode. `MODEL_VARIANTS` hanya dibaca `compare_models.py`, jadi
  penambahan varian **tidak bisa** membocor ke artefak produksi. Ini properti
  yang harus dipertahankan; jangan mengubah `fit_*_model` untuk memakai
  `MODEL_VARIANTS`.
- Latih SVM ≈ 4,5 menit per varian pada mesin ini (16.678 support vector,
  30.000 dimensi). Satu kali jalan `compare_models.py` jadi ≈ 10 menit.
- Reproduksibilitas: `SVC` deterministik; `hasil_perbandingan_model.csv` harus
  bisa dihasilkan ulang dengan `git status` bersih.

## Pendekatan yang dipertimbangkan

1. **Daftarkan `svm_rbf` di `MODEL_VARIANTS`** (dipilih). Nol perubahan alur di
   `compare_models.py`; varian otomatis ikut semua jalur (termasuk
   `--use-catalog` dan kolom `d_*`). Risiko: waktu jalan naik ~4,5 menit.
2. Skrip terpisah `svm_compare.py`. Lebih cepat dijalankan sendiri, tapi
   menduplikasi protokol evaluasi dan rawan menyimpang dari `compare_models.py`.
3. Tambah flag `--variants` untuk memilih subset. Fleksibel, tetapi menambah
   permukaan CLI untuk kebutuhan sekali pakai.

## Yang diserahkan ke builder

- Menaruh `build_svm_rbf_model` di `training.py` dekat `build_nb_model`, dengan
  doc-comment yang menyebut asal hyperparameter (notebook Rijal) dan bahwa
  varian ini tidak pernah diekspor.
- Menjalankan `compare_models.py` dengan perintah yang sudah ada di docstring,
  lalu memeriksa diff CSV: hanya baris `svm_rbf` yang boleh bertambah; baris
  varian lain harus identik byte-per-byte. Bila tidak identik, jalankan ke
  `--output` sementara dulu dan selidiki sebelum menimpa berkas laporan.
- Menambah satu unit test di `ML/test_training_model.py` yang memastikan
  `build_svm_rbf_model()` mengembalikan pipeline dengan langkah `features` +
  `clf` dan `clf` adalah `SVC(kernel="rbf")`, serta `MODEL_VARIANTS` memuat
  `svm_rbf` tanpa mengubah `build_model` (LR) sebagai default produksi.
