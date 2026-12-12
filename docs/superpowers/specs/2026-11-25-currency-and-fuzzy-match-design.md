# Dua perbaikan (putaran keempat): mata uang + matching nama item

Tanggal: 2026-11-25
Status: disetujui (applicationId & signing ditunda oleh pemilik proyek)

## Cakupan

Dua item disetujui:
1. Tile "Mata Uang" di Settings di-wire ke SharedPreferences; simbol rupiah
   di semua layar mengikuti pilihan.
2. Fuzzy-match nama item di penilaian akurasi agar salah baca ML Kit yang
   dekat tetap dianggap ketemu (kasus: `TETUR` vs `TELUR`).

applicationId dan release signing: **ditunda** ("jangan dulu").

## 1. Mata uang

### Kondisi sekarang

Seluruh aplikasi memformat nominal lewat `rupiah(int)` di `lib/models/models.dart`
(32 pemanggilan), hardcode `Rp`. Ada 4 file lain yang meng-hardcode `'Rp '` —
dua di antaranya rendering update realtime (`analysis.dart`,
`transaction_filter_sheet.dart`), dua lagi statis.

### Rancangan

- `CurrencyController` (pola sama dengan `ThemeController`): ChangeNotifier,
  menyimpan kode mata uang, persist ke `SharedPreferences` key `currency`,
  exposes `symbol` (default `Rp`).
- `rupiah()` diubah menerima simbol via parameter dengan fallback `Rp`, supaya
  pemanggilan dari luar widget (fixtures, test) tetap jalan.
- Layar yang menampilkan nominal di-`watch` ke controller.
- Nilai yang tersedia: IDR (Rp), USD ($), EUR (€), SGD (S$), MYR (RM), JPY (¥).

Anti-goal: **tidak ada konversi nilai** — hanya simbol yang berubah. Konversi
kurs adalah fitur lain yang butuh data online; tidak diminta.

Anti-goal: tile "Bahasa" tidak disentuh.
Konteksnya: satu-satunya bahasa yang didukung penuh adalah Indonesia —
widget date picker, pesan validasi, label parser. Menyediakan pilihan bahasa
yang tidak benar-benar mengubah apa pun akan jujur tapi tidak berguna; tidak
diminta, tidak dikerjakan. Saya catat: tile bahasa idealnya juga dihapus
atau di-wire, tapi yang disetujui hanya mata uang.

## 2. Fuzzy-match nama item

### Konteks: siapa yang memakai pencocokan ini

Pencocokan nama dipakai **dua tempat yang berbeda tujuannya**:

a. **Harness pengukuran** (`ocr_harness.dart` `_matched`): substring match
   pada teks ternormalisasi. Ini hanya untuk mengukur, bukan kode produk.
b. **De-dup baris di parser** (`receipt_parser.dart`): memastikan baris item
   tidak dihitung dua kali.

Kasus `TETUR AYAM NEGERI` vs `TELUR AYAM NEGERI 1KG` adalah **masalah
pengukuran** — parser sudah benar menampilkan apa yang dibaca ML Kit.
Yang salah adalah aturan `_matched` menganggap satu substitusi = "tidak
ditemukan", padahal	edit distance 1 pada nama 20-karakter itu 95% cocok.

### Rancangan

Ubah `_matched` di `ocr_harness.dart` saja:
- Tetap normalisasi (non-alphanumeric dihapus, lowercase).
- Setelah gagal substring, hitung normalized Levenshtein ratio.
- Threshold: `1 - (distance / ref.length) >= 0.84` — persis menangkap
  `TETUR/TELUR` (2 edit / 19 karakter = 0.895 ratio) tapi menolak
  kecocokan asal (`SUSU` vs `SABUN` = 0.5).
- Fungsi edit distance yang sudah ada di `lib/ocr/ocr_accuracy.dart`
  dipakai ulang, jadi tidak ada kode baru.

Anti-goal: **parser dan data yang disimpan ke database tidak berubah**.
Aplikasi tetap menyimpan apa yang benar-benar dibaca ML Kit. Ini perbaikan
pada alat ukur, bukan pada perilaku produk.

## Cara verifikasi

- Unit test baru: controller mata uang, `rupiah()` dengan simbol, `_matched`
  dengan threshold.
- `flutter test` + `flutter analyze`.
- Manual di emulator: ganti mata uang → simbol berubah di Beranda, Riwayat,
  Analisis, Review. Restart app → pilihan tersimpan.
- Harness dev set dijalankan ulang → recall naik (target: ≥ 40/51,
  tidak turun di metrik lain).
