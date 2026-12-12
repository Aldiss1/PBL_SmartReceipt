# SVM RBF Comparison Variant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Daftarkan SVM RBF milik Rijal sebagai varian pembanding `svm_rbf` di `compare_models.py` dan laporkan angkanya di `hasil_perbandingan_model.csv` + `ML/README.md`, tanpa mengubah model produksi.

**Architecture:** Tambah satu fungsi pabrik `build_svm_rbf_model()` di `ML/training.py` dan satu entri di `MODEL_VARIANTS`. `compare_models.py` sudah membaca `MODEL_VARIANTS` pada jalur non-`--c-grid`, jadi tidak ada perubahan kode di sana: varian baru otomatis ikut protokol eval yang sama (train+katalog+CORD, seed 1, augmentasi noise) dan otomatis mendapat kolom `d_*` terhadap baseline NB.

**Tech Stack:** Python 3.14, scikit-learn 1.9.1, pandas 3.1, pytest. Fitur tetap `ML/features.build_features()` (TF-IDF union `word` 1–2 gram + `char_wb` 2–5 gram, bobot 1/√2 per blok).

**Spec:** `docs/superpowers/specs/2026-12-02-svm-rbf-comparison-design.md`

## Global Constraints

- Hyperparameter SVM disalin persis dari `ML/uts/rijal_svm_rbf.ipynb` sel 2: `SVC(kernel="rbf", C=10, gamma="scale", cache_size=2000)`.
- Varian baru **tidak pernah** diekspor: `assets/model_kategori_linear.json`, `ML/export_linear.py`, dan seluruh kode Dart tidak boleh berubah.
- `fit_eval_model` dan `fit_production_model` tetap memanggil `build_model(**params)` secara hardcode. Jangan mengubahnya agar membaca `MODEL_VARIANTS`.
- Nama entri varian: `svm_rbf` (dipakai sebagai nilai kolom `variant` di CSV).
- Jalur `--c-grid` tidak diubah; SVM hanya muncul pada jalur non-grid.
- Perintah kerja selalu dari direktori `ML/` memakai `ML/.venv/bin/python`.
- Angka lama di `hasil_perbandingan_model.csv` untuk `nb_char`, `lr_char`, `lr_union` harus tetap identik setelah regenerasi.

## Review Focus

- **Baris varian lain berubah tanpa sengaja** — regenerasi CSV harus hanya menambah baris `svm_rbf`; baris lain byte-identik. Diuji di Task 3 Step 3.
- **Varian pembanding bocor ke artefak produksi** — `train_real_model.py` harus tetap menghasilkan model LR. Diuji di Task 2 Step 1 (assert `build_model` tetap LR) dan Task 3 Step 5.
- **SVM dilatih tanpa fitur union** — bila pabrik memakai `char_wb` saja, angkanya tidak sebanding dengan `lr_union`. Diuji di Task 1 Step 1.
- **Klaim berlebihan di laporan** — README harus menyebut SVM unggul di sintetis tetapi kalah di CORD. Ditangani di Task 3 Step 4.
- **Waktu jalan membengkak tak terduga** — SVM ±4,5 menit per varian; jalankan `compare_models.py` sekali dengan `--output` sementara. Ditangani di Task 3 Step 2.

---

## File Structure

- `ML/training.py` — tambah `build_svm_rbf_model()` di antara `build_lr_char_model` dan `MODEL_VARIANTS`; tambah entri `"svm_rbf"` ke `MODEL_VARIANTS`. Satu-satunya tempat resep model hidup.
- `ML/test_training_model.py` — tambah dua unit test: bentuk pipeline SVM, dan jaminan `build_model()` tetap LR.
- `ML/compare_models.py` — **tidak diubah** (dibaca sebagai bukti di Task 3).
- `ML/hasil_perbandingan_model.csv` — artefak yang diregenerasi.
- `ML/README.md` §5 — tabel hasil + catatan interpretasi.

---

### Task 1: `build_svm_rbf_model` di `training.py`

**Files:**
- Modify: `ML/training.py:288-306` (setelah `build_lr_char_model`, sebelum `MODEL_VARIANTS`)
- Test: `ML/test_training_model.py`

**Interfaces:**
- Consumes: `features.build_features()` (sudah diimpor `training.py` sebagai `build_features`), `sklearn.svm.SVC`.
- Produces: `build_svm_rbf_model(C: float = 10.0, gamma: str | float = "scale") -> Pipeline` dengan langkah bernama `features` dan `clf`; `MODEL_VARIANTS["svm_rbf"]` menunjuk ke fungsi ini.

- [ ] **Step 1: Tulis test yang gagal**

Tambahkan ke `ML/test_training_model.py`:

```python
def test_build_svm_rbf_model_uses_union_features_and_rbf_kernel():
    model = T.build_svm_rbf_model()
    assert list(model.named_steps) == ["features", "clf"]
    clf = model.named_steps["clf"]
    assert type(clf).__name__ == "SVC"
    assert clf.kernel == "rbf"
    assert clf.C == 10.0
    assert clf.gamma == "scale"


def test_model_variants_exposes_svm_rbf_without_changing_production_default():
    assert "svm_rbf" in T.MODEL_VARIANTS
    assert T.MODEL_VARIANTS["svm_rbf"] is T.build_svm_rbf_model
    # Produksi tetap regresi logistik: varian baru tidak boleh menggantikannya.
    assert type(T.build_model().named_steps["clf"]).__name__ == "LogisticRegression"
```

- [ ] **Step 2: Jalankan test untuk memastikan gagal**

Run: `cd ML && .venv/bin/python -m pytest test_training_model.py -k svm -v`
Expected: FAIL — `AttributeError: module 'training' has no attribute 'build_svm_rbf_model'`

- [ ] **Step 3: Implementasikan `build_svm_rbf_model` dan daftarkan di `MODEL_VARIANTS`**

Di `ML/training.py`, tepat sebelum blok komentar `#: Varian untuk tabel perbandingan ...`:

```python
def build_svm_rbf_model(
    C: float = 10.0,
    gamma: str | float = "scale",
) -> Pipeline:
    """SVM RBF di atas fitur union — pembanding dari notebook Rijal.

    Hyperparameter disalin dari `uts/rijal_svm_rbf.ipynb` (C=10, gamma=scale),
    sehingga tabel perbandingan mengukur angka yang sama dengan notebook.
    Fitur tetap `features.build_features()` agar satu-satunya yang berbeda
    antar varian adalah pengklasifikasinya.

    Varian ini **tidak pernah diekspor**: SVM tidak punya bentuk koefisien
    linier yang bisa dijalankan mesin Dart. Hanya `lr_union` yang dikirim ke
    aplikasi.
    """
    return Pipeline(
        [
            ("features", build_features()),
            ("clf", SVC(kernel="rbf", C=C, gamma=gamma, cache_size=2000)),
        ]
    )
```

Tambahkan `from sklearn.svm import SVC` tepat setelah `from sklearn.pipeline import Pipeline` (baris 34), lalu tambah entri kamus:

```python
MODEL_VARIANTS: dict[str, Callable[[], Pipeline]] = {
    "nb_char": build_nb_model,
    "lr_char": build_lr_char_model,
    "lr_union": build_model,
    "svm_rbf": build_svm_rbf_model,
}
```

- [ ] **Step 4: Jalankan test untuk memastikan lulus**

Run: `cd ML && .venv/bin/python -m pytest test_training_model.py -v`
Expected: PASS — 5 test (3 lama + 2 baru)

- [ ] **Step 5: Commit**

```bash
git add ML/training.py ML/test_training_model.py
git commit -m "feat(ml): add SVM RBF comparison variant to MODEL_VARIANTS"
```

---

### Task 2: Regenerasi tabel perbandingan (satu-satunya langkah berat)

**Files:**
- Modify: `ML/hasil_perbandingan_model.csv`

**Interfaces:**
- Consumes: `MODEL_VARIANTS["svm_rbf"]` dari Task 1; CLI `compare_models.py` apa adanya.
- Produces: CSV berisi empat baris (`nb_char`, `lr_char`, `lr_union`, `svm_rbf`) dengan kolom `METRIC_KEYS` + `d_*`.

- [ ] **Step 1: Jalankan perbandingan ke berkas sementara**

Run (dari `ML/`, ±10 menit; jalankan di background bila perlu):

```bash
cd ML && .venv/bin/python compare_models.py \
  --base Dataset_SmartReceipt_Sintetis.csv \
  --catalog Dataset_Katalog_Indonesia_Sintetis_v1.csv \
  --real-train real_struk_train.csv \
  --real-test real_struk_indonesia.csv \
  --output /tmp/hasil_perbandingan_svm.csv
```

Expected: log mencetak 4 baris varian termasuk `svm_rbf`, dan `[gate]` tetap LULUS.

- [ ] **Step 2: Bandingkan baris lama terhadap CSV yang dilacak git**

Run:

```bash
cd ML && .venv/bin/python - <<'PY'
import pandas as pd
new = pd.read_csv("/tmp/hasil_perbandingan_svm.csv").set_index("variant")
old = pd.read_csv("hasil_perbandingan_model.csv").set_index("variant")
assert set(new.index) - set(old.index) == {"svm_rbf"}, new.index
common = old.index
diff = (new.loc[common, old.columns] - old.loc[common, old.columns]).abs().max().max()
print("selisih maksimum baris lama:", diff)
PY
```

Expected: `selisih maksimum baris lama: 0.0`. Bila tidak nol, **berhenti** dan selidiki sebelum menimpa berkas laporan (kemungkinan penyebab: versi scikit-learn berubah, atau `MODEL_VARIANTS` mengubah urutan latih).

- [ ] **Step 3: Timpa berkas laporan dan periksa diff**

Run:

```bash
cd ML && cp /tmp/hasil_perbandingan_svm.csv hasil_perbandingan_model.csv
cd .. && git diff --stat ML/hasil_perbandingan_model.csv && git diff ML/hasil_perbandingan_model.csv
```

Expected: diff hanya menambah satu baris `svm_rbf` (dan tidak mengubah nilai baris lain).

- [ ] **Step 4: Commit**

```bash
git add ML/hasil_perbandingan_model.csv
git commit -m "chore(ml): record SVM RBF row in model comparison table"
```

---

### Task 3: Dokumentasikan hasil di `ML/README.md` §5

**Files:**
- Modify: `ML/README.md:196-215` (tabel "Hasil Evaluasi" dan catatan di bawahnya)

**Interfaces:**
- Consumes: angka dari `ML/hasil_perbandingan_model.csv` yang dihasilkan Task 2.
- Produces: dokumentasi yang menyebut `svm_rbf` beserta interpretasinya.

- [ ] **Step 1: Ambil angka `svm_rbf` dari CSV**

Run:

```bash
cd ML && .venv/bin/python -c "
import pandas as pd
r = pd.read_csv('hasil_perbandingan_model.csv').set_index('variant').loc['svm_rbf']
for k in ('synthetic_acc_15','synthetic_acc_9','real_acc_9','real_macro_f1_9'): print(k, round(r[k],4))
"
```

- [ ] **Step 2: Tambahkan baris `svm_rbf` ke tabel hasil**

Di tabel "Hasil Evaluasi" (`ML/README.md`), tambah satu kolom `SVM RBF (resep eval)` dan isi selnya dengan angka dari Step 1. Baris yang terisi: "Akurasi sintetis 15 kelas", "Akurasi sintetis 9 kelas", "Akurasi CORD 9 kelas (n=182)", "Macro-F1-9 CORD (9 kelas)". Baris lain (artefak kiriman, cakupan review) diisi `—` karena SVM tidak diekspor.

- [ ] **Step 3: Tambahkan catatan interpretasi**

Di bawah tabel, tambahkan paragraf:

```markdown
**SVM RBF hanya pembanding, bukan model kiriman.** Pada resep eval yang sama,
`svm_rbf` mengungguli `lr_union` di data sintetis (akurasi 15 kelas 0.795 vs
0.749) tetapi **kalah** di 182 baris CORD held-out (0.802 vs 0.841) dan
macro-F1-9-nya jatuh (0.308 vs 0.386). Artefak produksi tetap LR union karena
(1) lebih akurat pada struk nyata, (2) berukuran ~5 MB vs ~9 MB sparse support
vectors, dan (3) inferensinya dot-product, bukan kernel ke 16.678 support
vector per item. Jangan mengutip angka sintetis SVM sebagai akurasi produk.
```

- [ ] **Step 4: Verifikasi klaim terhadap CSV**

Run:

```bash
cd ML && .venv/bin/python - <<'PY'
import pandas as pd
t = pd.read_csv("hasil_perbandingan_model.csv").set_index("variant")
s, l = t.loc["svm_rbf"], t.loc["lr_union"]
assert s["synthetic_acc_15"] > l["synthetic_acc_15"]
assert s["real_acc_9"] < l["real_acc_9"]
assert s["real_macro_f1_9"] < l["real_macro_f1_9"]
print("klaim README konsisten dengan CSV")
PY
```

Expected: `klaim README konsisten dengan CSV`. Bila assert gagal, perbaiki teks README agar sesuai angka sebenarnya (jangan mengubah CSV).

- [ ] **Step 5: Pastikan artefak produksi tidak tersentuh, lalu commit**

Run:

```bash
git status --short
```

Expected: hanya `ML/README.md` yang berubah (tidak ada `smart_receipt/`).

```bash
git add ML/README.md
git commit -m "docs(ml): report SVM RBF comparison and why it is not shipped"
```

---

### Task 4: Verifikasi akhir cabang

**Files:** tidak ada perubahan berkas.

- [ ] **Step 1: Jalankan seluruh test ML**

Run: `cd ML && .venv/bin/python -m pytest -q`
Expected: semua lulus, termasuk dua test SVM dari Task 1.

- [ ] **Step 2: Pastikan tidak ada perubahan pada kode/aplikasi Dart maupun artefak model**

Run:

```bash
git diff --stat rebuild/ocr...HEAD
```

Expected: hanya `ML/training.py`, `ML/test_training_model.py`, `ML/hasil_perbandingan_model.csv`, `ML/README.md`, dan dokumen spec/plan. Tidak ada path `smart_receipt/`.

- [ ] **Step 3: Laporkan ringkasan**

Sebutkan empat angka varian dari CSV dan tegaskan model produksi tidak berubah.
