# Corrector merusak ukuran kemasan — desain singkat

Tanggal: 2026-11-25
Status: disetujui (pendekatan A + B dipilih)

## Masalah

`lib/ocr/ocr_text_corrector.dart` mengubah digit→huruf di posisi nama produk
untuk memperbaiki salah baca seperti `SAB0N` → `SABON` dan `SOT0 MEDAN` →
`SOTO MEDAN`. Aturannya: ganti bila digit diapit huruf, **atau** berada di tepi
kata dengan satu sisi huruf.

Aturan tepi kata itu ikut mengenai ukuran kemasan yang dibaca **benar** oleh
ML Kit:

| OCR (benar) | Corrector (merusak) |
|---|---|
| `SUSU UHT ULTRA 1L` | `SUSU UHT ULTRA IL` |
| `TELUR AYAM NEGERI 1KG` | `TELUR AYAM NEGERI IKG` |
| `BTR ABC AA 2PCS` | `BTR ABC AA ZPCS` |

Terukur pada harness dev set (3 foto struk asli, 25 Nov 2026): 3 dari 9 nama
item yang dilaporkan "tidak ketemu" sebenarnya hilang karena corrector kita
sendiri, bukan karena OCR.

## Tujuan

1. Ukuran kemasan yang sudah benar tidak lagi dirusak.
2. Salah baca satuan yang berpola tetap diperbaiki (`65C` → `65G`).

## Bukan tujuan

- Tidak mengubah aturan digit→huruf untuk nama produk biasa (`SAB0N` tetap
  menjadi `SABON`).
- Tidak menangani spasi yang disisipkan OCR (`170ML` → `17 OML`); itu masalah
  terpisah, belum diukur dampaknya.
- Tidak menyentuh parser maupun preprocessing.

## Pendekatan yang dipilih

**A. Masking token kemasan.** Sebelum loop digit→huruf, tandai indeks karakter
yang termasuk token berbentuk `<angka><satuan>` (`1L`, `1KG`, `2PCS`, `170ML`,
`250S`, `85G`). Substitusi dilewati di indeks yang bertanda. Aturan lama untuk
nama produk tidak berubah sama sekali.

Alternatif yang ditolak: memecah nama per token lalu memproses tiap token.
Perilaku untuk `1x`/`2x` dan string tanpa spasi akan ikut berubah, dan
perubahannya tidak ada hubungannya dengan bug ini.

**B. Tabel kekeliruan satuan.** Untuk token `<angka><1–2 huruf>` yang hurufnya
bukan satuan sah, ganti bila huruf itu ada di tabel kekeliruan visual
(`C`→`G`). Dua huruf atau lebih tidak disentuh, sehingga `600CC` tetap utuh —
satuan `cc` sah dan tidak boleh ditebak.

Alternatif yang ditolak: mencocokkan satuan secara longgar (mis. menerima
`MI` sebagai `ML`). Terlalu banyak tebakan untuk satu kasus terukur.

## Risiko

`250C` akan menjadi `250G`. Bisa saja itu memang benar, bisa juga bukan. Karena
itu perubahan ini harus diukur ulang di harness dev set: recall nama tidak boleh
turun pada set mana pun, dan CER tidak boleh naik.

## Cara memverifikasi

1. Unit test baru di `test/ocr_text_corrector_test.dart` untuk tiap baris di
   tabel di atas, plus penjaga regresi (`SAB0N`, `SOT0 MEDAN`, `600CC`).
2. `flutter test` (seluruh suite) dan `flutter analyze`.
3. `bash tool/ocr_assets.sh run dev` di emulator, dibandingkan dengan baseline
   25 Nov 2026: recall 34/51, count 7/10, total 9/10, CER 13,5%, WER 23,9%.
