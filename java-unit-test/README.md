# Smart Receipt — Unit Test Java

Port Java dari logika inti Smart Receipt beserta unit test JUnit 5. Kode Dart di
`../smart_receipt` tetap menjadi acuan perilaku; kelas di sini adalah
implementasi kedua yang dibuktikan berperilaku sama lewat test.

## Menjalankan

Tidak perlu memasang Maven. Wrapper sudah disertakan dan akan mengunduh Maven
3.9.9 pada eksekusi pertama.

```powershell
# PowerShell / cmd
.\mvnw.cmd test

# Git Bash / Linux / macOS
./mvnw test
```

Yang dibutuhkan hanya JDK 17 atau lebih baru di `JAVA_HOME` atau `PATH`.

Hasil:

- Ringkasan test: `target/surefire-reports/`
- Laporan coverage JaCoCo: `target/site/jacoco/index.html`
- Data mentah coverage: `target/site/jacoco/jacoco.csv` dan `jacoco.xml`

## Angka terakhir

| Ukuran | Nilai |
| --- | --- |
| Test case | 204 |
| Gagal / error | 0 / 0 |
| Waktu eksekusi test | 2,98 detik |
| Coverage baris | 86,9% (929 / 1069) |
| Coverage cabang | 74,9% (511 / 682) |

## Struktur

```
src/main/java/id/ac/polinema/smartreceipt/
├── model/      Receipt, TransactionItem, MonthlyTotal, AppCategory
├── util/       RupiahFormatter, DateFormatter, CategoryCatalog
├── analytics/  SpendingAnalytics
├── forecast/   SpendingForecaster, ForecastResult
└── ocr/        ReceiptParser, ParsedReceipt, ParsedItem, OcrLine, OcrRawResult

src/test/java/id/ac/polinema/smartreceipt/
├── TestFixtures.java
├── util/       RupiahFormatterTest, DateFormatterTest, CategoryCatalogTest
├── analytics/  SpendingAnalyticsTest
├── forecast/   SpendingForecasterTest
└── ocr/        ReceiptParserAmountTest, ReceiptParserFixtureTest
```

## Pemetaan ke kode Dart

| Sumber Dart | Kelas Java |
| --- | --- |
| `lib/models/models.dart` | `util/RupiahFormatter`, `util/DateFormatter` |
| `lib/models/categories.dart` | `util/CategoryCatalog`, `model/AppCategory` |
| `lib/models/receipt_model.dart` | `model/Receipt`, `model/TransactionItem`, `model/MonthlyTotal` |
| `lib/services/spending_analytics.dart` | `analytics/SpendingAnalytics` |
| `lib/services/spending_forecaster.dart` | `forecast/SpendingForecaster`, `forecast/ForecastResult` |
| `lib/ocr/receipt_parser.dart` | `ocr/ReceiptParser`, `ocr/ParsedReceipt`, `ocr/ParsedItem` |
| `lib/ocr/ocr_raw_text.dart` | `ocr/OcrLine`, `ocr/OcrRawResult` |

## Cakupan yang tidak diporting

Lapisan UI Flutter, akses SQLite, inference model TF-Lite, dan platform channel
kamera tidak punya padanan di sini. Semuanya bergantung pada framework atau
perangkat, sehingga bukan objek unit test Java.

## Laporan

Laporan hasil pengujian ada di `../Document/Laporan_Pengujian_Unit_Java_Kelompok_1.docx`,
dengan sumber teks di `LAPORAN_PENGUJIAN.md`.
