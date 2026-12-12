# Smart Receipt

Aplikasi Flutter untuk mencatat dan menganalisis pengeluaran dari struk belanja
yang disimpan secara lokal.

Dokumen proyek (proposal, SKPL, desain) ada di [`Document/`](../Document/).

> **Catatan:** modul ML (pipeline training di `ML/`) dan OCR di aplikasi sudah
> dihapus dan akan dibangun ulang. Saat ini aplikasi belum memiliki alur scan
> struk.

## Platform

Android dan iOS.

## Struktur

```
lib/
  data/          adapter model database (receipt_model) ke model UI (models)
  helpers/       akses SQLite
  models/        model data, kategori, transaksi
  navigation/    rute dan transisi halaman
  providers/     state management (Provider)
  screens/       satu file per layar
  services/      penyimpanan foto, analitik, export, forecast
  theme/         palet warna dan controller tema
  widgets/       widget yang dipakai lintas layar

test/            unit test dan widget test
tool/            skrip bantu (lihat di bawah)
```

## Menjalankan

```bash
flutter pub get
flutter run
```

## Test

```bash
flutter test
flutter analyze lib test
```

## Menjaga repo tetap ringan

`flutter run` / `flutter test` / `flutter build` menulis 1–2 GB ke `build/`
dan `.dart_tool/`. Keduanya di-`.gitignore`, jadi aman dihapus kapan saja:

```bash
bash tool/clean.sh          # artefak Flutter
bash tool/clean.sh --all    # + Pods iOS dan cache Python
```
