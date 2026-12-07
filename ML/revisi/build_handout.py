"""Membuat handout (DOCX) dan slide bimbingan (PPTX) dari hasil revisi.

Jalankan dari folder ini:

    python build_handout.py

Keluaran:
  * Handout_Bimbingan_Revisi.docx  - ringkasan 2 halaman
  * Slide_Bimbingan_Revisi.pptx    - 8 slide untuk bimbingan dosen
"""

from __future__ import annotations

from pathlib import Path

import pandas as pd
from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor
from pptx import Presentation
from pptx.dml.color import RGBColor as PRGB
from pptx.enum.text import PP_ALIGN
from pptx.util import Emu, Inches, Pt as PPt

HERE = Path(__file__).resolve().parent
FIG = HERE / "figures"
OUT_DOCX = HERE / "Handout_Bimbingan_Revisi.docx"
OUT_PPTX = HERE / "Slide_Bimbingan_Revisi.pptx"

INK = (0x1F, 0x2A, 0x44)
ACCENT = (0x25, 0x63, 0xEB)
GREEN = (0x16, 0xA3, 0x4A)
RED = (0xDC, 0x26, 0x26)
GREY = (0x64, 0x74, 0x8B)
LIGHT = "F1F5F9"


# ---------------------------------------------------------------------------
# Data
# ---------------------------------------------------------------------------
COMPARISON = [
    ("k-Nearest Neighbors (kNN)", "77,34%", "0,7387", "0,7563", "0,7365"),
    ("SVM RBF (revisi)", "76,58%", "0,7768", "0,7342", "0,7426"),
    ("SVM Linear", "74,68%", "0,7069", "0,7262", "0,7050"),
    ("Multinomial Naive Bayes", "74,18%", "0,7087", "0,7213", "0,7063"),
    ("Random Forest", "72,91%", "0,7266", "0,6899", "0,6946"),
]

PER_CATEGORY_WEAK = [
    ("Kesehatan", "0,4407", "53,57%", "Makanan"),
    ("Minuman", "0,4750", "52,50%", "Makanan"),
    ("Rumah Tangga", "0,4915", "58,57%", "Elektronik"),
    ("Pendidikan & ATK", "0,6471", "45,00%", "Makanan"),
    ("Rokok & Tembakau", "0,7222", "43,48%", "Elektronik"),
]

PER_CATEGORY_STRONG = [
    ("Pakaian & Fashion", "0,9425", "6,82%"),
    ("Transportasi", "0,8983", "10,17%"),
    ("Perawatan Diri", "0,8868", "7,84%"),
    ("Lainnya", "0,8611", "13,89%"),
    ("Tagihan & Utilitas", "0,8493", "0,00%"),
]

BRANCHES = [
    ("Model produksi", "Logistic Regression lr_union", "Naive Bayes char_wb 2-5", "Naive Bayes char_wb 2-4"),
    ("Format aset", ".tflite + JSON 4,89 MB", ".joblib -> JSON 2,87 MB", ".tflite + .bin, 0 JSON"),
    ("Ukuran total", "6,64 MB", "2,87 MB", "2,48 MB"),
    ("Runtime", "flutter_litert (minSdk 24)", "Pure Dart (JSON)", "tflite_flutter (minSdk 26)"),
    ("Noise reduction", "Flattening + parser", "CV 12 tahap", "Median despeckle terukur"),
    ("SVM RBF", "Laporan saja", "Skrip saja", "Evaluasi penuh + CM 15 kelas"),
    ("Uji CORD nyata", "80-84% (terbaik)", "71,43%", "belum"),
]


# ---------------------------------------------------------------------------
# DOCX helpers
# ---------------------------------------------------------------------------
def _shade(cell, fill: str) -> None:
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), fill)
    tc_pr.append(shd)


def _doc_table(document, header, rows, widths=None, font=8.5, header_fill="E0F2FE"):
    table = document.add_table(rows=1, cols=len(header))
    table.style = "Table Grid"
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    for i, text in enumerate(header):
        cell = table.rows[0].cells[i]
        cell.text = ""
        run = cell.paragraphs[0].add_run(text)
        run.bold = True
        run.font.size = Pt(font)
        _shade(cell, header_fill)
    for row in rows:
        cells = table.add_row().cells
        for i, text in enumerate(row):
            cells[i].text = ""
            run = cells[i].paragraphs[0].add_run(str(text))
            run.font.size = Pt(font)
    if widths:
        for row in table.rows:
            for i, width in enumerate(widths):
                row.cells[i].width = Cm(width)
    return table


def _doc_heading(document, text, level=1, color=INK, size=12, space_before=8):
    p = document.add_paragraph()
    p.paragraph_format.space_before = Pt(space_before)
    p.paragraph_format.space_after = Pt(3)
    run = p.add_run(text)
    run.bold = True
    run.font.size = Pt(size)
    run.font.color.rgb = RGBColor(*color)
    return p


def _doc_body(document, text, size=9.5, bold_prefix=None):
    p = document.add_paragraph()
    p.paragraph_format.space_after = Pt(3)
    p.paragraph_format.line_spacing = 1.08
    if bold_prefix:
        run = p.add_run(bold_prefix)
        run.bold = True
        run.font.size = Pt(size)
    run = p.add_run(text)
    run.font.size = Pt(size)
    return p


def _doc_bullets(document, items, size=9.5):
    for item in items:
        p = document.add_paragraph(style="List Bullet")
        p.paragraph_format.space_after = Pt(1)
        p.paragraph_format.left_indent = Cm(0.6)
        run = p.add_run(item)
        run.font.size = Pt(size)


def build_docx() -> None:
    document = Document()
    section = document.sections[0]
    section.top_margin = Cm(1.4)
    section.bottom_margin = Cm(1.3)
    section.left_margin = Cm(1.7)
    section.right_margin = Cm(1.7)

    style = document.styles["Normal"]
    style.font.name = "Calibri"
    style.font.size = Pt(9.5)

    title = document.add_paragraph()
    title.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = title.add_run("Ringkasan Revisi PBL Machine Learning")
    run.bold = True
    run.font.size = Pt(17)
    run.font.color.rgb = RGBColor(*INK)

    sub = document.add_paragraph()
    sub.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = sub.add_run(
        "SmartReceipt Analyzer — Klasifikasi Kategori Item Struk Belanja\n"
        "Rakagali · Aldi · Rijal · Noval   |   Bahan bimbingan dosen"
    )
    run.font.size = Pt(9.5)
    run.font.color.rgb = RGBColor(*GREY)

    document.add_paragraph()

    _doc_heading(document, "1. Titik Awal dan Permintaan Revisi", space_before=2)
    _doc_body(
        document,
        "Hasil UTS membandingkan empat model pada fitur TF-IDF char n-gram: kNN 77,34%, "
        "SVM Linear 74,68%, Naive Bayes 74,18%, Random Forest 72,91%. Naive Bayes dipilih "
        "untuk produksi karena paling ringan dan diekspor ke JSON.",
    )
    _doc_body(document, "Dosen memberi tiga revisi:", bold_prefix="")
    _doc_bullets(
        document,
        [
            "Minimalisir noise dengan metode computer vision.",
            "Hasil training Naive Bayes jangan disimpan sebagai JSON.",
            "Tambahkan laporan SVM RBF: precision, recall, persen miss, confusion matrix, dan analisis per kategori.",
        ],
    )

    _doc_heading(document, "2. Revisi 1 — Pengurangan Noise (Computer Vision)")
    _doc_body(
        document,
        "Metode: median despeckle 3×3 dengan gerbang outlier, bukan Gaussian blur. Piksel yang "
        "menyimpang lebih dari 60 tingkat luminansi dari median diganti piksel tetangga terdekat ke "
        "median. Denoising hanya aktif bila rasio noise melewati 1% dan dijalankan sebelum penajaman, "
        "karena menajamkan citra ber-noise justru memperkuat bintik.",
    )
    _doc_body(
        document,
        "Urutan pipeline gambar: resize → koreksi kemiringan → perbaikan cahaya → denoise → penajaman → kontras.",
    )
    _doc_table(
        document,
        ["Kondisi uji", "Rasio piksel ber-noise", "Penurunan"],
        [
            ["Citra contoh 560×260, noise 5%", "3,48% → 0,44%", "87,4%"],
            ["Unit test Dart 120×120", "2,84% → 0,01%", "99,6%"],
        ],
        widths=[6.5, 5.0, 3.0],
    )
    _doc_body(
        document,
        "Teks tetap utuh: blok teks tetap gelap (<80) dan kertas tetap terang (>180). "
        "Implementasi: lib/ocr/image_denoiser.dart, dipanggil dari image_quality.dart; bukti: "
        "test/image_denoise_test.dart.",
        size=9,
    )

    _doc_heading(document, "3. Revisi 2 — Naive Bayes: JSON ke TFLite")
    _doc_body(
        document,
        "Artefak training tetap .joblib untuk retraining. Yang dikirim ke aplikasi hanya dua berkas "
        "dan tidak ada JSON model sama sekali:",
    )
    _doc_table(
        document,
        ["Berkas", "Ukuran", "Isi"],
        [
            ["model_kategori_produk.tflite", "1,15 MB", "Satu layer Dense(15): weights [20000×15] + bias [15], tanpa softmax"],
            ["model_kategori_produk.bin", "1,33 MB", "Kontrak vektorisasi: header SRNB1, n-gram 2–4, margin 4.0, 15 kelas, 20.000 vocabulary, 20.000 IDF"],
            ["Total aset deploy", "2,48 MB", "0 JSON"],
        ],
        widths=[5.3, 2.3, 7.4],
    )
    _doc_bullets(
        document,
        [
            "Paritas konversi: selisih logit TFLite vs scikit-learn maksimum 0,000046; argmax 100% identik.",
            "Lima komponen training: classes, vocabulary, idf, class_log_prior, feature_log_prob.",
            "Skor negatif karena penjumlahan log-probabilitas (selalu ≤ 0); keputusan memakai urutan dan selisih, bukan nilai absolut.",
            "Posterior mentok 0,999999 sehingga keputusan memakai margin: ≥ 4,0 diterima, < 4,0 ditandai Perlu Review.",
            "Angka +6 pada heatmap adalah centered log-prob: logP(n-gram|kelas) − rata-rata logP(n-gram|semua kelas).",
            "Syarat deploy: .bin dan .tflite harus diekspor berpasangan agar indeks fitur tidak bergeser.",
        ],
        size=9,
    )

    _doc_heading(document, "4. Revisi 3 — Evaluasi SVM RBF")
    _doc_body(
        document,
        "Hyperparameter disetel hanya pada data validasi (C ∈ {1,3,10}, gamma ∈ {scale,0.01}, "
        "class_weight balanced). Konfigurasi terbaik C=10, gamma=scale dengan macro-F1 validasi 0,8708. "
        "Data uji 790 baris baru dipakai setelah konfigurasi dipilih.",
    )
    _doc_table(
        document,
        ["Model", "Akurasi", "Presisi macro", "Recall macro", "F1 macro"],
        [list(row) for row in COMPARISON],
        widths=[5.6, 2.4, 2.8, 2.6, 2.4],
    )
    _doc_body(
        document,
        "SVM RBF peringkat 2 akurasi tetapi peringkat 1 macro-F1 dan presisi, artinya lebih seimbang "
        "antarkategori dan tidak condong ke kelas mayoritas seperti kNN. Persen miss total 23,42% "
        "(185 salah dari 790).",
    )
    _doc_body(document, "Kategori terkuat:", bold_prefix="")
    _doc_table(
        document,
        ["Kategori", "F1", "Miss"],
        [list(row) for row in PER_CATEGORY_STRONG],
        widths=[6.0, 3.0, 3.0],
        font=8,
    )
    _doc_body(document, "Kategori terlemah:", bold_prefix="")
    _doc_table(
        document,
        ["Kategori", "F1", "Miss", "Paling sering tertukar jadi"],
        [list(row) for row in PER_CATEGORY_WEAK],
        widths=[4.6, 2.2, 2.4, 5.4],
        font=8,
    )
    _doc_body(
        document,
        "Pasangan kesalahan terbanyak: Rumah Tangga→Elektronik (14), Minuman→Makanan (12), "
        "Hiburan & Hobi→Tagihan & Utilitas (11). Makanan menjadi magnet kesalahan dengan 52 false "
        "positive dari kategori lain.",
        size=9,
    )

    _doc_heading(document, "5. Pekerjaan Tambahan (belum masuk laporan)")
    _doc_bullets(
        document,
        [
            "Deteksi struk berwarna merah/kuning/biru: deteksi hue dominan, dilasi untuk menjembatani celah teks, lalu crop. Binarisasi memakai jarak warna dari kertas, bukan luminansi, karena kertas biru hanya punya luminansi ~29.",
            "Bug kritis diperbaiki: estimator kemiringan dan ketajaman memanggil img.grayscale yang memutasi citra kerja sehingga warna hilang sebelum deteksi.",
            "Generator struk sintetis 4 palet (putih/merah/kuning/biru) untuk dua skenario, plus 11 unit test; crop box tepat pada kertas 0,46×0,60 dari frame.",
            "Perbaikan parser OCR: normalisasi label TOTAL/SUBTOTAL/KEMBALIAN/DISC, deteksi batas footer, pemisahan token gabungan seperti Disc.-4,800.",
        ],
        size=9,
    )

    _doc_heading(document, "6. Perbandingan Tiga Branch Tim")
    _doc_table(
        document,
        ["Aspek", "Aldi (ml/tflite-classifier)", "Rijal (main)", "Raka (raka)"],
        [list(row) for row in BRANCHES],
        widths=[3.6, 4.0, 3.6, 3.8],
        font=7.5,
    )
    _doc_body(
        document,
        "Rekomendasi merge: pipeline CV 12 tahap dari Rijal + kontrak .bin/.tflite bebas JSON dari "
        "Raka + model Logistic Regression lr_union dari Aldi untuk menaikkan akurasi pada struk nyata.",
        size=9,
    )

    _doc_heading(document, "7. Keterbatasan dan Pertanyaan untuk Dosen")
    _doc_bullets(
        document,
        [
            "Model produksi masih Naive Bayes; SVM RBF tidak dideploy karena ukurannya besar.",
            "Branch raka belum diuji pada struk asli CORD; angka CORD baru ada di branch Aldi.",
            "Tahap CV di branch raka belum selengkap 12 tahap pada branch main.",
            "Kategori lemah konsisten: Kesehatan, Minuman, Rumah Tangga.",
            "Apakah TFLite + berkas biner .bin sudah memenuhi maksud hasil training bukan JSON?",
            "Untuk rilis final, merge tiga branch atau cukup satu pendekatan?",
            "Apakah deteksi struk berwarna termasuk lingkup yang diharapkan?",
            "Metrik mana yang diprioritaskan: akurasi, macro-F1, atau persen miss per kategori?",
            "Apakah perlu uji ke struk asli CORD sebelum sidang?",
        ],
        size=9,
    )

    document.save(OUT_DOCX)
    print(f"Wrote {OUT_DOCX}")


# ---------------------------------------------------------------------------
# PPTX helpers
# ---------------------------------------------------------------------------
def _slide_blank(prs):
    return prs.slides.add_slide(prs.slide_layouts[6])


def _rect(slide, x, y, w, h, fill: PRGB):
    from pptx.enum.shapes import MSO_SHAPE

    shape = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, x, y, w, h)
    shape.fill.solid()
    shape.fill.fore_color.rgb = fill
    shape.line.fill.background()
    shape.shadow.inherit = False
    return shape


def _text(slide, x, y, w, h, text, size=16, bold=False, color=INK, align=PP_ALIGN.LEFT,
          font="Calibri", line_spacing=1.0):
    box = slide.shapes.add_textbox(x, y, w, h)
    tf = box.text_frame
    tf.word_wrap = True
    tf.margin_left = 0
    tf.margin_right = 0
    tf.margin_top = 0
    tf.margin_bottom = 0
    lines = text.split("\n")
    for i, line in enumerate(lines):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = align
        p.line_spacing = line_spacing
        run = p.add_run()
        run.text = line
        run.font.size = PPt(size)
        run.font.bold = bold
        run.font.name = font
        run.font.color.rgb = PRGB(*color)
    return box


def _bullets(slide, x, y, w, h, items, size=14, color=INK, space_after=6):
    box = slide.shapes.add_textbox(x, y, w, h)
    tf = box.text_frame
    tf.word_wrap = True
    tf.margin_left = 0
    tf.margin_right = 0
    tf.margin_top = 0
    tf.margin_bottom = 0
    for i, item in enumerate(items):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.space_after = PPt(space_after)
        p.line_spacing = 1.05
        run = p.add_run()
        run.text = "•  " + item
        run.font.size = PPt(size)
        run.font.name = "Calibri"
        run.font.color.rgb = PRGB(*color)
    return box


def _slide_header(slide, number: int, title: str, subtitle: str | None = None):
    _rect(slide, 0, 0, Inches(13.333), Inches(0.12), PRGB(*ACCENT))
    _text(slide, Inches(0.6), Inches(0.34), Inches(1.0), Inches(0.4),
          f"{number:02d}", size=13, bold=True, color=ACCENT)
    _text(slide, Inches(1.15), Inches(0.28), Inches(11.6), Inches(0.5),
          title, size=26, bold=True, color=INK)
    if subtitle:
        _text(slide, Inches(1.15), Inches(0.78), Inches(11.6), Inches(0.35),
              subtitle, size=13, color=GREY)
    _rect(slide, Inches(0.6), Inches(1.22), Inches(12.13), Inches(0.02), PRGB(0xE2, 0xE8, 0xF0))


def _slide_table(slide, x, y, w, header, rows, col_widths, font=11, header_fill=PRGB(0xE0, 0xF2, 0xFE),
                 row_height=Inches(0.32)):
    shape = slide.shapes.add_table(len(rows) + 1, len(header), x, y, w, row_height * (len(rows) + 1))
    table = shape.table
    for i, width in enumerate(col_widths):
        table.columns[i].width = Emu(int(width))
    for i, text in enumerate(header):
        cell = table.cell(0, i)
        cell.text = ""
        cell.fill.solid()
        cell.fill.fore_color.rgb = header_fill
        run = cell.text_frame.paragraphs[0].add_run()
        run.text = text
        run.font.size = PPt(font)
        run.font.bold = True
        run.font.name = "Calibri"
        run.font.color.rgb = PRGB(*INK)
    for r, row in enumerate(rows, start=1):
        for c, text in enumerate(row):
            cell = table.cell(r, c)
            cell.text = ""
            run = cell.text_frame.paragraphs[0].add_run()
            run.text = str(text)
            run.font.size = PPt(font)
            run.font.name = "Calibri"
            run.font.color.rgb = PRGB(*INK)
    return table


def _picture_fit(slide, path: Path, left, top, max_w, max_h):
    from PIL import Image

    with Image.open(path) as image:
        iw, ih = image.size
    scale = min(max_w / iw, max_h / ih)
    width = int(iw * scale)
    height = int(ih * scale)
    slide.shapes.add_picture(str(path), left, top, width=width, height=height)


def build_pptx() -> None:
    prs = Presentation()
    prs.slide_width = Inches(13.333)
    prs.slide_height = Inches(7.5)

    # --- Slide 1: judul -----------------------------------------------------
    s = _slide_blank(prs)
    _rect(s, 0, 0, Inches(13.333), Inches(7.5), PRGB(0x0F, 0x1B, 0x33))
    _rect(s, Inches(0.9), Inches(2.0), Inches(0.09), Inches(2.0), PRGB(*ACCENT))
    _text(s, Inches(1.2), Inches(1.95), Inches(11.0), Inches(0.9),
          "Revisi PBL Machine Learning", size=40, bold=True, color=(255, 255, 255))
    _text(s, Inches(1.2), Inches(2.85), Inches(11.0), Inches(0.6),
          "SmartReceipt Analyzer — Klasifikasi Kategori Item Struk Belanja",
          size=20, color=(0xCB, 0xD5, 0xE1))
    _text(s, Inches(1.2), Inches(3.55), Inches(11.0), Inches(0.5),
          "Rakagali · Aldi · Rijal · Noval", size=16, color=(0x94, 0xA3, 0xB8))
    _text(s, Inches(1.2), Inches(5.6), Inches(11.0), Inches(0.5),
          "Tiga revisi dosen: computer vision, TFLite tanpa JSON, evaluasi SVM RBF",
          size=15, bold=True, color=(0x60, 0xA5, 0xFA))

    # --- Slide 2: permintaan vs status -------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 2, "Yang Diminta Dosen dan Statusnya", "Semua tiga revisi selesai; satu pekerjaan tambahan masih berjalan")
    cards = [
        ("Revisi 1", "Minimalisir noise\ndengan computer vision",
         "Selesai\nMedian despeckle 3×3\nnoise turun 87–99%", PRGB(*GREEN)),
        ("Revisi 2", "Hasil training NB\nbukan JSON",
         "Selesai\n.tflite + .bin\n0 JSON, 2,48 MB", PRGB(*ACCENT)),
        ("Revisi 3", "Laporan SVM RBF\nlengkap",
         "Selesai\npresisi, recall, miss,\nconfusion matrix", PRGB(0x7C, 0x3A, 0xED)),
    ]
    for i, (tag, ask, status, color) in enumerate(cards):
        left = Inches(0.6 + i * 4.12)
        _rect(s, left, Inches(1.6), Inches(3.85), Inches(3.0), PRGB(0xF8, 0xFA, 0xFC))
        _rect(s, left, Inches(1.6), Inches(3.85), Inches(0.1), color)
        _text(s, left + Inches(0.25), Inches(1.85), Inches(3.4), Inches(0.35), tag,
              size=13, bold=True, color=color)
        _text(s, left + Inches(0.25), Inches(2.2), Inches(3.4), Inches(0.9), ask,
              size=15, bold=True, color=INK, line_spacing=1.1)
        _text(s, left + Inches(0.25), Inches(3.25), Inches(3.4), Inches(1.2), status,
              size=13, color=GREY, line_spacing=1.15)
    _text(s, Inches(0.6), Inches(5.0), Inches(12.1), Inches(0.4),
          "Pekerjaan tambahan (belum masuk laporan):", size=14, bold=True, color=INK)
    _bullets(s, Inches(0.6), Inches(5.4), Inches(12.1), Inches(1.6), [
        "Deteksi struk berwarna merah / kuning / biru + binarisasi sadar-warna",
        "Generator struk sintetis 4 palet dan 11 unit test baru",
        "Perbaikan parser OCR: label TOTAL/KEMBALIAN/DISC dan batas footer",
    ], size=13)

    # --- Slide 3: noise -----------------------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 3, "Revisi 1 — Pengurangan Noise dengan Computer Vision",
                  "Median despeckle 3×3 bergerbang outlier, dijalankan sebelum penajaman")
    _picture_fit(s, FIG / "fig_cv_stages.png", Inches(0.55), Inches(1.5), Inches(8.0), Inches(4.6))
    _rect(s, Inches(8.85), Inches(1.55), Inches(3.9), Inches(1.35), PRGB(0xDC, 0xFC, 0xE7))
    _text(s, Inches(9.05), Inches(1.7), Inches(3.5), Inches(0.35), "Hasil terukur", size=13, bold=True, color=GREEN)
    _text(s, Inches(9.05), Inches(2.05), Inches(3.5), Inches(0.8),
          "Citra contoh: 3,48% → 0,44%\nUnit test Dart: 2,84% → 0,01%",
          size=12, color=INK, line_spacing=1.15)
    _bullets(s, Inches(8.85), Inches(3.1), Inches(3.9), Inches(3.2), [
        "Gaussian blur ditolak: menipiskan stroke dan menurunkan akurasi OCR",
        "Aktif hanya bila noise > 1%",
        "Teks tetap utuh: blok teks < 80, kertas > 180",
        "Denoise sebelum sharpen agar bintik tidak diperkuat",
    ], size=11.5, space_after=8)

    # --- Slide 4: TFLite ----------------------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 4, "Revisi 2 — Naive Bayes: JSON ke TFLite",
                  "Artefak deploy: .tflite (bobot) + .bin (kontrak vektorisasi), tanpa JSON model")
    _picture_fit(s, FIG / "fig_tflite_structure.png", Inches(0.55), Inches(1.5), Inches(7.6), Inches(2.5))
    _slide_table(
        s, Inches(0.55), Inches(4.15), Inches(7.6),
        ["Berkas", "Ukuran", "Isi"],
        [
            [".tflite", "1,15 MB", "Dense(15) tanpa softmax"],
            [".bin", "1,33 MB", "SRNB1 + 20.000 vocab + IDF"],
            ["Total", "2,48 MB", "0 JSON"],
        ],
        [Inches(1.6), Inches(1.5), Inches(4.5)], font=11,
    )
    _rect(s, Inches(8.45), Inches(1.55), Inches(4.3), Inches(1.5), PRGB(0xFE, 0xF9, 0xC3))
    _text(s, Inches(8.65), Inches(1.7), Inches(3.9), Inches(0.3), "Bukti konversi tidak mengubah model",
          size=12, bold=True, color=INK)
    _text(s, Inches(8.65), Inches(2.05), Inches(3.9), Inches(0.9),
          "Selisih logit maks 0,000046\nArgmax 100% identik dengan scikit-learn",
          size=12, color=INK, line_spacing=1.15)
    _bullets(s, Inches(8.45), Inches(3.3), Inches(4.3), Inches(3.0), [
        "Skor negatif karena log-probabilitas (selalu ≤ 0); dipakai urutan dan selisih",
        "Posterior mentok 0,999999, jadi keputusan memakai margin ≥ 4,0",
        "Angka +6 pada heatmap = centered log-prob",
        "Runtime tflite_flutter, minSdk 26, plus fallback pure-Dart",
    ], size=11.5, space_after=7)

    # --- Slide 5: SVM RBF ---------------------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 5, "Revisi 3 — Evaluasi SVM RBF",
                  "Tuning di data validasi (C=10, gamma=scale), uji pada 790 baris held-out")
    _slide_table(
        s, Inches(0.55), Inches(1.55), Inches(7.0),
        ["Model", "Akurasi", "Presisi", "Recall", "F1"],
        [list(row) for row in COMPARISON],
        [Inches(2.85), Inches(1.05), Inches(1.0), Inches(1.05), Inches(1.05)], font=10.5,
    )
    _text(s, Inches(0.55), Inches(3.65), Inches(7.0), Inches(0.6),
          "SVM RBF: peringkat 2 akurasi, tetapi peringkat 1 macro-F1 dan presisi.",
          size=13, bold=True, color=GREEN)
    _picture_fit(s, FIG / "fig_per_category.png", Inches(0.4), Inches(4.15), Inches(7.3), Inches(3.1))
    _text(s, Inches(8.05), Inches(1.55), Inches(4.7), Inches(0.4),
          "Persen miss total: 23,42%", size=16, bold=True, color=RED)
    _text(s, Inches(8.05), Inches(1.95), Inches(4.7), Inches(0.35),
          "185 salah dari 790 data uji", size=12, color=GREY)
    _text(s, Inches(8.05), Inches(2.5), Inches(4.7), Inches(0.35),
          "Terkuat", size=12, bold=True, color=GREEN)
    _bullets(s, Inches(8.05), Inches(2.8), Inches(4.7), Inches(1.4), [
        "Pakaian & Fashion — F1 0,943 (miss 6,8%)",
        "Transportasi — F1 0,898 (miss 10,2%)",
        "Tagihan & Utilitas — recall 100%",
    ], size=11.5, space_after=3)
    _text(s, Inches(8.05), Inches(4.15), Inches(4.7), Inches(0.35),
          "Terlemah", size=12, bold=True, color=RED)
    _bullets(s, Inches(8.05), Inches(4.45), Inches(4.7), Inches(2.3), [
        "Kesehatan — F1 0,441 (miss 53,6%)",
        "Minuman — F1 0,475 (miss 52,5%)",
        "Rumah Tangga — F1 0,492 (miss 58,6%)",
        "Makanan jadi magnet: 52 false positive",
    ], size=11.5, space_after=4)

    # --- Slide 6: confusion matrix -----------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 6, "Confusion Matrix dan Pola Kesalahan",
                  "Kesalahan bukan karena model gagal belajar, tetapi kosakata antarkategori tumpang tindih")
    _picture_fit(s, FIG / "fig_confusion.png", Inches(0.5), Inches(1.45), Inches(7.2), Inches(5.6))
    _text(s, Inches(7.95), Inches(1.55), Inches(4.85), Inches(0.35),
          "Sepuluh pasangan salah terbanyak", size=13, bold=True, color=INK)
    _slide_table(
        s, Inches(7.95), Inches(1.95), Inches(4.85),
        ["Aktual → Prediksi", "Jml"],
        [
            ["Rumah Tangga → Elektronik", "14"],
            ["Minuman → Makanan", "12"],
            ["Hiburan & Hobi → Tagihan", "11"],
            ["Pendidikan & ATK → Makanan", "8"],
            ["Makanan → Rumah Tangga", "7"],
            ["Rumah Tangga → Bayi & Anak", "6"],
            ["Kesehatan → Makanan", "6"],
            ["Elektronik → Kesehatan", "6"],
        ],
        [Inches(3.95), Inches(0.9)], font=10.5, row_height=Inches(0.33),
    )
    _text(s, Inches(7.95), Inches(5.0), Inches(4.85), Inches(2.0),
          "Implikasi: kelas minoritas (Kesehatan, Minuman, Rokok) dan nama item "
          "pendek paling rawan. Perbaikan berikutnya: tambah data nyata dan "
          "perkaya aturan normalisasi untuk ketiga kategori tersebut.",
          size=12, color=GREY, line_spacing=1.15)

    # --- Slide 7: tiga branch ----------------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 7, "Perbandingan Tiga Branch Tim",
                  "Ketiga branch saling melengkapi, bukan saling meniadakan")
    _slide_table(
        s, Inches(0.45), Inches(1.5), Inches(12.4),
        ["Aspek", "Aldi (ml/tflite-classifier)", "Rijal (main)", "Raka (raka)"],
        [list(row) for row in BRANCHES],
        [Inches(2.5), Inches(3.35), Inches(3.2), Inches(3.35)], font=9.5, row_height=Inches(0.36),
    )
    _rect(s, Inches(0.45), Inches(5.15), Inches(12.4), Inches(1.75), PRGB(0xEC, 0xFD, 0xF5))
    _text(s, Inches(0.7), Inches(5.3), Inches(11.9), Inches(0.35),
          "Rekomendasi merge menuju rilis final", size=13, bold=True, color=GREEN)
    _bullets(s, Inches(0.7), Inches(5.65), Inches(11.9), Inches(1.2), [
        "Pipeline CV 12 tahap dari Rijal — praproses gambar paling matang",
        "Kontrak .bin + .tflite bebas JSON dari Raka — aset terkecil 2,48 MB, offline",
        "Model Logistic Regression lr_union dari Aldi — akurasi struk nyata CORD tertinggi (80–84%)",
    ], size=11.5, space_after=3)

    # --- Slide 8: pertanyaan ------------------------------------------------
    s = _slide_blank(prs)
    _slide_header(s, 8, "Keterbatasan dan Pertanyaan untuk Dosen", None)
    _text(s, Inches(0.6), Inches(1.5), Inches(5.9), Inches(0.35),
          "Keterbatasan", size=15, bold=True, color=RED)
    _bullets(s, Inches(0.6), Inches(1.95), Inches(5.9), Inches(4.6), [
        "Model produksi masih Naive Bayes; SVM RBF tidak dideploy karena besar",
        "Branch raka belum diuji pada struk asli CORD",
        "CV di branch raka belum selengkap 12 tahap pada branch main",
        "Kategori lemah konsisten: Kesehatan, Minuman, Rumah Tangga",
        "Deteksi struk berwarna belum masuk laporan dan belum di-commit",
    ], size=12.5, space_after=8)
    _rect(s, Inches(6.9), Inches(1.45), Inches(0.02), Inches(5.4), PRGB(0xE2, 0xE8, 0xF0))
    _text(s, Inches(7.2), Inches(1.5), Inches(5.6), Inches(0.35),
          "Pertanyaan", size=15, bold=True, color=ACCENT)
    _bullets(s, Inches(7.2), Inches(1.95), Inches(5.6), Inches(4.6), [
        "Apakah TFLite + .bin sudah memenuhi maksud “bukan JSON”?",
        "Rilis final: merge tiga branch atau cukup satu pendekatan?",
        "Apakah deteksi struk berwarna termasuk lingkup?",
        "Metrik prioritas: akurasi, macro-F1, atau persen miss?",
        "Perlu uji struk asli CORD sebelum sidang?",
    ], size=12.5, space_after=8)

    prs.save(OUT_PPTX)
    print(f"Wrote {OUT_PPTX}")


def main() -> None:
    build_docx()
    build_pptx()


if __name__ == "__main__":
    main()
