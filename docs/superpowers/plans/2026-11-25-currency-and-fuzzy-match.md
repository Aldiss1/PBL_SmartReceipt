# Mata Uang + Fuzzy-Match Nama Item — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tile "Mata Uang" di Settings menyimpan pilihan ke SharedPreferences dan simbol nominal di semua layar mengikuti; harness pengukuran menghitung nama item dengan edit-distance ratio sehingga salah baca seperti `TETUR/TELUR` terhitung ketemu.

**Architecture:** `CurrencyController` meniru pola `ThemeController` yang sudah ada (ChangeNotifier + persist). `rupiah()` menerima simbol opsional. Harness `_matched` memakai ulang `editDistance` dari `ocr_accuracy.dart`. Parser dan data tersimpan tidak berubah.

**Tech Stack:** Flutter, shared_preferences (sudah ada), package:test.

**Spec:** `docs/superpowers/specs/2026-11-25-currency-and-fuzzy-match-design.md`

## Global Constraints

- Tidak ada konversi kurs — hanya simbol.
- Tile "Bahasa" tidak disentuh.
- Parser `receipt_parser.dart` tidak berubah.
- `rupiah()` tanpa parameter tetap menghasilkan `Rp...` (kompatibilitas test lama).
- Mata uang tersedia: IDR (Rp), USD ($), EUR (€), SGD (S$), MYR (RM), JPY (¥).
- Fuzzy threshold: ratio ≥ 0,84.

## Review Focus

- Ganti mata uang lalu restart — pilihan harus bertahan. (Test: Task 1 `persists the choice`.)
- Layar yang sudah terbuka saat pilihan diganti harus ikut berubah tanpa navigasi ulang. (Test: Task 2 widget test `updates listeners`.)
- `SUSU` vs `SABUN` (4 edit / 4 karakter = ratio 0,0) TIDAK boleh dianggap sama. (Test: Task 3 `rejects a unrelated name`.)
- Nama kosong atau referensi kosong tidak boleh menyebabkan pembagian nol. (Test: Task 3 `handles an empty reference`.)
- `rupiah()` dari fixture/test lama tanpa argumen tetap `Rp...` persis. (Test: Task 1 `defaults to Rupiah`.)

---

### Task 1: CurrencyController + rupiah()

**Files:**
- Create: `lib/theme/currency_controller.dart`
- Modify: `lib/models/models.dart:14-22` (`rupiah`)
- Modify: `lib/main.dart` (meng-`load()` controller sebelum `runApp`, pola sama dengan `themeController.load()`)
- Test: `test/currency_controller_test.dart`

**Interfaces:**
- Produces: `CurrencyController currencyController` (global, sama seperti `themeController`),
  dengan `String get symbol`, `String get code`, `Future<void> setCode(String)`,
  `List<CurrencyOption> get options`, serta `class CurrencyOption { final String code; final String label; final String symbol; }`.
  `rupiah(int value, {String symbol = 'Rp'})`.

- [ ] **Step 1: Write the failing test** — controller default 'Rp' (IDR), `setCode('usd')` mengubah `symbol` jadi `'$'` dan notify, persist ke key `currency`, `load()` mengembalikan pilihan, `rupiah(1420000)` → `'Rp1.420.000'`, `rupiah(1420000, symbol: '$')` → `'-$1.420.000'` untuk `-1420000`, kode tidak dikenal diabaikan.

- [ ] **Step 2: Run test to verify it fails** — `flutter test test/currency_controller_test.dart` → FAIL (file controller belum ada).

- [ ] **Step 3: Implement** — controller meniru `theme_controller.dart` (public API: `setCode`, `load`, `_persist`, `try/catch` di persistence untuk widget test). `options` berisi enam mata uang dari Global Constraints. `rupiah()` meniru implementasi existing, hanya ganti `Rp` literal jadi parameter `symbol`.

- [ ] **Step 4: Run test to verify it passes**

- [ ] **Step 5: Commit** — `feat(currency): currency controller with persisted symbol choice`

### Task 2: Wire semua layar

**Files:**
- Modify: `lib/screens/settings.dart` (tile Mata Uang → dialog pilihan, ikon jadi tombol yang berfungsi)
- Modify: `lib/screens/home_dashboard.dart`, `lib/screens/analysis.dart`, `lib/screens/review_transaction.dart`, `lib/screens/transaction_filter_sheet.dart`, `lib/screens/history.dart` (semua pemanggil `rupiah` dan hardcoded `'Rp '` berganti ke `currencyController.watch(context)` + `rupiah(v, symbol: c.symbol)`)
- Modify: `lib/main.dart` (wrap dengan listener yang sudah dipasang Task 1; kalau ThemeScope polanya `InheritedNotifier`, pakai `CurrencyScope.watch(context)` di Task 1)

**Interfaces:**
- Consumes: `currencyController` dari Task 1.
- Produces: layar-layar bereaksi terhadap pilihan mata uang.

- [ ] **Step 1: Widget test** — ganti pilihan mata uang via `currencyController.setCode('usd')` → widget yang menampilkan `rupiah` ikut menampilkan `$`; tile Mata Uang menampilkan simbol saat ini di `trailingText`.
- [ ] **Step 2: Run to verify it fails.**
- [ ] **Step 3: Implement** — semua layar memakai simbol dari controller; dialog pilihan Laravel `showModalBottomSheet`, item = `options`, item terpilih ditandai.
- [ ] **Step 4: Run to verify it passes** (full `flutter test` + `flutter analyze`).
- [ ] **Step 5: Commit** — `feat(currency): wire currency choice into every money display`

### Task 3: Fuzzy-match di harness

**Files:**
- Modify: `integration_test/ocr_harness.dart:45-58` (`_matched`)
- Modify: `test/ocr_accuracy_test.dart` atau buat `test/ocr_fuzzy_match_test.dart` (editDistance coverage untuk ratio)

**Interfaces:**
- Consumes: `editDistance<T>` dari `lib/ocr/ocr_accuracy.dart` (sudah public).
- Produces: perilaku `_matched` baru — substring match lalu fuzzy threshold.

- [ ] **Step 1: Write the failing test** — `TETUR AYAM NEGERI` vs `TELUR AYAM NEGERI 1KG` → ketemu; `SUSU` vs `SABUN` → tidak; string kosong → tidak, tanpa crash; ratio pas 0,84 → ketemu.
- [ ] **Step 2: Run to verify it fails.**
- [ ] **Step 3: Implement** — setelah gagal substring, hitung `1 - editDistance(normalizedRef, normalizedHyp) / ref.length` (ref = needle). Gunakan threshold 0,84.
- [ ] **Step 4: Run to verify it passes** (full `flutter test`).
- [ ] **Step 5: Commit** — `test(ocr): fuzzy-match item names in the accuracy harness`

### Task 4: Ukur ulang di emulator + dokumentasi

**Files:**
- Modify: `smart_receipt/OCR_TESTING.md` (bagian hasil putaran keempat, sebelum/sesudah fuzzy)

**Interfaces:**
- Consumes: Task 3's `_matched`.
- Produces: angka recall dev set terukur ulang di dokumen.

- [ ] **Step 1: `bash tool/ocr_assets.sh run dev`** (background, tunggu selesai); catat recall/CER/WER.
- [ ] **Step 2: Bandingkan dengan baseline 40/51** — recall tidak boleh turun di set mana pun; kalau turun, threshold disesuaikan (0,84 → 0,88) dan pengukuran diulang.
- [ ] **Step 3: Commit** — `docs(ocr): fourth-round accuracy notes`

## Self-Review

- Spec coverage: controller ✅ (T1), wire semua layar ✅ (T2), fuzzy ✅ (T3), verifikasi on-device + docs ✅ (T4). Kalimat spec "aman setelah restart" ✅ (T1 test). "Bukan bagian dari task": bahasa, konversi kursi, applicationId.
- Step scan: semua langkah satu aksi, tidak ada TBD.
- Type consistency: `CurrencyOption{code,label,symbol}`, `setCode(String)`, `symbol`, `rupiah(int, {String symbol})`, `editDistance<T>` — konsisten di semua task.
- Review Focus: 5 input penting semuanya punya test di task pemiliknya (lihat Review Focus).
- Proportion: 4 task, ringkas, tidak ada transcript kode.
