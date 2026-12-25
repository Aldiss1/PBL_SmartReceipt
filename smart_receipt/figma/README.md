# Smart Receipt — Aset Impor Figma

Folder ini berisi representasi UI Smart Receipt saat ini (15 layar dalam Light Mode & Dark Mode + Design System) yang siap diimpor menjadi layer Figma yang bisa diedit.

## Isi Folder
- `smart_receipt_ui.html` — Seluruh 15 layar (ukuran frame `390 × 844`, Light & Dark Mode, total 30 artboard) beserta Design System board.
- `design_tokens.json` — Seluruh token warna (`AppPalette.light` & `AppPalette.dark`), kategori, avatar, spacing, radius, dan tipografi dari `lib/theme/app_colors.dart` & `UI_FRONTEND.md`.

## Cara Impor ke Figma (Paling Rapi & Editable)

### 1. Impor Layout & Frame via plugin `html.to.design`
1. Buka file Figma baru (atau file proyekmu).
2. Buka menu **Plugins → Find more plugins → `html.to.design`** (by ‹div›RIOTS) lalu jalankan.
3. Pilih salah satu cara berikut:
   - **Cara A (Langsung drag & drop):** Di tab **File** pada plugin `html.to.design`, drag-and-drop `figma/smart_receipt_ui.html`.
   - **Cara B (Via localhost, disarankan jika ingin filter Light/Dark dulu):**
     Jalankan server lokal dari folder `figma/`:
     ```powershell
     python -m http.server 8080
     ```
     Lalu buka `http://localhost:8080/smart_receipt_ui.html` di Chrome dan gunakan ekstensi **html.to.design** (atau masukkan URL tersebut di plugin Figma).
4. Setelah terimpor, semua frame `390 × 844`, Auto Layout (Flexbox), teks, kartu, dan ikon SVG akan menjadi layer Figma yang dapat diedit sepenuhnya.

### 2. Impor Design Tokens (`design_tokens.json`)
- Jalankan plugin **Tokens Studio for Figma** (atau **Variables Import/Export**).
- Import `figma/design_tokens.json` untuk mendapatkan token `core`, `light`, dan `dark` sebagai Styles / Variables di Figma.
