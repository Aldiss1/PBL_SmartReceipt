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
    print(f"Selesai. Gambar di: {FIG}")


if __name__ == "__main__":
    main()
