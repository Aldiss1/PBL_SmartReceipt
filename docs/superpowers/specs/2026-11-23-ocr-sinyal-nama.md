# Sinyal pemisah nama item vs nama sampah — hasil pengukuran

Task 11 dari `docs/superpowers/plans/2026-11-23-ocr-rebuild.md`.
Dokumen ini **hanya keputusan berbasis angka**. Tidak ada sinyal yang diterapkan
ke kode produksi di task ini.

## Metode

Skrip: `ML/uji_sinyal_nama.py`. Dijalankan dari direktori `ML`:

```bash
cd ML && .venv/bin/python uji_sinyal_nama.py
```

| | |
|---|---|
| Positif | 500 nama item asli — kuota 250 dari `real_struk_train.csv` + 250 dari `Dataset_SmartReceipt_Sintetis.csv` (kolom `receipt_text`); `real_struk_train.csv` hanya punya 206 nama unik, jadi kekurangan kuota diisi dari sintetis |
| Negatif | 510 nama sampah — 10 nama nyata dari `OCR_TESTING.md` + diagnosis Task 9, ditambah 500 varian OCR-rusak (hapus/tukar 1–2 karakter dari nama positif) |
| Seed | `20261123` untuk populasi positif, `20261124` untuk varian negatif |
| Model | `smart_receipt/assets/model_kategori_linear.json` lewat `export_linear.replay` (bukan reimplementasi) |
| Katalog | `smart_receipt/assets/katalog_produk.json` lewat oracle `catalog_lookup.CatalogMatcher` |

Nama sampah nyata yang dipakai: `GRAD TOTAL`, `TUHAI`, `KEEALI`, `SUS TBTAL`,
`able`, `ServiCharge ?700`, `024-0T30773`, `U SAM`, `SEONNA`,
`BCA PAY... (100%)`.

Definisi kolom:

* **recall** — bagian populasi negatif yang ditandai sampah.
* **presisi** — dari semua yang ditandai sampah, bagian yang memang sampah.
* **retensi** — bagian populasi positif yang tidak ditandai (1 − FPR). Inilah
  "presisi pada populasi positif" yang dimaksud rencana: retensi ≥ 0,95 berarti
  sinyal membuang ≤ 5% nama item asli.
* **vonis layak** — recall ≥ 0,50 **dan** retensi ≥ 0,95.

## Keluaran lengkap

```
positif : 500 nama item asli
negatif : 510 nama sampah (10 nyata + 500 varian OCR-rusak)
seed    : 20261123 (positif), 20261124 (varian negatif)

model   : model_kategori_linear.json, review_threshold=0.37
katalog : katalog_produk.json

sinyal                                     TP   FP   FN   TN  recall  presisi  retensi  vonis
---------------------------------------------------------------------------------------------
confidence < 0.37                         165   29  345  471   0.324    0.851    0.942  tidak layak
confidence < 0.50                         247   61  263  439   0.484    0.802    0.878  tidak layak
confidence < 0.70                         353  130  157  370   0.692    0.731    0.740  tidak layak
hasDigitInsideWord                          5    0  505  500   0.010    1.000    1.000  tidak layak
vowelRatio luar [0.15, 0.85]               20   10  490  490   0.039    0.667    0.980  tidak layak
katalog exact (tidak cocok = sampah)      509  485    1   15   0.998    0.512    0.030  tidak layak
katalog token-set+ (tidak cocok = sampah)  509  485    1   15   0.998    0.512    0.030  tidak layak
katalog fuzzy+ (tidak cocok = sampah)     509  485    1   15   0.998    0.512    0.030  tidak layak

Distribusi tingkat cocok katalog:
  positif  exact= 15 token-set=  0 fuzzy=  0 tidak cocok=485
  negatif  exact=  1 token-set=  0 fuzzy=  0 tidak cocok=509

TIDAK ADA SINYAL LAYAK: tidak ada kandidat yang mencapai recall >= 0.50 pada nama sampah sekaligus retensi >= 0.95 pada nama item asli.
```

Jalan ulang menghasilkan keluaran byte-identik (deterministik).

## Vonis per sinyal

| Sinyal | Recall (sampah) | Retensi (nama asli) | Vonis | Alasan |
|---|---:|---:|---|---|
| `confidence < 0.37` | 0,324 | 0,942 | **tidak layak** | Recall jauh di bawah 0,50; retensi pun sudah di bawah 0,95 |
| `confidence < 0.50` | 0,484 | 0,878 | **tidak layak** | Recall hampir 0,50 tetapi membuang 12,2% nama asli |
| `confidence < 0.70` | 0,692 | 0,740 | **tidak layak** | Recall cukup, tetapi membuang 26% nama asli |
| `hasDigitInsideWord` | 0,010 | 1,000 | **tidak layak** | Presisi sempurna tetapi hanya menangkap 1% sampah |
| `vowelRatio` luar [0,15; 0,85] | 0,039 | 0,980 | **tidak layak** | Hanya menangkap 3,9% sampah |
| `katalog` exact / token-set / fuzzy (tidak cocok = sampah) | 0,998 | 0,030 | **tidak layak** | Katalog hanya mengenai 15/500 nama asli; 97% nama asli akan dibuang |

Tidak ada satu pun sinyal yang memenuhi syarat. Yang paling dekat adalah
`confidence < 0.50` (recall 0,484, retensi 0,878) dan `confidence < 0.37`
(retensi 0,942, recall 0,324); keduanya gagal pada sisi yang berlawanan, jadi
tidak ada ambang di antara keduanya yang bisa memenuhi kedua syarat sekaligus.

## Keputusan: Fase 3 ditutup

**Tidak ada sinyal yang layak.** Tidak ada kandidat — ambang keyakinan model,
`hasDigitInsideWord`, `vowelRatio`, maupun pencocokan katalog — yang berhasil
menandai setidaknya separuh nama sampah tanpa membuang lebih dari 5% nama item
asli. Sebabnya struktural: varian OCR-rusak memang berasal dari nama asli,
sehingga sebagian besar masih terbaca model dan masih lolos aturan bentuk,
sementara nama sampah nyata seperti `able`, `TUHAI`, atau `KEEALI` berbentuk
seperti kata biasa. Karena itu **Fase 3 dihentikan**, Task 12 dilewati, dan
`jumlah item tepat` yang ada — 7/10 pada pengukuran yang dirujuk rencana —
diterima sebagai batas yang diketahui dan dicatat di `OCR_TESTING.md`, bukan
ditutupi dengan sinyal yang tidak lolos ukur.
