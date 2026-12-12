# Varian "flattened" untuk struk lecek

**Tanggal:** 2026-11-25
**Status:** Disetujui

## Masalah

Struk yang lecek/kucel gagal dibaca karena empat hal yang tidak ditangani pipeline
sekarang:

1. Bayangan lipatan adalah gradien cahaya frekuensi rendah, sehingga threshold
   global (Otsu) salah di area ternaungi dan teks hilang.
2. Permukaan tidak rata membuat baris melengkung/miring sehingga baris item dan
   harga bisa pecah atau menyambung.
3. Kilau/specular di bekas lipatan menutupi sebagian teks.
4. Garis lipatan tipis memotong huruf.

`lib/ocr/image_quality.dart` saat ini punya rotasi, deteksi tinta/kertas, crop,
binarisasi adaptive-mean, unsharp mask, koreksi perspektif, dan equalisasi
kontras — semuanya untuk struk datar di latar ramai dan untuk foto buram.

## Tujuan

Menyelamatkan teks pada struk lecek tanpa mengubah arsitektur OCR yang ada.

## Bukan tujuan

- Dewarping geometri penuh (thin-plate spline / model TFLite).
- Perubahan parser atau model klasifikasi.
- Mengganti binarisasi yang sudah ada.

## Pendekatan yang dipilih

**Illumination flattening + Sauvola adaptive threshold + despeckle/closing**,
dibungkus sebagai satu varian gambar baru (`prepareFlattened`) dan dimasukkan ke
voting yang sudah ada, hanya ketika pass pertama dinilai lemah (`_isWeak`).

Alternatif yang ditolak:

- **Dewarping geometri per baris** — menangani masalah #2, tetapi rawan salah
  saat baris sudah rusak dan biayanya jauh lebih besar. Ditunda.
- **Model dewarping TFLite (mis. UVDoc)** — terlalu berat untuk on-device dan
  menambah dependensi model baru.

## Keputusan teknis

| Bagian | Keputusan | Alasan |
|---|---|---|
| Kanal warna | pakai kanal dengan kontras terbesar (max R/G/B) | tinta termal sering kebiruan, foto bisa kekuningan |
| Estimasi latar | box blur besar, radius ≈ 1/20 lebar, via integral image | O(n), menghapus bayangan frekuensi rendah |
| Flattening | `out = clamp(255 × px / bg)` | bayangan lipatan hilang, teks (frekuensi tinggi) bertahan |
| Threshold | Sauvola: `T = m × (1 + k × (s/R − 1))`, `k=0.2`, `R=128` | adaptif per jendela; tahan gradien |
| Despeckle | median 3×3 | buang bintik noise thermal |
| Closing | 1 px | sambung huruf yang terpotong garis lipatan |
| Integrasi | varian tambahan pada voting, hanya saat `_isWeak` | tidak bisa memperburuk hasil; biaya hanya dibayar saat perlu |

## Ukuran keberhasilan

Pada set uji sintetis "lecek" (CORD + gradien bayangan + warp sinusoidal +
garis lipatan), CER/WER varian flattened harus lebih rendah daripada pipeline
sekarang, dan pada set bersih (held-out D) tidak boleh memburuk. Tanpa angka
ini perubahan tidak di-merge.

## Risiko

- Sauvola menghasilkan bercak di area kertas kosong yang sangat terang; despeckle
  dan `_clearBorderConnectedDark` yang sudah ada mengurangi ini.
- Biaya CPU: 3 pass O(n) atas bitmap hingga 3000 px. Hanya dijalankan saat lemah,
  dan hasilnya di-cache per scan.
