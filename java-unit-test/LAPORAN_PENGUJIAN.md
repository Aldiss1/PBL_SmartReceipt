# Laporan Pengujian Unit (White-Box)

**Proyek:** Smart Receipt Analyzer — PBL Kelompok 1
**Objek uji:** Logika inti aplikasi (format Rupiah, kategori, analitik pengeluaran, prediksi regresi linear, parser struk OCR)
**Teknologi uji:** Java 17 (dikompilasi dengan JDK 22), JUnit 5, Maven, JaCoCo
**Tanggal eksekusi:** 18 November 2026

---

## 1. Pendahuluan

### 1.1 Tujuan

Laporan ini mendokumentasikan pengujian unit terhadap logika inti Smart Receipt
Analyzer. Pengujian dilakukan untuk membuktikan bahwa aturan perhitungan dan
penguraian data berjalan sesuai rancangan, termasuk pada nilai batas dan input
yang tidak lengkap.

Sasaran pengujian ada lima:

1. Format angka Rupiah dan format tanggal bahasa Indonesia.
2. Pemetaan kategori beserta id kanoniknya.
3. Agregasi pengeluaran per rentang tanggal, per kategori, dan per bulan.
4. Prediksi pengeluaran dengan regresi linear sederhana.
5. Penguraian teks OCR struk menjadi item, kuantitas, harga, dan total.

### 1.2 Batasan pengujian

Aplikasi aslinya ditulis dengan Flutter/Dart. Repositori proyek tidak memuat
kode Java, sehingga yang diuji di sini adalah **port Java dari algoritma Dart**,
bukan binary aplikasi yang dikumpulkan.

Konsekuensi yang harus dinyatakan terbuka:

- Hasil pengujian ini membuktikan kebenaran **algoritma**, bukan kebenaran
  integrasi aplikasi pada perangkat.
- Kode Dart tetap menjadi acuan perilaku. Kelas Java adalah implementasi kedua
  yang dibuktikan berperilaku sama, dan sebagian besar fixture-nya diambil
  langsung dari `test/receipt_parser_test.dart` serta
  `test/spending_forecaster_test.dart`.
- Yang tidak tercakup: lapisan UI Flutter, akses SQLite, inference model
  TF-Lite, dan platform channel kamera. Semuanya bergantung pada framework atau
  perangkat, sehingga tidak bisa diuji sebagai unit Java murni.

### 1.3 Lingkungan pengujian

| Komponen | Versi / keterangan |
| --- | --- |
| Sistem operasi | Windows 11, versi 10.0, arsitektur amd64 |
| JDK | Oracle JDK 22.0.2, target kompilasi `--release 17` |
| Maven | Apache Maven 3.9.9, dijalankan lewat Maven Wrapper 3.3.2 |
| Framework test | JUnit Jupiter 5.11.4 |
| Test runner | Maven Surefire 3.5.2 |
| Alat coverage | JaCoCo 0.8.12 |
| Encoding | UTF-8 |
| Locale default mesin | en_US |

Locale mesin `en_US` tidak mempengaruhi hasil. Nama bulan diambil dari daftar
eksplisit di `DateFormatter.MONTHS`, dan seluruh perubahan huruf besar/kecil
memakai `Locale.ROOT`, sehingga hasil test sama di mesin berlokal apa pun.

---

## 2. Strategi pengujian

### 2.1 Jenis pengujian

Pengujian yang dilakukan adalah **unit test white-box**: test memanggil langsung
method internal, mengetahui struktur cabang di dalamnya, dan memverifikasi nilai
keluaran beserta jalur yang ditempuh. Setiap kelas sumber punya kelas test
pendamping, dan tidak ada test yang membutuhkan database, jaringan, atau
perangkat.

Test disusun dalam tiga lapis:

| Lapis | Isi | Contoh |
| --- | --- | --- |
| Unit murni | Fungsi tanpa ketergantungan, satu nilai masuk satu nilai keluar | `RupiahFormatter.rupiah()`, `CategoryCatalog.idForName()` |
| Unit berstruktur | Kelas dengan objek domain sebagai input | `SpendingAnalytics.monthlyTotals()`, `SpendingForecaster.forecast()` |
| Integrasi internal | Rantai beberapa tahap dalam satu kelas | `ReceiptParser.parse()` yang menjalankan rekonstruksi baris, klasifikasi, interpretasi angka, dan rekonsiliasi |

### 2.2 Teknik perancangan test case

| Teknik | Penerapan | Contoh konkret |
| --- | --- | --- |
| Equivalence partitioning | Membagi input ke kelas yang berperilaku sama | `rupiah()`: nol, satuan, ribuan, jutaan, miliaran |
| Boundary value analysis | Menguji tepat di peralihan nilai | 999 vs 1000; 999999 vs 1000000; 2 vs 3 bulan data prediksi |
| Analisis cabang (white-box) | Memastikan tiap cabang logika dieksekusi | Cabang `totalVariance == 0` pada R kuadrat; cabang `a * b == c` pada kandidat item |
| Tabel keputusan | Menggabungkan beberapa kondisi | Parser: baris punya angka, punya huruf, punya pengali, dan lolos filter noise |
| Uji properti | Memeriksa aturan yang harus berlaku untuk semua nilai | Jumlah titik pada hasil `rupiah()` selalu `(jumlah digit - 1) / 3` |
| Error guessing | Menebak input yang paling sering merusak parser | `18,` + `000` terpisah; `(1,` + `300)`; `8,` + `500`; tanggal bertitik `14.09.16` |
| Golden fixture | Memakai struk nyata sebagai oracle | Struk Indomaret dalam tiga bentuk keluaran OCR |

### 2.3 Prinsip assertion

- Perbandingan `double` selalu memakai toleransi eksplisit (`delta`), karena
  hasil bagi dan akar kuadrat tidak pernah eksak. Toleransi yang dipakai
  `1e-9` untuk nilai yang secara matematis eksak dan `1e-6` untuk hasil
  perhitungan.
- Nilai metrik tidak hanya diperiksa "tidak nol". MAE, RMSE, dan R kuadrat
  dibandingkan dengan angka yang dihitung tangan, sehingga kesalahan rumus
  langsung terlihat.
- Assertion memakai pesan yang menyebutkan nilai sebenarnya, misalnya
  `"tidak boleh ada peringatan: " + p.getWarnings()`.

---

## 3. Cakupan modul

### 3.1 Pemetaan kode Dart ke kelas Java

| Berkas Dart | Baris | Kelas Java hasil port | Baris |
| --- | --- | --- | --- |
| `lib/models/models.dart` | 169 | `util/RupiahFormatter`, `util/DateFormatter` | 27 + 52 |
| `lib/models/categories.dart` | 81 | `util/CategoryCatalog`, `model/AppCategory` | 63 + 45 |
| `lib/models/receipt_model.dart` | 276 | `model/Receipt`, `model/TransactionItem`, `model/MonthlyTotal` | 217 + 109 + 32 |
| `lib/services/spending_analytics.dart` | 117 | `analytics/SpendingAnalytics` | 149 |
| `lib/services/spending_forecaster.dart` | 172 | `forecast/SpendingForecaster`, `forecast/ForecastResult` | 124 + 114 |
| `lib/ocr/receipt_parser.dart` | 1447 | `ocr/ReceiptParser`, `ocr/ParsedReceipt`, `ocr/ParsedItem` | 1499 + 129 + 56 |
| `lib/ocr/ocr_raw_text.dart` | 41 | `ocr/OcrLine`, `ocr/OcrRawResult` | 51 + 46 |
| **Total** | **2303** | **15 kelas** | **2713** |

Selisih baris berasal dari hal yang di Dart ditangani bahasa itu sendiri:
`DateTime` diganti `LocalDateTime`/`LocalDate`, objek tanpa named parameter
memerlukan builder, dan komentar serta Javadoc ditulis dalam bahasa Indonesia.

### 3.2 Struktur project

```
java-unit-test/
├── pom.xml
├── mvnw, mvnw.cmd
├── .mvn/wrapper/maven-wrapper.properties
├── README.md
└── src/
    ├── main/java/id/ac/polinema/smartreceipt/
    │   ├── model/      AppCategory, MonthlyTotal, Receipt, TransactionItem
    │   ├── util/       CategoryCatalog, DateFormatter, RupiahFormatter
    │   ├── analytics/  SpendingAnalytics
    │   ├── forecast/   ForecastResult, SpendingForecaster
    │   └── ocr/        OcrLine, OcrRawResult, ParsedItem, ParsedReceipt, ReceiptParser
    └── test/java/id/ac/polinema/smartreceipt/
        ├── TestFixtures.java
        ├── util/       CategoryCatalogTest, DateFormatterTest, RupiahFormatterTest
        ├── analytics/  SpendingAnalyticsTest
        ├── forecast/   SpendingForecasterTest
        └── ocr/        ReceiptParserAmountTest, ReceiptParserFixtureTest
```

Maven dipilih karena tiga alasan praktis: struktur standar `src/main` dan
`src/test` langsung dikenali, Surefire menghasilkan laporan XML per kelas, dan
JaCoCo bisa menempel pada fase `test` tanpa konfigurasi tambahan. Maven Wrapper
disertakan agar penilai bisa menjalankan `mvnw test` tanpa memasang Maven.

### 3.3 Bagian yang sengaja tidak diuji

| Bagian | Alasan |
| --- | --- |
| Widget dan layar Flutter | Bergantung pada `flutter_test` dan `WidgetTester`, bukan JUnit |
| `DatabaseHelper` (SQLite) | Butuh `sqflite` dan direktori aplikasi; bukan logika murni |
| Inference model TF-Lite | Butuh berkas model dan runtime native |
| Kamera dan ML Kit OCR | Butuh perangkat dan layanan Google Play |

---

## 4. Desain test case

### 4.1 Ringkasan per kelas test

| Kelas test | Method uji | Kasus | Teknik utama | Perilaku yang dikunci |
| --- | --- | --- | --- | --- |
| `RupiahFormatterTest` | 8 | 29 | Equivalence, boundary, properti | Pemisah ribuan, tanda minus, nilai nol |
| `DateFormatterTest` | 12 | 23 | Equivalence, boundary | Singkatan bulan Indonesia, padding hari vs jam |
| `CategoryCatalogTest` | 14 | 30 | Equivalence, invariant | Id unik, nama unik, fallback `Lainnya`, pencarian tanpa peduli huruf |
| `SpendingAnalyticsTest` | 25 | 25 | Boundary, tabel keputusan | Rentang setengah terbuka, `transactionDate` vs `createdAt`, zero-fill |
| `SpendingForecasterTest` | 27 | 27 | Boundary, analisis cabang | Ambang 3 bulan, slope, MAE, RMSE, R kuadrat, clamp nol |
| `ReceiptParserAmountTest` | 24 | 45 | Error guessing, boundary | `amountValue`, token pengali, penyambungan nominal terpecah |
| `ReceiptParserFixtureTest` | 25 | 25 | Golden fixture | Struk Indomaret pada tiga bentuk keluaran OCR |
| **Total** | **135** | **204** | | |

Jumlah kasus lebih besar daripada jumlah method karena `@ParameterizedTest`
menjalankan satu method dengan banyak baris data. Daftar lengkap 204 kasus ada
di Lampiran B.

### 4.2 Contoh desain yang paling menentukan

**a. Ambang minimal data prediksi (boundary value).**
`SpendingForecaster.MIN_MONTHS` bernilai 3, jadi pengujian dilakukan di kedua
sisi ambang.

| Jumlah bulan berisi data | `hasEnoughData` | `predicted` |
| --- | --- | --- |
| 0 | false | 0 |
| 1 | false | 0 |
| 2 | false | 0 |
| 3 | true | dihitung dari garis regresi |

**b. Rentang tanggal setengah terbuka.**
Total bulanan memakai rentang `[from, toExclusive)`, sehingga batas akhir tidak
ikut dihitung.

| Kasus | Waktu | Masuk hitungan |
| --- | --- | --- |
| Instan pertama rentang | 2026-10-01 00:00 | ya |
| Akhir bulan | 2026-10-31 23:59 | ya |
| Batas akhir | 2026-11-01 00:00 | tidak |
| Satu detik sebelum rentang | 2026-09-30 23:59:59 | tidak |

**c. Tanggal transaksi, bukan tanggal input.**
Ini mengunci regresi nyata: struk yang diinput terlambat harus tetap masuk ke
bulan struk.

| Struk | `transactionDate` | `createdAt` | Masuk bulan |
| --- | --- | --- | --- |
| 1 | 2026-08-31 23:30 | 2026-10-01 00:00 | Agustus |
| 2 | 2026-10-02 00:00 | 2026-10-02 00:00 | Oktober |

Deret enam bulan untuk `now = 2026-10-19` menghasilkan total
`[0, 0, 0, 100000, 0, 50000]` dari Mei sampai Oktober. Bila implementasi keliru
memakai `createdAt`, struk pertama akan jatuh di Oktober dan hasilnya
`[0, 0, 0, 0, 0, 150000]`.

**d. `amountValue` pada nominal yang membingungkan.**

| Input | Hasil | Alasan |
| --- | --- | --- |
| `18,000` | 18000 | koma sebagai pemisah ribuan |
| `18.000` | 18000 | titik sebagai pemisah ribuan |
| `Rp 8.500` | 8500 | awalan `Rp` dibuang |
| `(1,300)` | -1300 | nominal dalam kurung berarti negatif |
| `1.300-` | -1300 | minus di ujung berarti negatif |
| `7.000,` | 7000 | tanda baca ujung sisa OCR dibuang |
| `#281` | null | nomor antrean, bukan nominal |
| `12,34` | null | bukan pola ribuan yang sah |
| `10000000` | null | delapan digit tanpa pemisah |

**e. Rekonsiliasi item dengan total tercetak.**
Struk Indomaret pada fixture mencetak total 33.900 dan dua diskon (1 dan 1.300).
Test memverifikasi keempat angka sekaligus:

| Besaran | Nilai |
| --- | --- |
| Jumlah item (`itemsTotal`) | 35.201 |
| Total diskon (`discountTotal`) | 1.301 |
| Total tercetak (`total`) | 33.900 |
| `total + discountTotal` | 35.201 |
| `difference` | -1.301 |
| `totalFromReceipt` | true |
| `warnings` | kosong |

Assertion `total + discountTotal == itemsTotal` adalah inti pengujian parser:
angka itu hanya bisa cocok bila setiap harga menempel pada item yang benar.

---

## 5. Hasil eksekusi

### 5.1 Perintah dan ringkasan

```powershell
.\mvnw.cmd test
```

Keluaran akhir eksekusi:

```text
[INFO] Tests run: 204, Failures: 0, Errors: 0, Skipped: 0
[INFO] BUILD SUCCESS
[INFO] Total time:  8.767 s
```

| Ukuran | Nilai |
| --- | --- |
| Test case dijalankan | 204 |
| Lulus | 204 |
| Gagal | 0 |
| Error | 0 |
| Dilewati | 0 |
| Waktu eksekusi test | 2,978 detik |
| Waktu total phase `test` | 8,767 detik |
| Tingkat kelulusan | 100% |

### 5.2 Hasil per kelas

| Kelas test | Test | Gagal | Error | Waktu (detik) |
| --- | --- | --- | --- | --- |
| `SpendingAnalyticsTest` | 25 | 0 | 0 | 0,602 |
| `SpendingForecasterTest` | 27 | 0 | 0 | 0,312 |
| `ReceiptParserAmountTest` | 45 | 0 | 0 | 0,773 |
| `ReceiptParserFixtureTest` | 25 | 0 | 0 | 0,689 |
| `CategoryCatalogTest` | 30 | 0 | 0 | 0,209 |
| `DateFormatterTest` | 23 | 0 | 0 | 0,178 |
| `RupiahFormatterTest` | 29 | 0 | 0 | 0,215 |
| **Total** | **204** | **0** | **0** | **2,978** |

### 5.3 Catatan eksekusi pertama

Eksekusi pertama menghasilkan **203 kasus dengan 1 kegagalan**, pada
`SpendingForecasterTest$NoisyTrend.rmse`. Penyebabnya bukan kode produksi,
melainkan nilai pembanding yang ditulis tangan di test:

```text
expected: <67082.039320337> but was: <67082.03932499369>
```

Nilai yang benar adalah `sqrt(4,5 × 10^9) = 67082,03932499369`. Setelah nilai
pembanding diperbaiki, seluruh kasus lulus. Kejadian ini dicatat karena
menunjukkan bahwa test benar-benar membandingkan angka hasil hitungan, bukan
sekadar memeriksa nilai tidak nol.

---

## 6. Coverage

### 6.1 Coverage per paket

| Paket | Baris tercakup | Total baris | Baris % | Cabang tercakup | Total cabang | Cabang % |
| --- | --- | --- | --- | --- | --- | --- |
| `analytics` | 42 | 44 | 95,5% | 29 | 30 | 96,7% |
| `forecast` | 86 | 86 | 100,0% | 26 | 28 | 92,9% |
| `model` | 72 | 111 | 64,9% | 0 | 0 | tidak ada cabang |
| `ocr` | 702 | 801 | 87,6% | 438 | 606 | 72,3% |
| `util` | 27 | 27 | 100,0% | 18 | 18 | 100,0% |
| **Total** | **929** | **1069** | **86,9%** | **511** | **682** | **74,9%** |

### 6.2 Coverage per kelas

| Kelas | Baris | % | Cabang | % |
| --- | --- | --- | --- | --- |
| `RupiahFormatter` | 7 / 7 | 100,0% | 8 / 8 | 100,0% |
| `DateFormatter` | 7 / 7 | 100,0% | 2 / 2 | 100,0% |
| `CategoryCatalog` | 13 / 13 | 100,0% | 8 / 8 | 100,0% |
| `SpendingForecaster` | 58 / 58 | 100,0% | 22 / 24 | 91,7% |
| `ForecastResult` | 28 / 28 | 100,0% | 4 / 4 | 100,0% |
| `SpendingAnalytics` | 42 / 44 | 95,5% | 29 / 30 | 96,7% |
| `OcrLine` | 13 / 14 | 92,9% | tidak ada | - |
| `AppCategory` | 10 / 11 | 90,9% | tidak ada | - |
| `ReceiptParser` | 610 / 694 | 87,9% | 432 / 590 | 73,2% |
| `MonthlyTotal` | 6 / 7 | 85,7% | tidak ada | - |
| `ParsedReceipt` | 26 / 33 | 78,8% | 3 / 8 | 37,5% |
| `OcrRawResult` | 7 / 9 | 77,8% | 0 / 4 | 0,0% |
| `ParsedItem` | 10 / 14 | 71,4% | tidak ada | - |
| `Receipt` | 21 / 33 | 63,6% | tidak ada | - |
| `TransactionItem` | 14 / 23 | 60,9% | tidak ada | - |
| `Receipt.Builder` | 21 / 37 | 56,8% | tidak ada | - |

### 6.3 Analisis bagian yang belum tercakup

**Paket `model` (64,9%).** Kelas di paket ini adalah pembawa data: getter,
setter builder, dan konstruktor. JaCoCo menghitung setiap getter sebagai baris
terpisah, sehingga angka rendah di sini tidak menunjukkan lemahnya pengujian,
melainkan banyaknya aksesori yang tidak perlu dipanggil test. Logika yang
memakai kelas ini diuji lewat paket `analytics` dan `forecast`, yang keduanya
mencapai 95,5% dan 100%.

**Paket `forecast` (cabang 92,9%).** Dua cabang tidak tercakup dan keduanya
tidak mungkin terjadi secara matematis:

- `varianceX == 0`, yaitu penjaga bila semua titik berada di bulan yang sama.
  Deret yang diuji selalu berurutan `x = 0..n-1`, sehingga varians tidak pernah
  nol.
- `totalVariance == 0` dengan `squaredError != 0`, yaitu nilai R kuadrat 0 pada
  riwayat datar. Garis regresi pada riwayat datar selalu berimpit dengan
  datanya, sehingga galatnya nol.

Keduanya dipertahankan sebagai penjaga defensif. Memaksakan test untuk
menutupinya akan berarti membuat data yang mustahil.

**Paket `analytics` (95,5%).** Satu kombinasi cabang tidak tercakup: pemanggilan
`byCategory` dengan hanya satu batas tanggal terisi. API publik tidak
memungkinkan hal itu karena overload dua argumen selalu mengirim kedua batas
sebagai `null`.

**Paket `ocr` (baris 87,6%, cabang 72,3%).** Bagian yang belum tercakup adalah
jalur cadangan, bukan jalur utama:

- Varian nama merchant di luar daftar `KNOWN_MERCHANTS` dan `MERCHANT_STEMS`.
- Format tanggal yang tidak ada di fixture, misalnya `yyyy-mm-dd`.
- Metode bayar selain Tunai dan QRIS.
- Baris diskon yang nilainya jatuh lebih dari dua baris di bawah labelnya.
- Penjaga `null` defensif pada `ParsedReceipt` dan `ParsedItem`.

Semua jalur utama sudah tercakup: rekonstruksi baris dari geometri, dari kolom
terdekat, dan dari teks; penyambungan nominal terpecah; interpretasi angka;
rekonsiliasi dengan total; ekstraksi toko, tanggal, dan metode bayar.

---

## 7. Temuan

### 7.1 T-01 — Nominal delapan digit tanpa pemisah ditolak

| Atribut | Isi |
| --- | --- |
| Bukti | `ReceiptParserAmountTest$RejectedAmounts.digitLimit` |
| Perilaku | `9999999` diterima, `10000000` mengembalikan `null` |
| Penyebab | Pola `^\d{1,7}$` membatasi nominal tanpa pemisah sampai tujuh digit |
| Dampak | Total struk Rp10.000.000 atau lebih yang dicetak tanpa titik ribuan tidak terbaca, sehingga total dihitung dari item |
| Tingkat | Rendah |
| Status | Sesuai desain. Struk umumnya mencetak pemisah ribuan, dan nominal bergrup seperti `12.500.000` tetap terbaca |

### 7.2 T-02 — Harga tunggal di bawah Rp1.000 dianggap bagian nama

| Atribut | Isi |
| --- | --- |
| Bukti | `ReceiptParserAmountTest$RowSplitting.singleSmallAmountStaysInName` |
| Perilaku | Baris `PLASTIK 500` menghasilkan nama `PLASTIK 500` tanpa angka |
| Penyebab | Aturan "bilangan bulat kecil yang berdiri sendiri lebih mungkin ukuran kemasan" di `splitRow` |
| Dampak | Struk berisi satu item seharga di bawah Rp1.000 tanpa pemisah ribuan tidak menghasilkan item |
| Tingkat | Rendah |
| Status | Sesuai desain. Aturan ini yang membuat `ROKOK MILD 16` dan `TELUR 1 KG` tidak terbaca sebagai harga |

### 7.3 T-03 — Kategori tak dikenal jatuh diam-diam ke `Lainnya`

| Atribut | Isi |
| --- | --- |
| Bukti | `SpendingAnalyticsTest$PerCategory.sumsItemTotals` |
| Perilaku | `categoryId` 99 dijumlahkan sebagai `Lainnya` tanpa peringatan |
| Dampak | Bila daftar kategori dan isi database bergeser, pengeluaran diam-diam menumpuk di `Lainnya` dan tidak ada sinyal untuk mendeteksinya |
| Tingkat | Sedang, dari sisi kemampuan observasi |
| Status | Sesuai desain. Perlu dipantau bila taksonomi berubah, karena riwayat proyek menunjukkan pernah ada tiga taksonomi yang tidak sinkron |

### 7.4 T-04 — Ambang prediksi berbeda dengan dokumen skenario pengujian

| Atribut | Isi |
| --- | --- |
| Bukti | `SpendingForecasterTest$MinimumData.thresholdIsThree` menegaskan `MIN_MONTHS = 3` |
| Perilaku | Prediksi baru tampil setelah tiga bulan berisi data |
| Ketidaksesuaian | Dokumen skenario pengujian (TS-014 dan TS-015) menyebut prediksi aktif dengan minimal dua titik data |
| Dampak | Pengujian black-box bisa tercatat gagal padahal implementasi konsisten dengan business rule BR-08 di kode |
| Tingkat | Sedang, pada tingkat dokumen |
| Rekomendasi | Samakan dokumen skenario menjadi tiga bulan, atau ubah `MIN_MONTHS` bila keputusan bisnisnya dua bulan |

### 7.5 Ringkasan temuan

| ID | Ringkasan | Tingkat | Status |
| --- | --- | --- | --- |
| T-01 | Nominal delapan digit tanpa pemisah ditolak | Rendah | Sesuai desain |
| T-02 | Harga tunggal di bawah Rp1.000 dianggap bagian nama | Rendah | Sesuai desain |
| T-03 | Kategori tak dikenal jatuh ke `Lainnya` tanpa peringatan | Sedang | Sesuai desain, perlu pemantauan |
| T-04 | Ambang prediksi 3 bulan vs 2 titik di dokumen skenario | Sedang | Perlu penyelarasan dokumen |

Tidak ada temuan yang membuat perhitungan salah pada data yang sah. Seluruh
temuan berada di batas cakupan atau di tingkat dokumen.

---

## 8. Kesimpulan dan keterbatasan

### 8.1 Kesimpulan

1. Seluruh 204 test case lulus tanpa kegagalan, mencakup lima modul logika inti.
2. Coverage baris keseluruhan 86,9% dan coverage cabang 74,9%. Tiga paket
   mencapai 100% baris: `util`, `forecast`, dan `forecast` cabang 92,9%.
3. Perilaku paling rawan sudah dikunci oleh test: batas rentang tanggal
   setengah terbuka, penggunaan `transactionDate` alih-alih `createdAt`, ambang
   tiga bulan prediksi, dan rekonsiliasi total struk dengan diskon.
4. Parser struk terbukti membaca struk Indomaret asli pada tiga bentuk keluaran
   OCR yang berbeda, termasuk saat nama produk dan angkanya terpisah jauh.
5. Empat temuan tercatat, semuanya berstatus sesuai desain atau berada di
   tingkat dokumen. Tidak ada kegagalan perhitungan pada data yang sah.

### 8.2 Keterbatasan

1. **Objek uji adalah port, bukan aplikasi.** Pengujian membuktikan algoritma,
   bukan integrasi aplikasi pada perangkat. Klaim "aplikasi bebas bug" tidak
   bisa ditarik dari laporan ini.
2. **Data uji terbatas pada dua merchant.** Fixture berasal dari struk
   Indomaret. Pola struk lain, misalnya struk tulis tangan atau struk dengan
   diskon per baris, belum tercakup.
3. **Coverage cabang parser 72,3%.** Jalur cadangan masih terbuka. Menutupnya
   memerlukan lebih banyak fixture nyata, bukan sekadar menambah variasi data
   sintetis.
4. **Metrik prediksi bersifat in-sample.** Model dinilai pada bulan yang sama
   dengan data latihnya. Dengan tiga sampai enam titik data, itu pilihan yang
   jujur, tetapi tidak sama dengan akurasi prediksi ke depan.
5. **Tidak ada pengujian performa.** Waktu eksekusi test bukan ukuran performa
   parser pada gambar beresolusi penuh.

---

## Lampiran A. Cara menjalankan ulang

```powershell
cd java-unit-test
.\mvnw.cmd test
```

Tanpa Maven terpasang, karena wrapper mengunduh Maven 3.9.9 sendiri. Hasil ada di:

- `target/surefire-reports/` untuk ringkasan per kelas
- `target/site/jacoco/index.html` untuk laporan coverage interaktif
- `target/site/jacoco/jacoco.csv` untuk data coverage mentah

## Lampiran B. Daftar lengkap test case

| No | Kelas test | Kelompok | Nama kasus | Status |
| --- | --- | --- | --- | --- |
| 1 | CategoryCatalogTest | CanonicalList | iconAndColorPresent | Lulus |
| 2 | CategoryCatalogTest | CanonicalList | idsAreSequential | Lulus |
| 3 | CategoryCatalogTest | CanonicalList | idsAreUnique | Lulus |
| 4 | CategoryCatalogTest | CanonicalList | lastIsFallback | Lulus |
| 5 | CategoryCatalogTest | CanonicalList | namesAreUnique | Lulus |
| 6 | CategoryCatalogTest | CanonicalList | nineCategories | Lulus |
| 7 | CategoryCatalogTest | IdToName | knownIds(int, String)[1] | Lulus |
| 8 | CategoryCatalogTest | IdToName | knownIds(int, String)[2] | Lulus |
| 9 | CategoryCatalogTest | IdToName | knownIds(int, String)[3] | Lulus |
| 10 | CategoryCatalogTest | IdToName | knownIds(int, String)[4] | Lulus |
| 11 | CategoryCatalogTest | IdToName | knownIds(int, String)[5] | Lulus |
| 12 | CategoryCatalogTest | IdToName | knownIds(int, String)[6] | Lulus |
| 13 | CategoryCatalogTest | IdToName | knownIds(int, String)[7] | Lulus |
| 14 | CategoryCatalogTest | IdToName | knownIds(int, String)[8] | Lulus |
| 15 | CategoryCatalogTest | IdToName | knownIds(int, String)[9] | Lulus |
| 16 | CategoryCatalogTest | IdToName | unknownIdFallsBack | Lulus |
| 17 | CategoryCatalogTest | NameToId | caseInsensitive | Lulus |
| 18 | CategoryCatalogTest | NameToId | fallbackNameMapsToFallbackId | Lulus |
| 19 | CategoryCatalogTest | NameToId | multiWordName | Lulus |
| 20 | CategoryCatalogTest | NameToId | roundTrip(int)[1] | Lulus |
| 21 | CategoryCatalogTest | NameToId | roundTrip(int)[2] | Lulus |
| 22 | CategoryCatalogTest | NameToId | roundTrip(int)[3] | Lulus |
| 23 | CategoryCatalogTest | NameToId | roundTrip(int)[4] | Lulus |
| 24 | CategoryCatalogTest | NameToId | roundTrip(int)[5] | Lulus |
| 25 | CategoryCatalogTest | NameToId | roundTrip(int)[6] | Lulus |
| 26 | CategoryCatalogTest | NameToId | roundTrip(int)[7] | Lulus |
| 27 | CategoryCatalogTest | NameToId | roundTrip(int)[8] | Lulus |
| 28 | CategoryCatalogTest | NameToId | roundTrip(int)[9] | Lulus |
| 29 | CategoryCatalogTest | NameToId | trimsWhitespace | Lulus |
| 30 | CategoryCatalogTest | NameToId | unknownNameFallsBack | Lulus |
| 31 | DateFormatterTest | DayComparison | dayOnlyDropsTime | Lulus |
| 32 | DateFormatterTest | DayComparison | differentDay | Lulus |
| 33 | DateFormatterTest | DayComparison | sameDayIgnoresTime | Lulus |
| 34 | DateFormatterTest | IndonesianMonthNames | augustIsNotEnglish | Lulus |
| 35 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[10] | Lulus |
| 36 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[11] | Lulus |
| 37 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[12] | Lulus |
| 38 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[1] | Lulus |
| 39 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[2] | Lulus |
| 40 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[3] | Lulus |
| 41 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[4] | Lulus |
| 42 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[5] | Lulus |
| 43 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[6] | Lulus |
| 44 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[7] | Lulus |
| 45 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[8] | Lulus |
| 46 | DateFormatterTest | IndonesianMonthNames | monthAbbreviations(int, String)[9] | Lulus |
| 47 | DateFormatterTest | IndonesianMonthNames | octoberIsNotEnglish | Lulus |
| 48 | DateFormatterTest | PaddingRules | dayBoundary | Lulus |
| 49 | DateFormatterTest | PaddingRules | dayHasNoLeadingZero | Lulus |
| 50 | DateFormatterTest | PaddingRules | dayWithTwoDigits | Lulus |
| 51 | DateFormatterTest | PaddingRules | endOfDay | Lulus |
| 52 | DateFormatterTest | PaddingRules | midnight | Lulus |
| 53 | DateFormatterTest | PaddingRules | timeIsZeroPadded | Lulus |
| 54 | RupiahFormatterTest | BoundaryValues | transitionFromSixToSevenDigits | Lulus |
| 55 | RupiahFormatterTest | BoundaryValues | transitionFromThreeToFourDigits | Lulus |
| 56 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[10] | Lulus |
| 57 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[11] | Lulus |
| 58 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[12] | Lulus |
| 59 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[13] | Lulus |
| 60 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[14] | Lulus |
| 61 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[15] | Lulus |
| 62 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[1] | Lulus |
| 63 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[2] | Lulus |
| 64 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[3] | Lulus |
| 65 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[4] | Lulus |
| 66 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[5] | Lulus |
| 67 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[6] | Lulus |
| 68 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[7] | Lulus |
| 69 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[8] | Lulus |
| 70 | RupiahFormatterTest | EquivalencePartitioning | positiveValues(long, String)[9] | Lulus |
| 71 | RupiahFormatterTest | NegativeValues | groupingStillApplied | Lulus |
| 72 | RupiahFormatterTest | NegativeValues | minusBeforeCurrencySymbol | Lulus |
| 73 | RupiahFormatterTest | NegativeValues | negativeOne | Lulus |
| 74 | RupiahFormatterTest | NegativeValues | zeroIsNotNegative | Lulus |
| 75 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[1] | Lulus |
| 76 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[2] | Lulus |
| 77 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[3] | Lulus |
| 78 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[4] | Lulus |
| 79 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[5] | Lulus |
| 80 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[6] | Lulus |
| 81 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[7] | Lulus |
| 82 | RupiahFormatterTest | Properties | dotCountFollowsDigitCount(long)[8] | Lulus |
| 83 | SpendingAnalyticsTest | HalfOpenRange | excludesBeforeRange | Lulus |
| 84 | SpendingAnalyticsTest | HalfOpenRange | excludesUpperBound | Lulus |
| 85 | SpendingAnalyticsTest | HalfOpenRange | includesFirstInstant | Lulus |
| 86 | SpendingAnalyticsTest | HalfOpenRange | includesLastSecond | Lulus |
| 87 | SpendingAnalyticsTest | HalfOpenRange | lastMomentOfMonth | Lulus |
| 88 | SpendingAnalyticsTest | MonthArithmetic | addMonthsBackwardAcrossYear | Lulus |
| 89 | SpendingAnalyticsTest | MonthArithmetic | addMonthsForwardAcrossYear | Lulus |
| 90 | SpendingAnalyticsTest | MonthArithmetic | addMonthsNormalisesDay | Lulus |
| 91 | SpendingAnalyticsTest | MonthArithmetic | addTwelveMonths | Lulus |
| 92 | SpendingAnalyticsTest | MonthArithmetic | addZeroMonths | Lulus |
| 93 | SpendingAnalyticsTest | MonthArithmetic | monthStart | Lulus |
| 94 | SpendingAnalyticsTest | MonthlySeries | allZeroWithoutData | Lulus |
| 95 | SpendingAnalyticsTest | MonthlySeries | configurableLength | Lulus |
| 96 | SpendingAnalyticsTest | MonthlySeries | usesTransactionDateAndZeroFills | Lulus |
| 97 | SpendingAnalyticsTest | PerCategory | absentCategoryIsNotPresent | Lulus |
| 98 | SpendingAnalyticsTest | PerCategory | breakdownMatchesItemSum | Lulus |
| 99 | SpendingAnalyticsTest | PerCategory | filtersByRange | Lulus |
| 100 | SpendingAnalyticsTest | PerCategory | sumsItemTotals | Lulus |
| 101 | SpendingAnalyticsTest | TotalsAndCounts | countBetween | Lulus |
| 102 | SpendingAnalyticsTest | TotalsAndCounts | emptyList | Lulus |
| 103 | SpendingAnalyticsTest | TotalsAndCounts | emptyRange | Lulus |
| 104 | SpendingAnalyticsTest | TotalsAndCounts | totalBetween | Lulus |
| 105 | SpendingAnalyticsTest | TrimLeadingEmpty | dropsLeadingEmptyMonths | Lulus |
| 106 | SpendingAnalyticsTest | TrimLeadingEmpty | emptyWhenAllZero | Lulus |
| 107 | SpendingAnalyticsTest | TrimLeadingEmpty | keepsInteriorGaps | Lulus |
| 108 | SpendingForecasterTest | MathematicalEdges | flatHistory | Lulus |
| 109 | SpendingForecasterTest | MathematicalEdges | insufficientKeepsLabels | Lulus |
| 110 | SpendingForecasterTest | MathematicalEdges | negativePredictionIsClampedToZero | Lulus |
| 111 | SpendingForecasterTest | MathematicalEdges | nullWhenLastMonthIsZero | Lulus |
| 112 | SpendingForecasterTest | MathematicalEdges | nullWithoutActualData | Lulus |
| 113 | SpendingForecasterTest | MinimumData | exactlyThreeMonths | Lulus |
| 114 | SpendingForecasterTest | MinimumData | oneMonth | Lulus |
| 115 | SpendingForecasterTest | MinimumData | thresholdIsThree | Lulus |
| 116 | SpendingForecasterTest | MinimumData | twoMonths | Lulus |
| 117 | SpendingForecasterTest | MinimumData | zeroMonths | Lulus |
| 118 | SpendingForecasterTest | MonthLabels | label | Lulus |
| 119 | SpendingForecasterTest | MonthLabels | nextLabel | Lulus |
| 120 | SpendingForecasterTest | MonthLabels | nextLabelWrapsDecember | Lulus |
| 121 | SpendingForecasterTest | NoisyTrend | mae | Lulus |
| 122 | SpendingForecasterTest | NoisyTrend | prediction | Lulus |
| 123 | SpendingForecasterTest | NoisyTrend | rSquared | Lulus |
| 124 | SpendingForecasterTest | NoisyTrend | rmse | Lulus |
| 125 | SpendingForecasterTest | NoisyTrend | rmseAtLeastMae | Lulus |
| 126 | SpendingForecasterTest | PerfectLinearTrend | changeFromLastMonth | Lulus |
| 127 | SpendingForecasterTest | PerfectLinearTrend | fittedAlignsWithActual | Lulus |
| 128 | SpendingForecasterTest | PerfectLinearTrend | labels | Lulus |
| 129 | SpendingForecasterTest | PerfectLinearTrend | perfectRSquared | Lulus |
| 130 | SpendingForecasterTest | PerfectLinearTrend | prediction | Lulus |
| 131 | SpendingForecasterTest | PerfectLinearTrend | slope | Lulus |
| 132 | SpendingForecasterTest | PerfectLinearTrend | zeroError | Lulus |
| 133 | SpendingForecasterTest | ResultShape | insufficientResultIsZeroed | Lulus |
| 134 | SpendingForecasterTest | ResultShape | sampleCount | Lulus |
| 135 | ReceiptParserAmountTest | MultiplierExpansion | atPrice | Lulus |
| 136 | ReceiptParserAmountTest | MultiplierExpansion | letterOne | Lulus |
| 137 | ReceiptParserAmountTest | MultiplierExpansion | plainToken | Lulus |
| 138 | ReceiptParserAmountTest | MultiplierExpansion | prefix | Lulus |
| 139 | ReceiptParserAmountTest | MultiplierExpansion | quantityAndPrice | Lulus |
| 140 | ReceiptParserAmountTest | MultiplierExpansion | suffix | Lulus |
| 141 | ReceiptParserAmountTest | RejectedAmounts | digitLimit | Lulus |
| 142 | ReceiptParserAmountTest | RejectedAmounts | queueNumber | Lulus |
| 143 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[1] | Lulus |
| 144 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[2] | Lulus |
| 145 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[3] | Lulus |
| 146 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[4] | Lulus |
| 147 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[5] | Lulus |
| 148 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[6] | Lulus |
| 149 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[7] | Lulus |
| 150 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[8] | Lulus |
| 151 | ReceiptParserAmountTest | RejectedAmounts | returnsNull(String)[9] | Lulus |
| 152 | ReceiptParserAmountTest | RowSplitting | attachedQuantityAndPrice | Lulus |
| 153 | ReceiptParserAmountTest | RowSplitting | discountRow | Lulus |
| 154 | ReceiptParserAmountTest | RowSplitting | multiplierOnlyRow | Lulus |
| 155 | ReceiptParserAmountTest | RowSplitting | packSizeStaysInName | Lulus |
| 156 | ReceiptParserAmountTest | RowSplitting | partialNameWithMultiplierRow | Lulus |
| 157 | ReceiptParserAmountTest | RowSplitting | regularItemRow | Lulus |
| 158 | ReceiptParserAmountTest | RowSplitting | singleSmallAmountStaysInName | Lulus |
| 159 | ReceiptParserAmountTest | RowSplitting | totalRow | Lulus |
| 160 | ReceiptParserAmountTest | SplitAmountJoining | dotStartsNewToken | Lulus |
| 161 | ReceiptParserAmountTest | SplitAmountJoining | isolatedSeparator | Lulus |
| 162 | ReceiptParserAmountTest | SplitAmountJoining | parenthesisedDiscount | Lulus |
| 163 | ReceiptParserAmountTest | SplitAmountJoining | shortThousands | Lulus |
| 164 | ReceiptParserAmountTest | SplitAmountJoining | thousandsWithComma | Lulus |
| 165 | ReceiptParserAmountTest | SplitAmountJoining | unpairedToken | Lulus |
| 166 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[10] | Lulus |
| 167 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[11] | Lulus |
| 168 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[12] | Lulus |
| 169 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[13] | Lulus |
| 170 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[14] | Lulus |
| 171 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[1] | Lulus |
| 172 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[2] | Lulus |
| 173 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[3] | Lulus |
| 174 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[4] | Lulus |
| 175 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[5] | Lulus |
| 176 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[6] | Lulus |
| 177 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[7] | Lulus |
| 178 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[8] | Lulus |
| 179 | ReceiptParserAmountTest | ValidAmounts | parsesToInteger(String, int)[9] | Lulus |
| 180 | ReceiptParserFixtureTest | ColumnBlockOrder | pairsNamesAndNumbersFromGeometry | Lulus |
| 181 | ReceiptParserFixtureTest | ColumnSplitRows | extractsEveryItem | Lulus |
| 182 | ReceiptParserFixtureTest | ColumnSplitRows | usesPrintedTotal | Lulus |
| 183 | ReceiptParserFixtureTest | DateFormats | acceptsDottedDate | Lulus |
| 184 | ReceiptParserFixtureTest | DateFormats | acceptsSlashDate | Lulus |
| 185 | ReceiptParserFixtureTest | DateFormats | doesNotReadAmountAsDate | Lulus |
| 186 | ReceiptParserFixtureTest | DateFormats | ignoresNoiseLines | Lulus |
| 187 | ReceiptParserFixtureTest | EmptyAndUninformative | emptyInput | Lulus |
| 188 | ReceiptParserFixtureTest | EmptyAndUninformative | storeFallback | Lulus |
| 189 | ReceiptParserFixtureTest | EmptyAndUninformative | totalComputedFromItems | Lulus |
| 190 | ReceiptParserFixtureTest | OcrDamageRepair | joinsAmountsSplitAtThousandsSeparator | Lulus |
| 191 | ReceiptParserFixtureTest | OcrDamageRepair | joinsLineTotalSplitAcrossTwoTokens | Lulus |
| 192 | ReceiptParserFixtureTest | OcrDamageRepair | recognisesMangledMerchantName | Lulus |
| 193 | ReceiptParserFixtureTest | RaggedColumns | attachesNumbersByVerticalProximity | Lulus |
| 194 | ReceiptParserFixtureTest | SingleLineRows | extractsEveryItem | Lulus |
| 195 | ReceiptParserFixtureTest | SingleLineRows | ignoresSummaryAndMetadata | Lulus |
| 196 | ReceiptParserFixtureTest | SingleLineRows | prefersFooterMerchant | Lulus |
| 197 | ReceiptParserFixtureTest | SingleLineRows | readsDottedDateAndColonTime | Lulus |
| 198 | ReceiptParserFixtureTest | SingleLineRows | reconcilesWithPrintedTotal | Lulus |
| 199 | ReceiptParserFixtureTest | SingleLineRows | usesPrintedTotal | Lulus |
| 200 | ReceiptParserFixtureTest | TableGeometry | assignsEachPriceToRightItem | Lulus |
| 201 | ReceiptParserFixtureTest | TableGeometry | geometryWithoutLayoutFallsBackToText | Lulus |
| 202 | ReceiptParserFixtureTest | TableGeometry | labelAndAmountOnSeparateLines | Lulus |
| 203 | ReceiptParserFixtureTest | TableGeometry | readsPrintedTotalAndPayment | Lulus |
| 204 | ReceiptParserFixtureTest | TableGeometry | reconcilesThroughDiscounts | Lulus |

## Lampiran C. Berkas keluaran

| Berkas | Isi |
| --- | --- |
| `java-unit-test/pom.xml` | Konfigurasi Maven, JUnit 5, Surefire, JaCoCo |
| `java-unit-test/src/main/java/` | 15 kelas sumber hasil port |
| `java-unit-test/src/test/java/` | 7 kelas test dan 1 kelas fixture |
| `java-unit-test/README.md` | Cara menjalankan dan pemetaan modul |
| `java-unit-test/target/site/jacoco/` | Laporan coverage JaCoCo |
| `Document/Laporan_Pengujian_Unit_Java_Kelompok_1.docx` | Dokumen laporan ini |
| `java-unit-test/LAPORAN_PENGUJIAN.md` | Sumber teks laporan ini |
