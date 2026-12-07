"""Membuat seluruh gambar (visualisasi) untuk laporan revisi.

Jalankan dari folder ``ML/revisi``:

    python make_figures.py

Gambar disimpan di ``figures/`` lalu disisipkan ke laporan oleh ``build_report.py``.
"""

from __future__ import annotations

import struct
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
FIG = HERE / "figures"
FIG.mkdir(exist_ok=True)
ASSETS = HERE.parent.parent / "smart_receipt" / "assets"
UTS = HERE.parent / "uts"
sys.path.insert(0, str(UTS))

import pipeline_utils as pu  # noqa: E402

plt.rcParams.update(
    {
        "font.family": "DejaVu Sans",
        "font.size": 9,
        "axes.titlesize": 11,
        "axes.titleweight": "bold",
    }
)

INK = "#1f2a44"
ACCENT = "#2563eb"
ACCENT2 = "#16a34a"
WARN = "#dc2626"
PAPER = "#f8fafc"


def _save(fig, name: str) -> None:
    path = FIG / name
    fig.savefig(path, dpi=170, bbox_inches="tight", facecolor="white")
    plt.close(fig)
    print(f"  {name}")


# ---------------------------------------------------------------------------
# 1. Diagram pipeline end-to-end
# ---------------------------------------------------------------------------
def fig_pipeline() -> None:
    fig, ax = plt.subplots(figsize=(13, 5.2))
    ax.set_xlim(0, 100)
    ax.set_ylim(0, 40)
    ax.axis("off")

    stages = [
        ("1. Foto Struk", "Kamera / galeri\n(JPEG)"),
        ("2. Praproses CV", "rotate • cahaya\n• DENOISE • tajam"),
        ("3. OCR", "ML Kit\n→ teks mentah"),
        ("4. Praproses\nTeks", "case fold • buang\nharga • singkatan"),
        ("5. TF-IDF", "char_wb 2–4 gram\nL2 norm (20.000)"),
        ("6. Naive Bayes", "TFLite Dense(15)\n→ logit skor"),
        ("7. Keputusan", "margin ≥ 4.0?\nkategori / review"),
    ]
    n = len(stages)
    box_w, box_h = 12.4, 11
    gap = (100 - n * box_w) / (n + 1)
    colors = ["#e0f2fe", "#dcfce7", "#fef9c3", "#fce7f3", "#ede9fe", "#dbeafe", "#fee2e2"]
    for i, (title, sub) in enumerate(stages):
        x = gap + i * (box_w + gap)
        y = 18
        box = FancyBboxPatch(
            (x, y), box_w, box_h,
            boxstyle="round,pad=0.4,rounding_size=1.2",
            linewidth=1.4, edgecolor=INK, facecolor=colors[i],
        )
        ax.add_patch(box)
        ax.text(x + box_w / 2, y + box_h - 3.4, title, ha="center", va="center",
                fontsize=8.8, fontweight="bold", color=INK, linespacing=1.1)
        ax.text(x + box_w / 2, y + 3.9, sub, ha="center", va="center",
                fontsize=6.9, color="#334155", linespacing=1.35)
        if i < n - 1:
            ax.add_patch(
                FancyArrowPatch(
                    (x + box_w + 0.15, y + box_h / 2),
                    (x + box_w + gap - 0.15, y + box_h / 2),
                    arrowstyle="-|>", mutation_scale=16, color=ACCENT, linewidth=1.8,
                )
            )

    # Highlight the two revised stages without crossing any box.
    ax.annotate(
        "REVISI: denoising\ncomputer vision",
        xy=(gap + 1 * (box_w + gap) + box_w / 2, 18),
        xytext=(gap + 1 * (box_w + gap) + box_w / 2, 5.5),
        ha="center", va="top", fontsize=8, color=ACCENT2, fontweight="bold",
        arrowprops=dict(arrowstyle="-|>", color=ACCENT2, lw=1.5),
    )
    ax.annotate(
        "REVISI: model TFLite\n(bukan JSON)",
        xy=(gap + 5 * (box_w + gap) + box_w / 2, 29),
        xytext=(gap + 5 * (box_w + gap) + box_w / 2, 35),
        ha="center", va="bottom", fontsize=8, color=WARN, fontweight="bold",
        arrowprops=dict(arrowstyle="-|>", color=WARN, lw=1.5),
    )
    ax.text(50, 39.6, "Pipeline SmartReceipt: dari foto struk sampai kategori",
            ha="center", fontsize=13, fontweight="bold", color=INK)
    _save(fig, "fig_pipeline.png")


# ---------------------------------------------------------------------------
# 2. Sebaran kelas dataset
# ---------------------------------------------------------------------------
def fig_dataset() -> None:
    frame = pd.read_csv(UTS.parent / "Dataset_SmartReceipt_Sintetis.csv")
    counts = frame["kategori"].value_counts().sort_values()
    fig, ax = plt.subplots(figsize=(8, 5))
    bars = ax.barh(counts.index, counts.values, color=ACCENT, alpha=0.85)
    for bar, value in zip(bars, counts.values):
        ax.text(value + 8, bar.get_y() + bar.get_height() / 2, str(value),
                va="center", fontsize=8)
    ax.set_xlabel("Jumlah baris")
    ax.set_title("Sebaran 15 kelas pada dataset utama (6.026 baris)")
    ax.set_xlim(0, counts.max() * 1.12)
    ax.grid(axis="x", alpha=0.25)
    _save(fig, "fig_dataset.png")


# ---------------------------------------------------------------------------
# 3. Tahap computer vision (denoise) - contoh visual
# ---------------------------------------------------------------------------
def _make_receipt(size=(560, 260), noise=0.05, seed=11):
    image = Image.new("RGB", size, "white")
    draw = ImageDraw.Draw(image)
    try:
        font = ImageFont.truetype("arial.ttf", 26)
        small = ImageFont.truetype("arial.ttf", 20)
    except OSError:
        font = ImageFont.load_default()
        small = font
    lines = [
        "TOKO SEJAHTERA",
        "INDOMIE GORENG   3.500",
        "AQUA 600ML       4.000",
        "TOTAL           7.500",
    ]
    y = 30
    for i, line in enumerate(lines):
        draw.text((30, y), line, fill="black", font=font if i == 0 else small)
        y += 45

    rng = np.random.default_rng(seed)
    arr = np.asarray(image).copy()
    h, w, _ = arr.shape
    mask = rng.random((h, w)) < noise
    salt = rng.random((h, w)) < 0.5
    arr[mask & salt] = 0
    arr[mask & ~salt] = 255
    return Image.fromarray(arr)


def _median_despeckle(image: Image.Image, threshold=60) -> Image.Image:
    arr = np.asarray(image).astype(np.int32)
    lum = (arr[..., 0] * 299 + arr[..., 1] * 587 + arr[..., 2] * 114) // 1000
    h, w = lum.shape
    padded = np.pad(lum, 1, mode="edge")
    padded_rgb = np.pad(arr, ((1, 1), (1, 1), (0, 0)), mode="edge")

    neighbours = np.stack(
        [padded[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)],
        axis=-1,
    )
    neighbours_rgb = np.stack(
        [padded_rgb[dy:dy + h, dx:dx + w, :] for dy in range(3) for dx in range(3)],
        axis=-2,
    )
    median = np.median(neighbours, axis=-1)
    noise_mask = np.abs(lum - median) > threshold

    # For each noisy pixel pick the neighbour whose luminance is closest to the
    # median and copy its colour (mirrors the Dart ImageDenoiser).
    idx = np.argmin(np.abs(neighbours - median[..., None]), axis=-1)
    picked = np.take_along_axis(neighbours_rgb, idx[..., None, None], axis=-2)[..., 0, :]
    out = np.where(noise_mask[..., None], picked, arr)
    return Image.fromarray(out.astype(np.uint8))


def _binarize(image: Image.Image) -> Image.Image:
    gray = np.asarray(image.convert("L")).astype(np.float32)
    threshold = np.median(gray) * 0.85
    return Image.fromarray(np.where(gray < threshold, 0, 255).astype(np.uint8))


def _sharpen(image: Image.Image) -> Image.Image:
    return image.filter(ImageFilter.UnsharpMask(radius=2, percent=150, threshold=3))


def _noise_ratio(image: Image.Image, threshold=60) -> float:
    lum = np.asarray(image.convert("L")).astype(np.int32)
    h, w = lum.shape
    padded = np.pad(lum, 1, mode="edge")
    window = np.stack(
        [padded[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)],
        axis=-1,
    )
    median = np.median(window, axis=-1)
    return float(np.mean(np.abs(lum - median) > threshold))


def fig_cv_stages() -> None:
    noisy = _make_receipt()
    gray = noisy.convert("L").convert("RGB")
    denoised = _median_despeckle(noisy)
    sharp = _sharpen(denoised)
    binary = _binarize(sharp)

    panels = [
        ("(a) Foto asli + noise 5%", noisy),
        ("(b) Grayscale", gray),
        ("(c) Setelah median despeckle", denoised),
        ("(d) Tajam + binarisasi", binary),
    ]
    fig, axes = plt.subplots(2, 2, figsize=(10, 5.6))
    for ax, (title, im) in zip(axes.ravel(), panels):
        ax.imshow(im, cmap="gray" if im.mode == "L" else None)
        ax.set_title(title, fontsize=9)
        ax.axis("off")
    before = _noise_ratio(noisy)
    after = _noise_ratio(denoised)
    fig.suptitle(
        f"Tahap praproses computer vision — noise {before*100:.2f}% → {after*100:.2f}%",
        fontsize=12, fontweight="bold",
    )
    fig.tight_layout()
    _save(fig, "fig_cv_stages.png")


# ---------------------------------------------------------------------------
# 4. Contoh praproses teks
# ---------------------------------------------------------------------------
def fig_text_stages() -> None:
    prep = pu.TextPreprocessor()
    samples = [
        "INDOMIE GRG SPL 85G",
        "AQUA BTL 600ML Rp 4.500",
        "635110203830 INDOMIE AYAM BAWAN",
        "PARACETAMOL 2PCS",
        "PERTAMAX 10LTR",
        "GUDANG GARAM S",
    ]
    rows = [(s, prep.normalize(s)) for s in samples]

    fig, ax = plt.subplots(figsize=(9, 0.6 * len(rows) + 1.4))
    ax.axis("off")
    ax.set_title("Contoh hasil praproses teks (OCR → teks bersih)", pad=12)
    ax.text(0.02, 0.95, "Teks struk asli", fontweight="bold", fontsize=9, transform=ax.transAxes)
    ax.text(0.52, 0.95, "Hasil normalisasi", fontweight="bold", fontsize=9, transform=ax.transAxes)
    for i, (raw, clean) in enumerate(rows):
        y = 0.82 - i * (0.78 / len(rows))
        ax.text(0.02, y, raw, fontsize=8.5, family="monospace", color=INK, transform=ax.transAxes)
        ax.annotate("", xy=(0.50, y + 0.02), xytext=(0.42, y + 0.02),
                    arrowprops=dict(arrowstyle="-|>", color=ACCENT))
        ax.text(0.52, y, clean if clean else "(kosong)", fontsize=8.5,
                family="monospace", color=ACCENT2, transform=ax.transAxes)
    _save(fig, "fig_text_stages.png")


# ---------------------------------------------------------------------------
# 5. Struktur TFLite + isi .bin
# ---------------------------------------------------------------------------
def fig_tflite_structure() -> None:
    fig, ax = plt.subplots(figsize=(12, 4.6))
    ax.set_xlim(0, 100)
    ax.set_ylim(0, 40)
    ax.axis("off")

    def box(x, y, w, h, title, body, color):
        ax.add_patch(FancyBboxPatch((x, y), w, h,
                     boxstyle="round,pad=0.4,rounding_size=1.2",
                     linewidth=1.3, edgecolor=INK, facecolor=color))
        ax.text(x + w / 2, y + h - 2.6, title, ha="center", fontsize=9,
                fontweight="bold", color=INK)
        ax.text(x + w / 2, y + h / 2 - 1.5, body, ha="center", va="center",
                fontsize=7.4, color="#334155", linespacing=1.4)

    box(2, 15, 22, 14, "INPUT", "tensor float32\nshape [1, 20000]\n= vektor TF-IDF L2", "#e0f2fe")
    box(31, 15, 24, 14, "LAYER Dense(15)", "FULLY_CONNECTED\nweights [20000,15]\nbias [15]", "#ede9fe")
    box(62, 15, 22, 14, "OUTPUT", "tensor float32\nshape [1, 15]\n= logit skor kelas", "#dcfce7")

    ax.add_patch(FancyArrowPatch((24, 22), (31, 22), arrowstyle="-|>",
                 mutation_scale=16, color=ACCENT, linewidth=1.8))
    ax.add_patch(FancyArrowPatch((55, 22), (62, 22), arrowstyle="-|>",
                 mutation_scale=16, color=ACCENT, linewidth=1.8))
    ax.text(50, 36, "Isi model_kategori_produk.tflite (1.173 KB)",
            ha="center", fontsize=12, fontweight="bold", color=INK)
    ax.text(50, 8, "logit = class_log_prior + feature_log_prob · x   (tanpa softmax)",
            ha="center", fontsize=9, style="italic", color=WARN)
    _save(fig, "fig_tflite_structure.png")


def fig_bin_layout() -> None:
    fields = [
        ("magic 'SRNB1'", "5 byte"),
        ("ngram min, max", "uint16 ×2"),
        ("flag preprocessing", "uint8"),
        ("review_margin", "float32"),
        ("jumlah kelas", "uint16"),
        ("nama kelas (×15)", "uint16 len + utf8"),
        ("jumlah vocabulary", "uint32"),
        ("istilah n-gram (×20000)", "uint16 len + utf8"),
        ("idf[20000]", "float32"),
        ("class_log_prior[15]", "float32"),
        ("feature_log_prob[15×20000]", "float32"),
    ]
    fig, ax = plt.subplots(figsize=(9, 0.5 * len(fields) + 1.2))
    ax.axis("off")
    ax.set_title("Tata letak berkas model_kategori_produk.bin (1.360 KB)", pad=12)
    for i, (name, kind) in enumerate(fields):
        y = 1 - i / len(fields)
        ax.add_patch(FancyBboxPatch((0.02, y - 0.035), 0.62, 0.06,
                     boxstyle="round,pad=0.006", linewidth=1,
                     edgecolor=INK, facecolor="#f1f5f9"))
        ax.text(0.05, y, name, fontsize=8.5, va="center")
        ax.text(0.70, y, kind, fontsize=8.5, va="center", color=ACCENT,
                family="monospace")
    _save(fig, "fig_bin_layout.png")


# ---------------------------------------------------------------------------
# 6. Heatmap bobot TFLite + contoh inferensi
# ---------------------------------------------------------------------------
def _read_bin(path: Path):
    raw = path.read_bytes()
    off = 0
    assert raw[:5] == b"SRNB1"
    off += 5
    min_n, max_n = struct.unpack_from("<HH", raw, off)
    off += 4
    pre = raw[off]
    off += 1
    margin = struct.unpack_from("<f", raw, off)[0]
    off += 4
    n_class = struct.unpack_from("<H", raw, off)[0]
    off += 2
    classes = []
    for _ in range(n_class):
        ln = struct.unpack_from("<H", raw, off)[0]
        off += 2
        classes.append(raw[off:off + ln].decode("utf-8"))
        off += ln
    n_vocab = struct.unpack_from("<I", raw, off)[0]
    off += 4
    terms = []
    for _ in range(n_vocab):
        ln = struct.unpack_from("<H", raw, off)[0]
        off += 2
        terms.append(raw[off:off + ln].decode("utf-8"))
        off += ln
    idf = np.frombuffer(raw, dtype="<f4", count=n_vocab, offset=off).copy()
    off += n_vocab * 4
    prior = np.frombuffer(raw, dtype="<f4", count=n_class, offset=off).copy()
    off += n_class * 4
    flp = np.frombuffer(raw, dtype="<f4", count=n_class * n_vocab, offset=off).copy()
    flp = flp.reshape(n_class, n_vocab)
    return dict(min_n=min_n, max_n=max_n, pre=pre, margin=margin,
                classes=classes, terms=terms, idf=idf, prior=prior, flp=flp)


def fig_tflite_weights() -> None:
    data = _read_bin(ASSETS / "model_kategori_produk.bin")
    flp = data["flp"]
    classes = data["classes"]
    terms = data["terms"]

    # For every class, rank terms by how much more likely they are in that class
    # than in the average of the others. That surfaces the "signature" n-grams.
    score = flp - flp.mean(axis=0, keepdims=True)
    top_k = 5
    cells = []
    for c in range(len(classes)):
        order = np.argsort(score[c])[::-1][:top_k]
        cells.append([(terms[i].strip() or repr(terms[i]), score[c, i]) for i in order])

    fig, ax = plt.subplots(figsize=(11, 7.6))
    ax.axis("off")
    ax.set_title("N-gram paling khas untuk tiap kelas (bobot TFLite)\n"
                 "diurutkan dari bukti terkuat; angka = kelebihan log-prob vs kelas lain",
                 pad=14, fontsize=11)
    ax.set_xlim(0, top_k + 1.4)
    ax.set_ylim(0, len(classes) + 0.6)

    for c, row in enumerate(cells):
        y = len(classes) - c
        ax.add_patch(FancyBboxPatch((0.02, y - 0.42), 1.0, 0.84,
                     boxstyle="round,pad=0.02", linewidth=0.8,
                     edgecolor=INK, facecolor="#e0f2fe"))
        ax.text(0.52, y, classes[c], ha="center", va="center", fontsize=8.2,
                fontweight="bold", color=INK)
        for rank, (term, value) in enumerate(row):
            x = 1.15 + rank
            shade = min(max(value / 3.0, 0.0), 1.0)
            color = plt.cm.Reds(0.25 + 0.6 * shade)
            ax.add_patch(FancyBboxPatch((x, y - 0.40), 0.92, 0.80,
                         boxstyle="round,pad=0.02", linewidth=0.6,
                         edgecolor="#cbd5e1", facecolor=color))
            ax.text(x + 0.46, y + 0.16, term, ha="center", va="center",
                    fontsize=8.0, family="monospace", color="white",
                    fontweight="bold")
            ax.text(x + 0.46, y - 0.20, f"+{value:.2f}", ha="center", va="center",
                    fontsize=6.6, color="white")
    _save(fig, "fig_tflite_weights.png")


def fig_inference() -> None:
    import joblib

    pipeline = joblib.load(HERE.parent / "model_kategori_produk.joblib")
    tfidf = pipeline.named_steps["tfidf"]
    nb = pipeline.named_steps["nb"]

    text = "INDOMIE GORENG"
    vec = tfidf.transform([text])
    scores = nb.decision_function(vec)[0] if hasattr(nb, "decision_function") else None
    if scores is None:
        scores = nb.feature_log_prob_ @ vec.toarray()[0] + nb.class_log_prior_
    order = np.argsort(scores)[::-1][:6]
    labels = [nb.classes_[i] for i in order]
    values = scores[order]

    fig, ax = plt.subplots(figsize=(8.4, 3.9))
    colors = [ACCENT2 if i == 0 else "#94a3b8" for i in range(len(labels))]
    bars = ax.barh(labels[::-1], values[::-1], color=colors[::-1])
    lo = min(values) * 1.08
    for bar, value in zip(bars, values[::-1]):
        ax.text(value - 0.4, bar.get_y() + bar.get_height() / 2, f"{value:.2f}",
                va="center", ha="right", fontsize=8, color="white", fontweight="bold")
    ax.set_xlim(lo, 0)
    ax.set_xlabel("Skor log-joint Naive Bayes (semakin tinggi semakin yakin)")
    ax.set_title(f'Contoh inferensi TFLite untuk "{text}"\ntop-1: {labels[0]}',
                 fontsize=11)
    ax.grid(axis="x", alpha=0.25)
    margin = values[0] - values[1]
    verdict = "diterima" if margin >= 4 else "Perlu Review"
    ax.text(0.02, 0.06, f"margin top-1 vs top-2 = {margin:.2f} → {verdict}",
            transform=ax.transAxes, fontsize=8.5, color=INK,
            bbox=dict(boxstyle="round", facecolor="#fef9c3", edgecolor=INK))
    fig.tight_layout()
    _save(fig, "fig_inference.png")


# ---------------------------------------------------------------------------
# 7. Perbandingan model, per kategori, confusion matrix
# ---------------------------------------------------------------------------
def fig_model_comparison() -> None:
    df = pd.read_csv(UTS / "hasil_perbandingan.csv").sort_values("Akurasi", ascending=False)
    fig, ax = plt.subplots(figsize=(9, 4.2))
    x = np.arange(len(df))
    width = 0.38
    ax.bar(x - width / 2, df["Akurasi"], width, label="Akurasi", color=ACCENT)
    ax.bar(x + width / 2, df["F1-Score (macro)"], width, label="Macro-F1", color=ACCENT2)
    ax.set_xticks(x)
    ax.set_xticklabels([m.replace(" (", "\n(") for m in df["Model"]], fontsize=8)
    ax.set_ylim(0.6, 0.85)
    ax.set_ylabel("Skor")
    ax.set_title("Perbandingan lima model pada data uji (790 baris)")
    ax.legend(loc="lower right")
    ax.grid(axis="y", alpha=0.25)
    for i, (acc, f1) in enumerate(zip(df["Akurasi"], df["F1-Score (macro)"])):
        ax.text(i - width / 2, acc + 0.004, f"{acc*100:.1f}", ha="center", fontsize=7.5)
        ax.text(i + width / 2, f1 + 0.004, f"{f1:.3f}", ha="center", fontsize=7.5)
    fig.tight_layout()
    _save(fig, "fig_model_comparison.png")


def fig_per_category() -> None:
    df = pd.read_csv(HERE / "hasil_svm_rbf_per_kategori.csv").sort_values("F1")
    fig, ax = plt.subplots(figsize=(9, 5.2))
    colors = [WARN if f < 0.55 else "#f59e0b" if f < 0.8 else ACCENT2 for f in df["F1"]]
    bars = ax.barh(df["Kategori"], df["F1"], color=colors, alpha=0.9)
    for bar, f1 in zip(bars, df["F1"]):
        ax.text(f1 + 0.01, bar.get_y() + bar.get_height() / 2, f"{f1:.3f}",
                va="center", fontsize=7.5)
    ax.set_xlim(0, 1.08)
    ax.set_xlabel("F1-score")
    ax.set_title("F1 per kategori SVM RBF (merah < 0,55, kuning < 0,80)")
    ax.grid(axis="x", alpha=0.25)
    fig.tight_layout()
    _save(fig, "fig_per_category.png")


def fig_confusion() -> None:
    cm = pd.read_csv(HERE / "confusion_svm_rbf.csv", index_col=0)
    cm.index = [i.replace("Aktual: ", "") for i in cm.index]
    cm.columns = [c.replace("Prediksi: ", "") for c in cm.columns]
    norm = cm.div(cm.sum(axis=1).replace(0, 1), axis=0)

    fig, ax = plt.subplots(figsize=(10, 8))
    im = ax.imshow(norm.values, cmap="Blues", vmin=0, vmax=1)
    ax.set_xticks(range(len(cm.columns)))
    ax.set_yticks(range(len(cm.index)))
    ax.set_xticklabels(cm.columns, rotation=45, ha="right", fontsize=7.5)
    ax.set_yticklabels(cm.index, fontsize=7.5)
    ax.set_xlabel("Prediksi")
    ax.set_ylabel("Aktual")
    ax.set_title("Confusion matrix SVM RBF (baris dinormalisasi)")
    for i in range(len(cm.index)):
        for j in range(len(cm.columns)):
            value = cm.values[i, j]
            if value:
                ax.text(j, i, str(int(value)), ha="center", va="center",
                        fontsize=6.5,
                        color="white" if norm.values[i, j] > 0.5 else INK)
    fig.colorbar(im, ax=ax, fraction=0.03, pad=0.02, label="Proporsi per baris")
    fig.tight_layout()
    _save(fig, "fig_confusion.png")


def fig_svm_margin() -> None:
    """Illustrasi konsep margin RBF vs linear (2D sintetis)."""
    rng = np.random.default_rng(3)
    t = np.linspace(0, np.pi, 60)
    inner = np.c_[np.cos(t) * 0.6, np.sin(t) * 0.6] + rng.normal(0, 0.05, (60, 2))
    outer = np.c_[np.cos(t) * 1.4, np.sin(t) * 1.4] + rng.normal(0, 0.08, (60, 2))
    fig, ax = plt.subplots(figsize=(5.2, 4.6))
    ax.scatter(inner[:, 0], inner[:, 1], s=14, color=ACCENT, label="Kelas A")
    ax.scatter(outer[:, 0], outer[:, 1], s=14, color=WARN, label="Kelas B")
    xx, yy = np.meshgrid(np.linspace(-2, 2, 200), np.linspace(-2, 2, 200))
    r = np.sqrt(xx**2 + yy**2)
    ax.contour(xx, yy, r, levels=[1.0], colors=[ACCENT2], linewidths=2)
    ax.set_title("Kernel RBF memisahkan pola melingkar\nyang tidak bisa dipisah linear")
    ax.set_xlim(-2, 2)
    ax.set_ylim(-2, 2)
    ax.set_aspect("equal")
    ax.legend(loc="upper right", fontsize=8)
    ax.grid(alpha=0.2)
    fig.tight_layout()
    _save(fig, "fig_svm_margin.png")


# ---------------------------------------------------------------------------
# 13. Visualisasi matriks pemenuhan revisi 3 branch
# ---------------------------------------------------------------------------
def fig_branch_matrix() -> None:
    """Kartu perbandingan visual antar tiga branch tim."""
    fig, ax = plt.subplots(figsize=(12.6, 7.1))
    ax.set_xlim(0, 100)
    ax.set_ylim(-2.8, 74)
    ax.axis("off")

    ax.text(
        50, 71.2,
        "Peta Perbandingan Tiga Pendekatan Revisi Tim (PBL SmartReceipt)",
        ha="center", va="center", fontsize=13.5, fontweight="bold", color=INK,
    )
    ax.text(
        50, 67.6,
        "Ringkasan status pemenuhan tiap aspek revisi berdasarkan artefak aktual pada masing-masing branch",
        ha="center", va="center", fontsize=9, color="#475569",
    )

    col_x = [1.5, 22.0, 48.2, 74.4]
    col_w = [19.5, 25.0, 25.0, 24.4]
    headers = [
        ("Aspek Revisi", "", "#1e293b", "white"),
        ("ml/tflite-classifier", "Aldi · commit e0ec469", "#1d4ed8", "white"),
        ("main", "Rijal · commit 6ecaee2", "#0f766e", "white"),
        ("raka", "Raka · commit 449e832", "#15803d", "white"),
    ]
    hy, hh = 57.5, 7.2
    for x, w, (title, sub, bg, fg) in zip(col_x, col_w, headers):
        ax.add_patch(
            FancyBboxPatch(
                (x, hy), w, hh,
                boxstyle="round,pad=0.25,rounding_size=0.9",
                linewidth=0, facecolor=bg,
            )
        )
        if sub:
            ax.text(x + w / 2, hy + hh * 0.65, title, ha="center", va="center",
                    fontsize=9.5, fontweight="bold", color=fg)
            ax.text(x + w / 2, hy + hh * 0.27, sub, ha="center", va="center",
                    fontsize=7.6, color="#e2e8f0")
        else:
            ax.text(x + w / 2, hy + hh / 2, title, ha="center", va="center",
                    fontsize=9.8, fontweight="bold", color=fg)

    # Status styles: (pill_bg, pill_fg, card_bg, border)
    STYLES = {
        "good": ("#15803d", "white", "#f0fdf4", "#86efac"),
        "info": ("#1d4ed8", "white", "#eff6ff", "#93c5fd"),
        "warn": ("#b45309", "white", "#fffbeb", "#fcd34d"),
        "miss": ("#b91c1c", "white", "#fef2f2", "#fca5a5"),
    }

    rows = [
        (
            "Minimalisir Noise\n(Computer Vision)",
            ("warn", "PARSIAL", "Flattening & parser OCR\n(tanpa median despeckle)"),
            ("good", "TERLENGKAP (12 TAHAP)", "Shadow, MAD, median, CLAHE,\nhomography, morfologi, deskew"),
            ("good", "TERUKUR", "Median despeckle 3×3;\nnoise turun 87,4% – 99,6%"),
        ),
        (
            "Ekspor Model\nke TFLite",
            ("info", "TFLITE (LR)", "Dense(15, softmax) + flutter_litert\nlatensi 0,079 ms/item"),
            ("miss", "BELUM TFLITE", "Jembatan .joblib → .json\n(inferensi pure Dart)"),
            ("good", "TFLITE (NB)", "Dense(15) tanpa softmax +\ntflite_flutter (< 5 ms/item)"),
        ),
        (
            "Bebas JSON\n& Ukuran Aset",
            ("warn", "MASIH ADA JSON", "Total 6,64 MB (masih bawa\nvectorizer JSON 4,89 MB)"),
            ("miss", "MASIH JSON", "Total 2,87 MB\n(1 berkas model JSON)"),
            ("good", "100% BINER (TERKECIL)", "Total 2,48 MB (.tflite 1,15 MB\n+ .bin 1,33 MB; 0 JSON)"),
        ),
        (
            "Model Produksi\n& Fitur",
            ("good", "REGRESI LOGISTIK", "lr_union (char+word, 30rb fitur)\n+ catalog lookup"),
            ("info", "NAIVE BAYES", "Multinomial NB (char_wb 2–5,\n20rb fitur, margin 4,0)"),
            ("info", "NAIVE BAYES", "Multinomial NB (char_wb 2–4,\n20rb fitur, margin 4,0)"),
        ),
        (
            "Evaluasi\nSVM RBF",
            ("info", "LAPORAN SAJA", "Acc 79,51% · F1 0,7706 (n=781)\n(tak deploy; SV ≈ 2,0 GB)"),
            ("warn", "SKRIP SAJA", "Acc 77,34% · F1 0,7459 (n=781)\n(belum implementasi ke app)"),
            ("good", "LENGKAP + ANALISIS", "Acc 76,58% · F1 0,7426 (n=790)\n+ miss & CM 15 kategori"),
        ),
        (
            "Uji Struk Asli\n(CORD, n=182)",
            ("good", "UNGGUL (80–84%)", "lr_union 80,2%–84,1%\n(accepted > 90%)"),
            ("info", "SUDAH DIUJI (71,4%)", "NB 71,43% (accepted 84,25%)\n+ skenario noise"),
            ("warn", "BELUM DIUJI CORD", "Fokus held-out UTS (n=790)\n& uji unit biner/TFLite"),
        ),
    ]

    row_h = 8.0
    gap_y = 1.0
    top_y = hy - 1.5

    for r_idx, (label, c_aldi, c_rijal, c_raka) in enumerate(rows):
        y = top_y - (r_idx + 1) * row_h - r_idx * gap_y
        # Left aspect label box
        ax.add_patch(
            FancyBboxPatch(
                (col_x[0], y), col_w[0], row_h,
                boxstyle="round,pad=0.2,rounding_size=0.7",
                linewidth=1.0, edgecolor="#cbd5e1", facecolor="#f8fafc",
            )
        )
        ax.text(
            col_x[0] + col_w[0] / 2, y + row_h / 2, label,
            ha="center", va="center", fontsize=8.5, fontweight="bold",
            color=INK, linespacing=1.25,
        )

        for c_idx, (status, badge, desc) in enumerate([c_aldi, c_rijal, c_raka], start=1):
            p_bg, p_fg, c_bg, border = STYLES[status]
            x, w = col_x[c_idx], col_w[c_idx]
            ax.add_patch(
                FancyBboxPatch(
                    (x, y), w, row_h,
                    boxstyle="round,pad=0.2,rounding_size=0.7",
                    linewidth=1.1, edgecolor=border, facecolor=c_bg,
                )
            )
            # Status badge pill
            pill_w = min(w - 2.2, max(11.0, len(badge) * 0.85 + 2.4))
            pill_h = 2.25
            px = x + (w - pill_w) / 2
            py = y + row_h - pill_h - 0.65
            ax.add_patch(
                FancyBboxPatch(
                    (px, py), pill_w, pill_h,
                    boxstyle="round,pad=0.1,rounding_size=0.6",
                    linewidth=0, facecolor=p_bg,
                )
            )
            ax.text(
                x + w / 2, py + pill_h / 2, badge,
                ha="center", va="center", fontsize=6.9, fontweight="bold", color=p_fg,
            )
            ax.text(
                x + w / 2, y + 2.55, desc,
                ha="center", va="center", fontsize=7.2, color="#1e293b", linespacing=1.25,
            )

    # Legend footer (generous gap below last row, evenly spaced)
    legend_items = [
        (10.0, "good", "Tuntas / Unggul"),
        (30.5, "info", "Tersedia / Baik"),
        (50.5, "warn", "Sebagian / Perlu Lanjutan"),
        (76.0, "miss", "Belum Terpenuhi"),
    ]
    for lx, st, lbl in legend_items:
        p_bg, _, _, _ = STYLES[st]
        ax.add_patch(
            FancyBboxPatch(
                (lx, -1.6), 2.2, 1.5,
                boxstyle="round,pad=0.05,rounding_size=0.4",
                linewidth=0, facecolor=p_bg,
            )
        )
        ax.text(lx + 3.0, -0.85, lbl, ha="left", va="center", fontsize=8.2, color="#334155")

    _save(fig, "fig_branch_matrix.png")


# ---------------------------------------------------------------------------
# 14. Grafik perbandingan metrik & ukuran aset 3 branch
# ---------------------------------------------------------------------------
def fig_branch_metrics() -> None:
    """Dua panel: (kiri) kinerja model tiap branch, (kanan) ukuran & jenis aset app."""
    fig, (ax1, ax2) = plt.subplots(
        1, 2, figsize=(13.2, 5.2), gridspec_kw={"width_ratios": [1.35, 1.0]}
    )

    # --- Panel Kiri: Akurasi & Macro-F1 (15 kelas) ---
    labels = [
        "Aldi\nLR Union\n(prod)",
        "Aldi\nSVM RBF\n(lap)",
        "Rijal\nNB\n(prod)",
        "Rijal\nSVM RBF\n(lap)",
        "Raka\nNB TFLite\n(prod)",
        "Raka\nSVM RBF\n(lap)",
    ]
    acc = [0.7490, 0.7951, 0.7234, 0.7734, 0.7418, 0.7658]
    f1 = [0.7094, 0.7706, 0.6833, 0.7459, 0.7063, 0.7426]

    x = np.arange(len(labels))
    width = 0.36
    b1 = ax1.bar(x - width / 2, [v * 100 for v in acc], width, label="Akurasi 15 kelas (%)", color=ACCENT, alpha=0.9)
    b2 = ax1.bar(x + width / 2, [v * 100 for v in f1], width, label="Macro-F1 × 100", color=ACCENT2, alpha=0.88)

    for bar, v in zip(b1, acc):
        ax1.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 0.7,
                 f"{v*100:.1f}%".replace(".", ","), ha="center", va="bottom",
                 fontsize=7.3, fontweight="bold", color=INK)
    for bar, v in zip(b2, f1):
        ax1.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 0.7,
                 f"{v:.3f}".replace(".", ","), ha="center", va="bottom",
                 fontsize=7.0, color="#166534")

    # Group dividers and split annotations
    for sep in (1.5, 3.5):
        ax1.axvline(sep, color="#94a3b8", linestyle="--", linewidth=1.0, alpha=0.7)
    group_notes = [
        (0.5, "Split n=781 · CORD: 80,2%–84,1%"),
        (2.5, "Split n=781 · CORD: 71,4%"),
        (4.5, "Split UTS n=790"),
    ]
    for gx, note in group_notes:
        ax1.text(gx, 86.2, note, ha="center", va="center", fontsize=7.2,
                 color="#334155",
                 bbox=dict(boxstyle="round,pad=0.28", facecolor="#f1f5f9", edgecolor="#cbd5e1", lw=0.8))

    ax1.set_xticks(x)
    ax1.set_xticklabels(labels, fontsize=7.8)
    ax1.set_ylim(55, 95)
    ax1.set_ylabel("Skor (% / F1×100)", fontsize=8.8)
    ax1.set_title("(a) Perbandingan Kinerja Model per Branch*", fontsize=10.5, fontweight="bold", color=INK, pad=10)
    ax1.legend(loc="upper center", ncol=2, fontsize=7.8, framealpha=0.95, bbox_to_anchor=(0.5, 0.99))
    ax1.grid(axis="y", alpha=0.25)
    ax1.spines["top"].set_visible(False)
    ax1.spines["right"].set_visible(False)

    # --- Panel Kanan: Ukuran & Komposisi Aset di smart_receipt/assets/ ---
    branches = [
        "Raka\n(raka)",
        "Rijal\n(main)",
        "Aldi\n(ml/tflite-classifier)",
    ]
    tflite_mb = np.array([1.15, 0.00, 1.72])
    bin_mb = np.array([1.33, 0.00, 0.00])
    json_mb = np.array([0.00, 2.87, 4.92])  # Aldi: 4.89 vectorizer + 0.03 katalog

    y = np.arange(len(branches))
    bar_h = 0.50
    ax2.barh(y, tflite_mb, height=bar_h, label=".tflite (model biner)", color="#2563eb")
    ax2.barh(y, bin_mb, left=tflite_mb, height=bar_h, label=".bin (kontrak biner)", color="#16a34a")
    ax2.barh(y, json_mb, left=tflite_mb + bin_mb, height=bar_h, label=".json (masih JSON)", color="#ea580c", alpha=0.9)

    totals = tflite_mb + bin_mb + json_mb
    notes = ["2,48 MB\n(0% JSON)", "2,87 MB\n(100% JSON)", "6,64 MB\n(74% JSON)"]
    for yi, tot, note in zip(y, totals, notes):
        ax2.text(tot + 0.14, yi, note, ha="left", va="center", fontsize=8.0, fontweight="bold", color=INK)

    # Inside segment labels where wide enough
    for yi, (tfv, bnv, jsv) in enumerate(zip(tflite_mb, bin_mb, json_mb)):
        if tfv >= 1.0:
            ax2.text(tfv / 2, yi, f"{tfv:.2f}".replace(".", ","), ha="center", va="center", fontsize=7.5, color="white", fontweight="bold")
        if bnv >= 1.0:
            ax2.text(tfv + bnv / 2, yi, f"{bnv:.2f}".replace(".", ","), ha="center", va="center", fontsize=7.5, color="white", fontweight="bold")
        if jsv >= 1.2:
            ax2.text(tfv + bnv + jsv / 2, yi, f"{jsv:.2f}".replace(".", ","), ha="center", va="center", fontsize=7.5, color="white", fontweight="bold")

    ax2.set_yticks(y)
    ax2.set_yticklabels(branches, fontsize=8.3, fontweight="bold")
    ax2.set_xlim(0, 8.6)
    ax2.set_xlabel("Ukuran total aset model di aplikasi (MB)", fontsize=8.8)
    ax2.set_title("(b) Ukuran & Format Aset Deploy (Lebih Kecil & Bebas JSON Lebih Baik)", fontsize=10.0, fontweight="bold", color=INK, pad=10)
    ax2.legend(loc="lower right", fontsize=7.8, framealpha=0.95)
    ax2.grid(axis="x", alpha=0.25)
    ax2.spines["top"].set_visible(False)
    ax2.spines["right"].set_visible(False)

    fig.text(
        0.5, -0.02,
        "*Catatan: Branch Aldi & Rijal dievaluasi pada split sintetis n=781 (+ CORD n=182); branch Raka pada split held-out UTS n=790.",
        ha="center", fontsize=8.0, style="italic", color="#475569",
    )
    fig.tight_layout()
    _save(fig, "fig_branch_metrics.png")


# ---------------------------------------------------------------------------
# 15. Diagram rekomendasi integrasi (merge) 3 branch
# ---------------------------------------------------------------------------
def fig_branch_integration() -> None:
    """Diagram alur rekomendasi penggabungan kekuatan tiga branch ke rilis final."""
    fig, ax = plt.subplots(figsize=(12.6, 5.4))
    ax.set_xlim(0, 100)
    ax.set_ylim(0, 52)
    ax.axis("off")

    ax.text(
        50, 49.0,
        "Rekomendasi Arsitektur Gabungan (Merge) dari Tiga Branch Tim",
        ha="center", va="center", fontsize=13.2, fontweight="bold", color=INK,
    )
    ax.text(
        50, 45.6,
        "Setiap branch menutup kelemahan branch lain — penggabungan ketiganya menghasilkan rilis yang akurat, bersih, dan ringan",
        ha="center", va="center", fontsize=8.7, color="#475569",
    )

    # Top row: 3 source branch cards
    cards = [
        (
            2.5, "#0f766e", "#f0fdfa",
            "1. Dari Branch main (Rijal)",
            "Pipeline CV 12 Tahap",
            "• Shadow removal + estimasi noise MAD\n• Median 3×3, CLAHE, homography\n• Morfologi & deskew + saklar ablasi",
        ),
        (
            35.5, "#15803d", "#f0fdf4",
            "2. Dari Branch raka (Raka)",
            "Kontrak Biner + TFLite (0 JSON)",
            "• Bukti kuantitatif denoise (87–99%)\n• Format .bin + .tflite hanya ~2,5 MB\n• Hapus JSON + fallback pure-Dart",
        ),
        (
            68.5, "#1d4ed8", "#eff6ff",
            "3. Dari ml/tflite-classifier (Aldi)",
            "Model lr_union + Katalog",
            "• Regresi Logistik char+word (30rb fitur)\n• Akurasi struk asli CORD 80%–84%\n• Catalog lookup + accepted > 90%",
        ),
    ]
    cw, ch, cy = 29.0, 18.0, 24.5
    for x, head_bg, body_bg, title, sub, bullets in cards:
        ax.add_patch(
            FancyBboxPatch(
                (x, cy), cw, ch,
                boxstyle="round,pad=0.25,rounding_size=1.0",
                linewidth=1.4, edgecolor=head_bg, facecolor=body_bg,
            )
        )
        ax.add_patch(
            FancyBboxPatch(
                (x + 0.35, cy + ch - 4.35), cw - 0.7, 4.0,
                boxstyle="round,pad=0.15,rounding_size=0.75",
                linewidth=0, facecolor=head_bg,
            )
        )
        ax.text(x + cw / 2, cy + ch - 2.35, title, ha="center", va="center",
                fontsize=8.8, fontweight="bold", color="white")
        ax.text(x + cw / 2, cy + ch - 6.6, sub, ha="center", va="center",
                fontsize=8.7, fontweight="bold", color=INK)
        ax.text(x + 1.4, cy + 5.2, bullets, ha="left", va="center",
                fontsize=7.6, color="#1e293b", linespacing=1.45)

    # Arrows from the 3 cards down to the unified target pipeline
    arrow_targets = [(17.0, 25.0), (50.0, 50.0), (83.0, 75.0)]
    for (sx, tx), (_, head_bg, _, _, _, _) in zip(arrow_targets, cards):
        ax.add_patch(
            FancyArrowPatch(
                (sx, cy - 0.5), (tx, 16.8),
                arrowstyle="-|>", mutation_scale=16, color=head_bg, linewidth=2.0,
            )
        )

    # Bottom unified target box
    ax.add_patch(
        FancyBboxPatch(
            (3.0, 2.0), 94.0, 14.0,
            boxstyle="round,pad=0.3,rounding_size=1.2",
            linewidth=1.8, edgecolor=INK, facecolor="#f8fafc",
        )
    )
    ax.text(
        50, 13.7,
        "ARSITEKTUR GABUNGAN TARGET (RILIS FINAL SMARTRECEIPT)",
        ha="center", va="center", fontsize=9.2, fontweight="bold", color=INK,
    )

    steps = [
        ("Foto Struk", "Kamera / galeri", "#e2e8f0"),
        ("CV 12 Tahap + Uji Noise", "Rijal + Raka", "#ccfbf1"),
        ("ML Kit OCR & Parser", "Teks item bersih", "#fef9c3"),
        ("Vektorisasi .bin + TFLite", "lr_union (Aldi) + biner (Raka)", "#dbeafe"),
        ("Kategori & Review Gate", "Akurat · ~2,5 MB · 0 JSON", "#dcfce7"),
    ]
    sw, sh = 16.4, 7.6
    sgap = (90.0 - len(steps) * sw) / (len(steps) - 1)
    for i, (st_title, st_sub, st_col) in enumerate(steps):
        sx = 5.0 + i * (sw + sgap)
        sy = 3.6
        ax.add_patch(
            FancyBboxPatch(
                (sx, sy), sw, sh,
                boxstyle="round,pad=0.2,rounding_size=0.8",
                linewidth=1.1, edgecolor="#475569", facecolor=st_col,
            )
        )
        ax.text(sx + sw / 2, sy + sh * 0.65, st_title, ha="center", va="center",
                fontsize=7.6, fontweight="bold", color=INK)
        ax.text(sx + sw / 2, sy + sh * 0.27, st_sub, ha="center", va="center",
                fontsize=6.9, color="#334155")
        if i < len(steps) - 1:
            ax.add_patch(
                FancyArrowPatch(
                    (sx + sw + 0.15, sy + sh / 2),
                    (sx + sw + sgap - 0.15, sy + sh / 2),
                    arrowstyle="-|>", mutation_scale=12, color=INK, linewidth=1.4,
                )
            )

    _save(fig, "fig_branch_integration.png")


def main() -> None:
    print("Membuat gambar:")
    fig_pipeline()
    fig_dataset()
    fig_cv_stages()
    fig_text_stages()
    fig_tflite_structure()
    fig_bin_layout()
    fig_tflite_weights()
    fig_inference()
    fig_model_comparison()
    fig_per_category()
    fig_confusion()
    fig_svm_margin()
    fig_branch_matrix()
    fig_branch_metrics()
    fig_branch_integration()
    print(f"Selesai. Gambar di: {FIG}")


if __name__ == "__main__":
    main()
