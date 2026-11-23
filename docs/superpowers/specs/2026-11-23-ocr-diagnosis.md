# Diagnosis terukur — struk yang gagal diparse

Task 9 dari `docs/superpowers/plans/2026-11-23-ocr-rebuild.md`.
Dokumen ini **hanya diagnosis**; tidak ada perbaikan yang ditulis di sini.

## Metode

| | |
|---|---|
| Perangkat | emulator `emulator-5554` (`campus_pixel`), API 36 |
| Perintah | `flutter test integration_test/ocr_heldout_{c,d}_test.dart -d emulator-5554 --dart-define=OCR_HARNESS_URL=http://10.0.2.2:8765` |
| Log | `/tmp/diag_ocr_heldout_c.log`, `/tmp/diag_ocr_heldout_d.log` |
| Instrumentasi | Task 8: `candidates`, `scores`, `rejected`, `rows` per struk |
| Reproducibility | angka identik dengan baseline Task 7 (C: 6/10, D: 8/10) |

Harness sekarang mencetak, untuk kandidat pemenang, daftar **semua** kandidat
beserta skornya, jumlah baris yang ditolak karena tidak berangka, dan tabel
`rows` yang memperlihatkan bagaimana setiap baris OCR dipecah menjadi
nama + angka. Itulah bukti yang dipakai di bawah.

## Tabel diagnosis

| Struk | count | Pemenang (skor) | Semua kandidat (skor) | rejected | Vonis |
|---|---|---|---|---|---|
| `valc_05` | 0/2 | `kolom-2` (70) | kolom-2 70, geometri 50, kolom 50, teks 50, kolom1 40, kolom-1 30, kolom2 10 | 2 | **(b)** |
| `valc_06` | 3/2 | `geometri` (150) | geometri 150, kolom 150, teks 150, kolom2 130, kolom1 50, kolom-1 40, kolom-2 30 | 0 | **(e)** |
| `valc_07` | 1/2 | `kolom-1` (130) | kolom-1 130, geometri 40, kolom 40, kolom1 40, teks 40, kolom-2 −30, kolom2 −50 | 1 | **(e)** |
| `valc_08` | 5/4 | `geometri` (70) | geometri 70, kolom 70, teks 70, kolom-1 60, kolom-2 50, kolom1 30, kolom2 20 | 0 | **(d)** |
| `vald_05` | 9/11 | `kolom2` (130) | kolom2 130, kolom1 110, kolom 90, geometri 80, kolom-1 70, teks 70, kolom-2 0 | 12 | **(a)** |
| `vald_10` | 8/9 | `geometri` (100) | geometri 100, kolom 100, teks 100, kolom1 80, kolom2 60, kolom-1 −10, kolom-2 −20 | 1 | **(c)** |

## Bukti per struk

### `valc_05` — (b) kandidat benar ada, kalah oleh `scoreOf`

Teks OCR **bersih dan benar**:

```
1 SAYAP | 13.636 | 1 PAHA BAWAH | 13.636 | SUB TOTAL | 27.272 | P.Resto 102 | 2700 | 2 TOTAL | 30, 000 | ...
```

Tapi pemenang `kolom-2` menghasilkan **0 item** dengan skor **70**, mengalahkan
`geometri`/`kolom`/`teks` yang berskor 50. `rows` memperlihatkan harga bergeser
dua baris ke bawah:

```
1 SAYAP            => []        ← nama tanpa angka
1 PAHA BAWAH       => []        ← nama tanpa angka
P.Resto  102 13.636 => [102, 13636]   ← harga menempel di baris yang salah
```

Aritmetika `scoreOf` menjelaskan kemenangan mustahil itu. Untuk `kolom-2`:
`items.isEmpty` → `0 × 10 = 0`; `totalFromReceipt` → `+20`; dan karena
`itemsTotal = 0`, `taxTotal = 13636`, `total = 13636`, maka
`gap = |13636 + 0 − 13636 − 0| = 0` → `+100`; lalu `items.isEmpty` → `−50`.
Total **70**. Bonus rekonsiliasi `+100` diberikan meskipun struk tidak punya
satu item pun — `itemsTotal = 0` membuat `gap` nol secara trivial. Ini cacat
`scoreOf`, bukan cacat pelurusan kolom.

### `valc_06` — (e) bukan kegagalan parser; anotasi CORD

OCR menunjukkan **tiga** baris berharga yang jumlahnya persis sama dengan total:

```
1 x HAZELNUT CHOCO NT (R) 24.000 | PEARL ( R) 4.000 | 1 x HAZELNUT CHOCO MT (RD 24.000
```

24.000 + 4.000 + 24.000 = **52.000** = `TOTAL SALES 52.000`. Ground truth
menyebut `itemCount: 2`, jadi anotasi CORD menggabungkan dua baris menjadi satu
entri menu. Parser menemukan tiga item berharga yang rekonsiliasi sempurna
dengan total — parser benar, anotasi yang tidak cocok. `3/2` bukan "item hilang".

### `valc_07` — (e) konvensi anotasi (satu baris, dua unit)

```
Cha Keaw L...  2 x | 60.000
```

Satu baris berharga berisi `2 x` dan total baris 60.000 (= 2 × 30.000).
Ground truth menganotasi **dua** entri menu. Parser menghasilkan satu item
dengan `qty 2`. `item names : 2 / 2 found` mengonfirmasi kedua nama memang
cocok — yang meleset hanya jumlah baris. Ini konvensi anotasi, bukan cacat
parser.

### `valc_08` — (d) kualitas teks OCR

Tiga cacat teks, semuanya berasal dari OCR:

```
Miner at Water:  | 18 000
```

1. Nama salah baca: `Miner at Water` vs ground truth `Mineral Water` → gagal
   cocok nama.
2. Harga terpecah: `18 000` dipecah `_splitRow` menjadi `[18, 0]`, bukan 18.000.
3. `ServiCharge ?700` diekstrak sebagai item, sehingga 5 item vs 4.

Parser tidak punya jalan benar karena teksnya sendiri rusak. Ini batas ML Kit
pada foto `brightness 97` (gelap).

### `vald_05` — (a) pelurusan kolom salah pada struk miring

`rotated -13°`, 44 baris OCR, **12 baris ditolak tanpa angka**. Nama menu
terpotong antar-baris dan harga menempel ke nama yang salah:

```
able 105.000 150.000 => [105000, 150000]   ← dua harga di satu baris nama
GONG GIBAB           => []                 ← nama tanpa harga
CHULPAN CHEESE 95.000 => [95000]           ← separuh nama
DAK GALBI 120.000     => [120000]          ← separuh nama lainnya
```

Pemenang `kolom2` (skor 130) menggeser kolom dua baris ke bawah, memutus
pasangan nama–harga. Kandidat dengan skor lebih rendah tidak ada yang lebih
benar karena kemiringan 13° membuat `_measureColumnShift` mengukur ofset yang
konsisten salah. Cacat (a), diperberat (d) karena OCR memecah nama panjang
menjadi dua baris.

### `vald_10` — (c) harga menempel pada nama, tidak terpecah

```
DF Fish Flėt Garlca108,000
```

`rows` menunjukkan baris itu menghasilkan **nol** angka:

```
DF Fish Flėt Garlca108,000 => []
```

`_splitRow` hanya memisahkan angka yang dipisahkan spasi/titik, sehingga
`Garlca108,000` dianggap satu token non-numerik dan item dibuang. Tidak ada
kandidat yang bisa benar karena seluruh kandidat memakai pemecah baris yang
sama. Ini cacat cakupan (c) — dan cacatnya deterministik serta bisa diuji tanpa
perangkat.

Catatan tambahan: `XLB Org Pork 10 x` dipecah menjadi nama `XLB Org Pork` +
qty 10, sementara ground truth memakai `XLB Org Pork 10x` sebagai nama. Itu
konvensi anotasi (e), bukan kegagalan.

## Rekap vonis

| Kategori | Jumlah | Struk |
|---|---|---|
| (a) pelurusan kolom salah | 1 | `vald_05` |
| (b) kandidat benar kalah `scoreOf` | 1 | `valc_05` |
| (c) tidak ada kandidat benar | 1 | `vald_10` |
| (d) teks OCR rusak sejak awal | 1 | `valc_08` |
| (e) bukan kegagalan parser | 2 | `valc_06`, `valc_07` |

## Kesimpulan akar penyebab

**Tidak ada satu akar penyebab dominan.** Dari 6 struk yang `item count`-nya
meleset di set C dan D, hanya **3** yang benar-benar cacat parser — dan ketiganya
cacat berbeda: satu kesalahan skor (`valc_05`), satu kesalahan pemecah token
(`vald_10`), satu kesalahan pelurusan pada struk miring 13° (`vald_05`). Dua
struk (`valc_06`, `valc_07`) adalah anotasi CORD yang tidak sepakat dengan
konvensi baris struk, dan satu (`valc_08`) dibatasi kualitas foto.

Dua dari tiga cacat parser bersifat **lokal, deterministik, dan dapat diuji
tanpa perangkat**: bonus rekonsiliasi `scoreOf` yang diberikan pada hasil tanpa
item, dan `_splitRow` yang tidak memisahkan angka yang menempel pada huruf.
Keduanya menyumbang tepat satu struk masing-masing pada metrik
`item count exact` (C 6→7, D 8→9 bila keduanya berhasil).
