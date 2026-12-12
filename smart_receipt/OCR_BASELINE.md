# Baseline akurasi OCR — pemulihan dari `7fb4809`

Diukur pada **23 November 2026**, sebelum perbaikan apa pun ditulis (Task 7 dari
rencana `docs/superpowers/plans/2026-11-23-ocr-rebuild.md`). Angka ini adalah
pembanding resmi untuk setiap fase berikutnya: perbaikan yang menurunkan salah
satu angka di bawah pada set yang sama **dibatalkan**.

## Perangkat dan versi

| | |
|---|---|
| Emulator | `campus_pixel` (emulator-5554), arm64-v8a, API 36 (`ro.build.version.sdk`), google_apis_playstore |
| ML Kit | `google_mlkit_text_recognition` sesuai `pubspec.lock` (Latin, ter-bundle) |
| Perintah | `flutter test integration_test/<set>_test.dart -d emulator-5554 --dart-define=OCR_HARNESS_URL=http://10.0.2.2:8765` |
| Aset | set di-serve dari host lewat `python3 -m http.server 8765` (device melihat `10.0.2.2:8765`) |

## Hasil baseline

| Set | Item name recall | Item count exact | Total exact | CER | WER |
|---|---|---|---|---|---|
| dev (10) | 34/51 (66,7%) | 7/10 | 9/10 | 13,5% (91/674) | 23,9% (37/155) |
| heldout A (10, unseen) | 26/31 (83,9%) | 8/10 | 9/10 | 9,6% (38/394) | 20,5% (17/83) |
| heldout B (10, unseen) | 23/29 (79,3%) | 8/10 | 10/10 | 24,2% (80/331) | 35,9% (28/78) |
| heldout C (10, unseen) | 26/31 (83,9%) | 6/10 | 9/10 | 15,0% (55/367) | 34,2% (26/76) |
| heldout D (10, measured once) | 31/45 (68,9%) | 8/10 | 8/10 | 17,6% (96/544) | 33,6% (41/122) |

Agregat item recall dev + A–D (set E **belum** diukur): **140/187 (74,9%)**.
Count exact total: 37/50. Total
exact: 45/50.

## Validasi pemulihan terhadap angka historis

Angka historis dari `OCR_TESTING.md` versi `7fb4809` diukur pada set D:

| Metrik (set D) | Historis | Baseline ini | Selisih |
|---|---|---|---|
| CER | 18,2% | 17,6% | −0,6 pp ✅ (toleransi ±3 pp) |
| WER | 35,2% | 33,6% | −1,6 pp ✅ |
| Item found | 30/45 (66,7%) | 31/45 (68,9%) | +1 item ✅ |
| Exact item count | 7/10 | 8/10 | +1 ✅ |
| Exact total | 8/10 | 8/10 | 0 ✅ |

Pemulihan dinyatakan **setara** dengan kode asli; selisih kecil konsisten dengan
perbedaan versi ML Kit/emulator, dan semuanya berpihak sedikit lebih baik.

## Distribusi `parsed.source` per struk (bahan diagnosis Fase 2)

Diambil dari log per-struk harness, dihitung dengan `grep -o "source     : …" | uniq -c`:

| Set | geometri | kolom | kolom−1 | kolom−2 | kolom1 | kolom2 | teks |
|---|---|---|---|---|---|---|---|
| dev | 5 | 3 | – | – | 1 | – | – |
| A | 8 | 1 | – | – | – | – | 1 |
| B | 10 | – | – | – | – | – | – |
| C | 7 | 1 | 1 | 1 | – | – | 1 |
| D | 8 | 1 | – | – | – | 1 | – |

`kolom±N` (pelurusan tambahan) menang di 4 dari 50 struk — jalur itu hidup,
tapi jarang menjadi pemenang.

## Struk dengan `item count` meleset (masukan diagnosis Task 9)

Diekstrak dari log mentah (`/tmp/ocr_dev.log`, `/tmp/ocr_heldout.log`,
`/tmp/ocr_heldout_b.log`, `/tmp/ocr_heldout_c.log`, `/tmp/ocr_heldout_d.log`),
blok per-struk `--- <nama>` dengan status `MISMATCH`:

| Set | Struk | count | Item yang hilang menurut ground truth |
|---|---|---|---|
| dev | cord_02 | 1/3 | ICE BLACKCOFFE, AVOCADO COFFEE, CHIKEN KATSU FF |
| dev | cord_04 | 1/2 | BLUS WANITA, SHOPPING BAG |
| dev | cord_05 | 1/2 | BASO KUAH, A.MINERAL GELAS |
| A | val_03 | 2/3 | WHITE CHOCO BANANA SPREAD |
| A | val_10 | 4/5 | F.Wngr GES-HC |
| B | valb_03 | 1/2 | 6001-Plastic Bag Small |
| B | valb_09 | 1/2 | Chocochip & Walnut, Plastic Bag Small |
| C | valc_05 | 0/2 | SAYAP, PAHA BAWAH |
| C | valc_06 | 3/2 | (justru **lebih banyak** 1 item — over-extraction) |
| C | valc_07 | 1/2 | (item kedua tidak dikenali sebagai hilang — lihat log) |
| C | valc_08 | 5/4 | Mineral Water |
| D | vald_05 | 9/11 | 10 nama hilang, sebagian duplikat antar-item (GONG GIBAB, CHULPAN CHEESE DAK GALBI, dll.) |
| D | vald_10 | 8/9 | XLB Org Pork 10x, Sicito Babi, DF Fish Fillet Garlc, Siew Mai |

Rekap: 13 struk count meleset dari 50. Perhatikan bahwa `valc_06` justru
menghasilkan item lebih banyak dari ground truth — tidak semua kegagalan adalah
"item hilang".
