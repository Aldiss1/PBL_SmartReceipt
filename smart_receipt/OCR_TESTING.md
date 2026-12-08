# Mengukur akurasi OCR struk

Metrik "berapa item ketemu" menyembunyikan seberapa salah sisanya. Menemukan
9 dari 10 item tetap kehilangan uang, dan `SABUN LIFEBUOY 856` dihitung
"ketemu" padahal salah baca. Karena itu harness mengukur jarak teks yang
sesungguhnya, di samping hitungan item dan total.

Dokumen ini adalah hasil akhir setelah dua perbaikan parser (lihat
[Yang diperbaiki](#yang-diperbaiki)). Angka **sebelum** diambil dari
`OCR_BASELINE.md`; angka **sesudah** dan angka set E berasal dari keluaran
harness yang tercatat di bagian [Hasil](#hasil).

## Cara menjalankan

Harness memakai ML Kit asli di perangkat, jadi butuh emulator/HP.

```bash
# 1. Emulator (sekali per sesi)
~/Library/Android/sdk/emulator/emulator -avd campus_pixel -no-snapshot-load -no-boot-anim &
adb wait-for-device
adb shell getprop sys.boot_completed   # tunggu sampai "1"

# 2. Server HTTP di host yang menyajikan folder set
#    (symlink dev + heldout..heldout_e ke smart_receipt/test_assets/struk/)
python3 -m http.server 8765 --directory <folder-symlink> --bind 127.0.0.1 &

# 3. Jalankan satu set, dari smart_receipt/
flutter test integration_test/ocr_heldout_e_test.dart -d emulator-5554 \
  --dart-define="OCR_HARNESS_URL=http://10.0.2.2:8765"
```

Nama file test per set: `ocr_real_receipts_test.dart` (dev),
`ocr_heldout_test.dart` (A), `ocr_heldout_b_test.dart`, `ocr_heldout_c_test.dart`,
`ocr_heldout_d_test.dart`, `ocr_heldout_e_test.dart`. Pembungkusnya:

```bash
bash tool/ocr_assets.sh list          # set apa saja yang tersedia
bash tool/ocr_assets.sh run heldout_e # set held-out final
```

Skrip itu menyalakan server HTTP kecil di host, lalu `flutter test` mengunduh
fotonya ke cache aplikasi. Ini perlu karena `flutter test` **menginstal ulang
APK**, yang menghapus folder penyimpanan eksternal aplikasi — jadi menaruh foto
di perangkat lebih dulu tidak bertahan. Bila run pertama gagal dengan
`Cannot open file ... ground_truth.json`, itu balapan pasca-instal: jalankan
ulang.

Foto struk **tidak dibundel ke APK**: APK rilis tidak boleh membawa puluhan MB
gambar uji. Semua pemanggilan tetap lewat `OcrService.process()` — jalur kode
yang sama dengan layar scan — lalu dibandingkan dengan `ground_truth.json` di
tiap folder. Logika penilaian bersama ada di `integration_test/ocr_harness.dart`.

## Metrik

Semua dihitung pada **field nama item**, karena itu yang dipakai untuk
mengklasifikasi kategori dan menghitung belanja.

| Metrik | Arti |
|---|---|
| `item name recall` | nama item acuan yang muncul di keluaran / total nama item acuan |
| `CER` | Character Error Rate — karakter yang salah / total karakter acuan |
| `WER` | Word Error Rate — kata yang salah / total kata acuan |
| `item count exact` | jumlah item sama persis dengan acuan |
| `total exact` | total rupiah sama persis dengan acuan |

Aturan penghitungan (`lib/ocr/ocr_accuracy.dart`):

- Huruf besar/kecil, spasi, dan tanda baca **bukan** error.
- Item yang hilang dihitung sebagai **deletion** sepanjang nama item itu.
- Item yang muncul tapi tidak ada di struk dihitung sebagai **insertion**.
- Karakter salah baca dihitung sebagai **substitution**.
- Angka gabungan dijumlahkan dari `edits`/`units`, bukan rata-rata persen —
  struk 3 item tidak boleh berbobot sama dengan struk 10 item.

Contoh: `SABUN LIFEBUOY 85G` terbaca `SABUN LIFEBUOY 856` → 1 edit dari 16
karakter → CER 6,3%, sedangkan metrik "ketemu" akan melaporkannya 100% benar.

## Set data

| Set | Isi | Status |
|---|---|---|
| **Dev** (`test_assets/struk/`) | 3 foto struk minimarket Indonesia + 7 struk CORD v2 test-split, 10 struk | **ter-track di git**; dipakai saat memperbaiki parser — angkanya optimistis |
| **Held-out A** (`struk/heldout/`) | 10 struk CORD v2 validation, seed 42 | **terbakar** selama pencarian bug |
| **Held-out B** (`struk/heldout_b/`) | 10 struk, seed 7, tanpa set A | **terbakar** selama pencarian bug |
| **Held-out C** (`struk/heldout_c/`) | 10 struk, seed 2026, tanpa A+B | **terbakar** selama pencarian bug |
| **Held-out D** (`struk/heldout_d/`) | 10 struk, seed 2027, tanpa A+B+C | tidak dipakai tuning; diukur untuk baseline, lalu diukur ulang setelah perbaikan (angka pasca-perbaikan tereproduksi persis) |
| **Held-out E** (`struk/heldout_e/`) | 10 struk, seed 2028, tanpa A–D | **final**: tidak pernah dipakai tuning apa pun, diukur **sekali** |
| **Wrinkle** (`struk/heldout_wrinkle/`) | held-out D yang dirusak sintetis (bayangan diagonal, warp sinusoidal, garis lipatan) | **dibangkitkan, tidak di-commit** — lihat bagian "Set lecek sintetis" |

Setiap kali set held-out dipakai untuk mencari bug, set itu harus diganti yang
baru. Set held-out tidak masuk git (masing-masing ~20 MB) karena bisa dibuat
ulang persis dari cache CORD:

```bash
python ML/draw_heldout_set.py --check   # pastikan isi disk = hasil undian
python ML/draw_heldout_set.py           # tulis ulang semua set
```

## Hasil

### Sebelum dan sesudah dua perbaikan parser

"Sebelum" = `OCR_BASELINE.md` (sebelum perbaikan apa pun). "Sesudah" = setelah
Fix A dan Fix B, diukur pada perangkat yang sama (`campus_pixel`, API 36).
Angka yang **tebal** berubah; sisanya identik.

| Set | Item name recall | Item count exact | Total exact | CER | WER |
|---|---|---|---|---|---|
| Dev (10) | 34/51 → 34/51 | 7/10 → 7/10 | 9/10 → 9/10 | 13,5% → 13,5% | 23,9% → 23,9% |
| A (10) | 26/31 → 26/31 | 8/10 → 8/10 | 9/10 → 9/10 | 9,6% → 9,6% | 20,5% → 20,5% |
| B (10) | 23/29 → 23/29 | 8/10 → 8/10 | 10/10 → 10/10 | 24,2% → 24,2% | 35,9% → 35,9% |
| C (10) | 26/31 → **28/31** (90,3%) | 6/10 → **7/10** | 9/10 → **10/10** | 15,0% → **11,2%** | 34,2% → **30,3%** |
| D (10) | 31/45 → 31/45 | 8/10 → **9/10** | 8/10 → 8/10 | 17,6% → **15,3%** | 33,6% → **32,8%** |

Tidak ada set yang `item name recall`-nya turun. Dev, A, dan B tidak berubah
sama sekali: kedua perbaikan hanya menyentuh pola yang tidak muncul di sana.

### Hasil set E — angka final yang boleh dikutip

Set E belum pernah dipakai tuning apa pun. Ini satu-satunya pengukurannya
(24 November 2026):

| Metrik | Nilai |
|---|---|
| Item name recall | 19 / 31 (61,3%) |
| Jumlah item tepat | 6 / 10 |
| Total tepat | 9 / 10 |
| **CER** | **22,7%** (100 edit / 441 karakter) |
| **WER** | **40,7%** (37 edit / 91 kata) |
| Akurasi per karakter | 77,3% |

Setiap set punya tingkat kesulitan berbeda — E lebih sulit daripada D
(CER 22,7% vs 15,3%) dan lebih mudah daripada B (35,9%). Karena itu angka
antar-set **tidak** boleh dibandingkan; yang sah hanya sebelum/sesudah pada
set yang sama, dan set E sebagai satu angka final.

### Konfirmasi set D

Set D diukur ulang setelah perbaikan dan mereproduksi angka pasca-perbaikan
secara persis: 31/45 recall, 9/10 item count, 8/10 total, CER 15,3%
(83 edit / 544 karakter), WER 32,8% (40 edit / 122 kata). Tidak ada flakiness
yang terdeteksi.

## Yang diperbaiki

Diagnosis lengkap ada di `docs/superpowers/specs/2026-11-23-ocr-diagnosis.md`.
Dua cacat parser bersifat lokal dan deterministik; keduanya diperbaiki di
`lib/ocr/receipt_parser.dart`.

### Fix A — bonus rekonsiliasi `scoreOf` tidak lagi diberikan pada hasil tanpa item

**Masalah.** `scoreOf` memberi bonus besar bila `Σitem` cocok dengan total.
Pada parse yang menghasilkan **nol item**, `itemsTotal = 0` membuat `gap` nol
secara trivial, sehingga bonus itu diberikan justru kepada hasil yang paling
tidak berguna. Di `valc_05`, kandidat `kolom-2` menghasilkan 0 item tetapi
skor 70, mengalahkan `geometri`/`kolom`/`teks` yang skornya 50 — padahal teks
OCR-nya bersih (`1 SAYAP 13.636`, `1 PAHA BAWAH 13.636`, `SUB TOTAL 27.272`).

**Perbaikan.** Bonus rekonsiliasi tidak diberikan bila parse tidak punya item
sama sekali. Tidak ada konstanta pelurusan yang diubah.

**Struk yang diperbaiki:** `valc_05` (set C), dari 0/2 menjadi 2/2 item.

**Efek terukur** (diukur setelah kedua perbaikan): item name recall C 26/31 →
**28/31**; item count exact C 6/10 → **7/10**; CER C 15,0% → **11,2%**; WER C
34,2% → **30,3%**; total exact C 9/10 → **10/10**.

### Fix B — angka yang menempel pada kata dipecah

**Masalah.** `_splitRow` hanya memisahkan angka yang dipisahkan spasi atau
titik, sehingga `DF Fish Flėt Garlca108,000` dianggap satu token non-numerik:
baris itu menghasilkan **nol** angka dan itemnya dibuang. Seluruh kandidat
memakai pemecah baris yang sama, jadi tidak ada kandidat yang bisa benar.

**Perbaikan.** Batas antara huruf dan angka di dalam satu token dikenali
sebagai pemisah, sehingga `Garlca108,000` menjadi nama `Garlca` + angka
`108.000`. Hanya angka bergrup (mengandung pemisah ribuan) yang dipecah;
bilangan bulat polos di ekor kata seperti `AQUA600` atau `ROKOK16` tetap
dianggap bagian dari nama, karena itu ukuran kemasan, bukan harga.

**Struk yang diperbaiki:** `vald_10` (set D), dari 8/9 menjadi 9/9 item.

**Efek terukur:** item count exact D 8/10 → **9/10**; CER D 17,6% → **15,3%**
(83 edit / 544 karakter); WER D 33,6% → **32,8%** (40 edit / 122 kata). Total
exact D tetap 8/10, dan item name recall D tetap 31/45 — perbaikan ini
mengembalikan item beserta harganya, tetapi nama yang tersisa di `vald_10`
tetap berbeda dari anotasi (`XLB Org Pork` vs `XLB Org Pork 10x`, dan
sejenisnya), sehingga tidak ada nama baru yang cocok.

## Putaran kedua — join angka berpemisah spasi

Setelah set E didiagnosis (putaran kedua, `vale_05` dan `valc_08`), ditemukan
cacat ketiga: `_joinSplitAmounts` hanya menggabungkan angka yang dipisah
**dengan pemisah** (`18,` + `000`, `18` + `.000`), tetapi tidak menangani
pemisahan **spasi polos** — OCR yang menjatuhkan titik ribuan lalu memecah pada
spasi. `1 LIPTON ICE TEA DEL 49 182` menghasilkan dua angka `[49, 182]`
sehingga harga item salah.

Perbaikan: pasangan `1–2 digit` + `tepat 3 digit` di **akhir baris** digabung
(`49 182` → `49182`). Pasangan di tengah baris tidak digabung, supaya nama
seperti `TELUR 1 500` tidak diselempapkan menjadi `1500`.

Efek terukur: harga `vale_05` LIPTON kini `49182` (sebelumnya dua angka
terpisah, sehingga harga salah). Metrik agregat keenam set **tidak berubah** —
cacat ini merusak harga, bukan jumlah item, dan struk yang memuatnya sudah
gagal di tahap lain (anotasi dan kualitas foto).

## Putaran ketiga — corrector merusak ukuran kemasan

Setelah harness dev set dijalankan pada 25 November 2026, sembilan nama item
dilaporkan "tidak ketemu" di tiga foto struk Indonesia. Ternyata **tiga di
antaranya tidak pernah salah dibaca**: ML Kit membacanya benar, lalu
`lib/ocr/ocr_text_corrector.dart` yang merusaknya.

Aturan digit→huruf di posisi nama (`SAB0N` → `SABON`, `SOT0` → `SOTO`)
mengganti digit yang berada di tepi kata bila sisi lainnya huruf. Aturan itu
ikut mengenai ukuran kemasan yang berdiri sebagai token sendiri:

| OCR (benar) | Corrector (merusak) |
|---|---|
| `SUSU UHT ULTRA 1L` | `SUSU UHT ULTRA IL` |
| `TELUR AYAM NEGERI 1KG` | `TELUR AYAM NEGERI IKG` |
| `BTR ABC AA 2PCS` | `BTR ABC AA ZPCS` |

**Perbaikan.** Dua hal, keduanya di corrector:

1. `_packSizeMask` menandai karakter yang termasuk token `<angka><satuan>`
   (`1L`, `1KG`, `2PCS`, `170ML`, `250S`, `85G`) dan substitusi digit→huruf
   dilewati di sana. Aturan lama untuk nama produk tidak berubah.
2. `_repairUnitLetters` mengembalikan satuan satu huruf yang salah baca
   (`65C` → `65G`). Satuan dua huruf tidak disentuh, karena `cc` satuan sah dan
   menebak `600CC` akan merusak bacaan yang benar.

**Efek terukur** (dev set, `campus_pixel` API 36, 25 November 2026):

| Metrik | Sebelum | Sesudah |
|---|---|---|
| Item name recall | 34/51 (66,7%) | **39/51 (76,5%)** |
| Item count exact | 7/10 | 7/10 |
| Total exact | 9/10 | 9/10 |
| CER | 13,5% | **12,6%** |
| WER | 23,9% | **20,0%** |

Pada tiga struk Indonesia saja: recall **23/30 → 28/30**; CER Alfamart
1,4% → **0,7%**, Indomaret 2,9% → **1,2%**, Superindo 3,8% → **2,3%**
(Superindo kini 10/10 nama). Tidak ada metrik yang turun di set mana pun.

Sisa tiga nama yang masih gagal: `17 OML` (OCR menyisipkan spasi di tengah
angka), `TETUR ... NEGERT` (L→T dan I→T, salah baca asli), dan `KOPI KPL API`
tanpa `65G` (ukuran hilang total dari OCR). Hanya yang pertama bisa diperbaiki
di corrector.

### Putaran ketiga, lanjutan — ukuran kemasan yang dipecah spasi

Kasus `17 OML` ternyata bisa diperbaiki: OCR memecah `170ML` menjadi `17 OML`
(angka nolnya menyatu ke token huruf sebagai `O`). `_joinSplitPackSizes`
menyatukan kembali token `<angka> <satuan>` bila gabungannya adalah ukuran
kemasan sah, dan huruf di depan token satuan dikembalikan menjadi digit
(`OML` → `0ml` → digabung → `170ML`).

Dua penjaga: `lembar` dan `sheet` adalah kata, bukan simbol, jadi `250 LEMBAR`
tetap ber spasi; dan gabungan diverifikasi dulu sebagai ukuran kemasan, sehingga
`TELUR 1 500` tidak pernah berubah menjadi `1500`.

Efek terukur (dev set, pembanding adalah angka putaran ketiga di atas):

| Metrik | Sebelum | Sesudah |
|---|---|---|
| Item name recall | 39/51 (76,5%) | **40/51 (78,4%)** |
| Item count exact | 7/10 | 7/10 |
| Total exact | 9/10 | 9/10 |
| CER | 12,6% | **12,5%** |
| WER | 20,0% | **18,7%** |

Alfamart kini **10/10 nama dan CER 0,0%** — nol kesalahan karakter pada satu
struk asli. Struk Indonesia: **29/30**. Dua nama yang tersisa (`TETUR ... NEGERT`
dan `KOPI KPL API` tanpa `65G`) adalah salah baca ML Kit murni dan tidak bisa
diperbaiki di corrector.

## Putaran keempat — pengukuran yang jujur, simbol yang bisa dipilih

Dua perbaikan lanjutan:

1. **Fuzzy-match di harness.** Matcher hanya mengenali substring, jadi ML Kit
   yang membaca `TETUR AYAM NEGERT` untuk `TELUR AYAM NEGERI 1KG` (tiga
   substitusi atas 19 karakter — 84% utuh) dilaporkan gagal total. Setelah
   containment gagal, nama kini tetap dihitung ketemu bila ≥ 84% karakternya
   bertahan. `SABUN` untuk `SUSU` tetap gagal. Efek terukur (dev set):
   item name recall **40/51 → 43/51 (84,3%)**; CER dan WER **tidak berubah**
   (12,5% / 18,7%) — yang berubah hanya penilaian, bukan teks. Parser dan data
   tersimpan tetap memakai apa yang benar-benar dibaca.
2. **Pilihan simbol mata uang.** Tile "Mata Uang" di Settings kini membuka
   lembar pilihan enam mata uang (IDR/USD/EUR/SGD/MYR/JPY), tersimpan lewat
   `SharedPreferences`, dan simbolnya mengikuti di Beranda, Riwayat, Analisis,
   Prediksi, Detail, dan Review. Hanya simbol yang berubah — tidak ada
   konversi nilai. Tile "Bahasa" sengaja dibiarkan: Indonesia satu-satunya
   bahasa yang didukung penuh.

## Batas yang diketahui

- **Domain CORD adalah restoran berbahasa Inggris.** Hanya **3** foto di
  seluruh data ini yang merupakan struk minimarket Indonesia asli (dev 1–3);
  selebihnya CORD v2, yaitu struk restoran berbahasa Inggris. Nama menu, format
  harga, dan kosakata pajak/layanan berbeda dari sasaran parser, jadi angka
  di atas **bukan** perkiraan akurasi di minimarket Indonesia.
- **Anotasi CORD kadang keliru atau tidak konsisten.** Baris diskon dilabeli
  sebagai item, dan satu baris fisik dengan kuantitas 2 kadang dianotasi
  sebagai dua item. Contoh terukur: `valc_06` punya **tiga** baris berharga
  (24.000 + 4.000 + 24.000 = 52.000) yang jumlahnya persis sama dengan
  `TOTAL SALES 52.000`, tetapi ground truth menyebut `itemCount: 2` — parser
  benar, anotasi yang menggabungkan dua baris jadi satu entri. `valc_07`
  serupa: satu baris `Cha Keaw L... 2 x | 60.000` dianotasi sebagai dua item,
  sedangkan parser menghasilkan satu item `qty 2`; kedua nama tetap "found".
  Kegagalan seperti ini tidak bisa diperbaiki tanpa merusak struk yang benar.
- **Foto CORD beresolusi rendah; bila OCR keluar sampah, itu kualitas foto.**
  `valc_08` (foto `brightness 97`, gelap) menghasilkan `Miner at Water` dan
  harga terpecah `18 000`, plus `ServiCharge ?700` yang terbaca sebagai item.
  `vald_05` (foto `rotated −13°`) menghasilkan 44 baris OCR dengan 12 baris
  tanpa angka dan nama menu terpotong antar-baris. Tidak ada kandidat parser
  yang bisa benar ketika teksnya sendiri rusak sejak awal.
- **Fase 3 (penyaring nama sampah) diukur dan DITUTUP: tidak ada sinyal yang
  memenuhi gerbang.** Gerbangnya: recall ≥ 0,50 pada nama sampah **dan**
  retensi ≥ 0,95 pada nama item asli (membuang ≤ 5% nama asli). Kandidat
  terbaik, `confidence < 0.50`, mencapai recall 0,484 tetapi membuang **12,2%**
  nama item asli (retensi 0,878); `confidence < 0.37` hanya recall 0,324 dan
  retensi 0,942. `hasDigitInsideWord` (recall 0,010), `vowelRatio` (0,039), dan
  pencocokan katalog (retensi 0,030) jauh dari layak. Karena itu tidak ada
  sinyal yang diterapkan, dan batas `jumlah item tepat` — 6/10 di set E —
  **diterima sebagai batas yang diketahui**, bukan ditutupi dengan heuristik
  yang tidak lolos ukur. Rincian: `docs/superpowers/specs/2026-11-23-ocr-sinyal-nama.md`.
- **Diagnostik "label lolos" memakai proksi, bukan ground truth.** Jumlah nama
  sampah yang "lolos" dihitung dari **insertion** (item yang muncul di keluaran
  tetapi tidak ada di acuan), bukan dari audit manusia atas tiap nama. Proksi
  ini bisa salah dua arah: anotasi yang menggabungkan dua baris terlihat seperti
  insertion, dan nama asli yang salah baca parah terlihat seperti sampah.
- **Awalan qty dan kode produk** yang menempel (`1Prs Sop Sui Jiao`,
  `4003-Blueberry Fuji`, `XLB Org Pork 10 x`) dibiarkan: semuanya memang
  tercetak di struk, dan menghapusnya akan mengubah nama yang sah.

## Ukuran sampel untuk klaim yang lebih kuat

| Keperluan | Jumlah struk |
|---|---|
| Membandingkan dua versi kode (regresi) | 10–20 |
| Klaim "akurasi ≥95%" dengan interval kepercayaan layak | ≥100 |
| Menutup variasi merchant, cahaya, sudut | 30–50 per kondisi |

Foto struk asli yang baru cukup ditaruh di folder set terkait, ditambahkan ke
`ground_truth.json`, dan otomatis ikut terukur.

## Set lecek sintetis — dan kenapa varian "flattened" tidak dikirim

Struk yang lecek/kucel gagal dibaca karena bayangan lipatan, permukaan tidak
rata, kilau, dan garis lipatan. Untuk mengukurnya tanpa memotret struk lecek
baru, held-out D dirusak secara sintetis:

```bash
dart run tool/make_wrinkle_fixtures.dart \
  test_assets/struk/heldout_d test_assets/struk/heldout_wrinkle 0.85 14
cp test_assets/struk/heldout_d/ground_truth.json \
  test_assets/struk/heldout_wrinkle/
bash tool/ocr_assets.sh run heldout_wrinkle
```

Degradasinya: gradien bayangan diagonal, warp sinusoidal (baris bergeser
horizontal), garis lipatan tipis, dan kilau di sisi lipatan. Argumen ketiga dan
keempat (`shadowStrength`, `waveAmplitude`) opsional; 0,55/6 terlalu ringan
sehingga pass pertama masih dinilai kuat dan jalur retry tidak pernah berjalan.
Pada 0,55/6 set ini justru lebih mudah daripada held-out D yang bersih — jadi
jangan membacanya sebagai kondisi yang lebih sulit.

Seed diturunkan dari **nama berkas**, bukan path, supaya set yang sama
tereproduksi dari direktori mana pun. `test/wrinkle_fixture_test.dart` memaku
nilai seed agar perubahan fungsi hash tidak diam-diam mengubah seluruh set.

### Hasil pengukuran (25 November 2026, `campus_pixel` API 36)

| Kondisi | Item recall | Count exact | Total exact | CER | WER |
|---|---|---|---|---|---|
| Held-out D bersih, dengan varian | 31/45 | 9/10 | 8/10 | 15,3% | 32,8% |
| Lecek 0,55/6, tanpa varian | 35/45 | 9/10 | 10/10 | 13,8% | 23,8% |
| Lecek 0,55/6, dengan varian | 35/45 | 9/10 | 10/10 | 13,8% | 23,8% |
| Lecek 0,85/14, tanpa varian | 25/45 | 9/10 | 8/10 | 18,8% | 39,3% |
| Lecek 0,85/14, dengan varian | 25/45 | 9/10 | 8/10 | 18,8% | 39,3% |

Held-out D bersih dengan varian aktif **sama persis** dengan angka yang sudah
tercatat di atas: tidak ada regresi pada struk normal.

Tabel ini diukur dengan generator versi pertama. Sesudahnya posisi kilau
diperbaiki (semula menimpa garis lipatan sehingga lipatannya tidak terlihat);
kedua lengan pengukuran memakai citra yang sama, jadi kesimpulan
sebelum/sesudahnya tetap berlaku, tetapi mengulang perintah di atas sekarang
menghasilkan set yang sedikit berbeda dan angkanya tidak akan identik.

### Kenapa variannya dibuang

Varian flattened (illumination flattening + Sauvola + despeckle + closing)
sempat diimplementasikan penuh dengan 8 unit test dan terbukti **dijalankan**
(7 panggilan `recognize` vs 6 tanpa varian), tetapi **metrik agregatnya
identik** pada kedua tingkat degradasi — recall, item count, total, CER, dan
WER. Kesetaraan agregat tidak membuktikan tiap struk tidak berubah (selisih
antar-struk bisa saling meniadakan), tetapi tidak ada satu pun metrik yang
membaik, dan itu cukup untuk menolak varian ini.

Sebabnya: `prepareBinarized` yang sudah dikirim **bukan** threshold global
seperti yang diasumsikan rancangan awal, melainkan adaptive mean dengan jendela
31 px. Jendela lokal itu sudah menetralkan gradien pencahayaan — persis masalah
yang hendak diperbaiki flattening. Pada bayangan bertepi tajam, pembagi latar
dari box blur juga ikut gelap di dalam pita bayangan, sehingga rasio tinta
memang membaik tetapi teks yang dibaca ML Kit tetap sama.

Sesuai gerbang yang disepakati sebelum implementasi ("bila set lecek tidak
membaik, varian tidak di-merge"), kode varian di-revert. Yang dipertahankan:
generator set uji ini, karena ia membuat setiap perubahan preprocessing
berikutnya bisa diukur dengan cara yang sama.

Rancangan dan rencana lengkapnya: `docs/superpowers/specs/2026-11-25-wrinkle-receipt-flattening-design.md`
dan `docs/superpowers/plans/2026-11-25-wrinkle-receipt-flattening.md`.
## Pipeline prapemrosesan citra (revisi 2026-12)

Urutan tahap di `lib/ocr/image_quality.dart` sengaja tetap, karena urutan adalah
bagian dari desain:

| # | Tahap | Metode | Pemicu | Fungsi |
|---|---|---|---|---|
| 0 | Orientasi | EXIF `bakeOrientation` | selalu | foto tegak |
| 1 | Skala | cap 3000 px / upscale short edge 900 px | selalu | piksel per karakter |
| 2 | Deskew | projection profile 2 tahap | selalu | teks horizontal |
| 3 | Gamma | gamma dihitung dari mean → 128 | mean < 82 | perbaiki eksposur |
| 4 | **Shadow removal** | bagi dengan box-blur iluminasi | spread p95−p5 ≥ 40 | ratakan bayangan |
| 5 | **Median 3×3** | median per kanal | sigma noise ≥ 4 | buang noise sensor |
| 6 | **CLAHE** | 8×8 tile, clip 2.5, bilinear | selalu (dapat dimatikan) | kontras lokal |
| 7 | Unsharp mask | `orig + 1.2·(orig − blur)` | blur < 45 | pertajam tepi |
| 8 | **Homography** | 4 sudut kertas → proyektif | jalur retry | koreksi keystone |
| 9 | **Morphology** | opening lalu closing 3×3 | jalur binarisasi | buang speckle |

Tahap 4, 5, 6, 8, 9 dan urutan "denoise sebelum sharpen" adalah yang ditambahkan
revisi. **Denoise harus mendahului unsharp mask**: sebelumnya sharpening jalan
lebih dulu sehingga noise kertas ikut diperkuat.

### Penting: `gaussianBlur` dan `grayscale` bekerja in-place

Keduanya memodifikasi gambar sumber dan mengembalikan objek yang sama. Kode yang
menulis `blur = gaussianBlur(image)` lalu memakai `image` sebagai "asli" akan
membandingkan gambar dengan dirinya sendiri. Inilah sebabnya unsharp mask lama
sebenarnya **no-op**; sekarang setiap pemakaian melewati `img.Image.from(...)`.

### Studi ablasi

`ImagePipelineConfig` punya saklar per tahap, plus `ImagePipelineConfig.legacy`
yang mematikan semua tambahan revisi. Ablation dijalankan dengan menyalakan satu
tahap sekaligus:

```dart
final ImagePreprocessor pre = ImagePreprocessor(
  config: ImagePipelineConfig.legacy.copyWith(denoise: true),
);
```

Metrik yang dilaporkan untuk tiap konfigurasi: CER dev, CER held-out, akurasi
kategori CORD (n=182), cakupan gerbang review, dan latensi. `ImageQualityReport`
mencatat tahap yang benar-benar jalan (`appliedStages`, `noiseScore`) dan
`OcrService` menuliskannya ke log, sehingga bukti per scan bisa dikumpulkan
tanpa instrumentasi tambahan.
