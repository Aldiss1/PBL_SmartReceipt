"""Bangkitkan fixture yang dipakai uji Dart, dari model produksi.

Menghasilkan tiga berkas:

1. ``smart_receipt/assets/eval_dataset_dummy.json``
   ``{"_comment": ..., "samples": [{raw, kategori, categoryId}, ...]}`` —
   300 baris split **test** (belum pernah dilihat model), berimbang per label.
   ``categoryId`` adalah id kategori aplikasi yang diturunkan dari label model
   lewat ``label_to_category_id`` artefak, jadi ia adalah kebenaran dasar yang
   dibandingkan uji gate akurasi.

2. ``smart_receipt/test/fixtures/preprocessing_parity.json``
   ``{"_comment": ..., "cases": [{raw, expected}, ...]}`` — pasangan (teks
   mentah, hasil ``TextPreprocessor.normalize``). Uji Dart gagal bila
   ``IndonesianTextPreprocessor`` menyimpang dari versi Python.

3. ``smart_receipt/test/fixtures/model_parity_predictions.json``
   ``{"_comment": ..., "cases": [{raw, source, topLabel, categoryId,
   confidence, needsReview}, ...]}`` — keluaran **orkestrator**
   ``ItemClassifier.classify`` versi Python, bukan hanya model: normalisasi ->
   katalog -> model -> fallback. ``export_linear.replay`` adalah oracle model
   dan ``catalog_lookup.CatalogMatcher`` oracle katalog; keduanya menerima teks
   **mentah** supaya masing-masing menormalkan tepat sekali, persis seperti
   ``ItemClassifier`` di Dart (yang menormalkan sekali lalu memberi teks
   ternormalisasi ke katalog dan ekstraktor fitur).

Jalankan setelah ``train_real_model.py``::

    python make_fixtures.py

``--only-preprocessing`` hanya menulis berkas (2), tanpa memuat model.
"""

from __future__ import annotations

import argparse
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

import pandas as pd

import training as T
from catalog_lookup import CatalogMatcher
from export_linear import replay
from preprocessing import TextPreprocessor

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
APP = PROJECT / "smart_receipt"

#: Artefak yang benar-benar dikirim ke aplikasi. Fixture paritas harus
#: mendeskripsikan berkas inilah (bukan salinan ``ML/`` yang bisa menyimpang),
#: karena uji Dart memuat aset yang sama dari ``assets/``.
MODEL_JSON = APP / "assets" / "model_kategori_linear.json"
CATALOG_JSON = APP / "assets" / "katalog_produk.json"
BASE_CSV = HERE / "Dataset_SmartReceipt_Sintetis.csv"
EVAL_ASSET = APP / "assets" / "eval_dataset_dummy.json"
FIXTURES = APP / "test" / "fixtures"

EVAL_SAMPLES = 300
PARITY_SAMPLES = 300

#: Teks yang sengaja menabrak cabang normalisasi yang jarang (atau tidak pernah)
#: muncul di sampel acak split test: collapse huruf berulang, aturan singkatan
#: multi-kata, pola mata uang, karakter unicode mirip, token kembar, spasi/tab/
#: newline berlebih, hasil kosong, dan satuan telanjang. Tanpa blok ini fixture
#: paritas tidak akan menangkap regresi pada cabang-cabang tersebut.
#:
#: `expected` tetap dihitung `TextPreprocessor().normalize(...)` saat pembangkitan
#: — jangan pernah menulis hasilnya dengan tangan.
ADVERSARIAL_RAW = [
    "Lifebuoy Sabun", "SABUN LIFEBUOY", "Aquaaa Sabun", "AQUAAAA",
    "Rp 15.000 Sabun", "Rp. 25.500,00", "  Sabun   Lifebuoy  ",
    "SABUN\tLIFEBUOY", "SABUN\nLIFEBUOY", "2×3 Indomie", "Café Sabun",
    "Sabun 2 papan", "SABUN 1 PCS", "KAPAL API", "Mamy Poko",
    "Aqua Galon", "Teh Botol Sosro", "SUNLIGHT CAIR", "TOKEN LISTRIK",
    "Powerbank 10000 mah", "Paracetamol 500 mg", "...", "Sabun — Lifebuoy",
    "“Sabun”", "sabun sabun", "***",
]

#: Kasus adversarial untuk fixture paritas **orkestrator** (bukan sekadar
#: normalisasi). Setiap baris menyentuh cabang keputusan yang berbeda:
#:
#: * ``''``/``'***'``/``'   '``/``'12345'``/emoji -> fallback (normalisasi kosong),
#: * ``'BERAS RAMOS 5KG'``/``'TEH KOTAK'``/``'PLASTIK 25'``/``'aqua club 600ml'``
#:   -> jalur katalog (exact),
#: * ``'AQUA 600ML'``/``'mie instan goreng'``/``'SEPATU SNEAKERS'``/``'kapal api'``
#:   -> jalur model (tanpa hit katalog),
#: * ``'xyzzy'`` -> model dengan confidence di bawah ambang (needsReview true),
#: * tab/newline, nominal rupiah, singkatan, 500 karakter, dan unicode -> tepi
#:   normalisasi + ekstraktor fitur.
#:
#: Dedup berdasarkan ``raw`` terhadap 300 sampel supaya tidak ada baris ganda.
PARITY_ADVERSARIAL_RAW = [
    "",
    "***",
    "   ",
    "12345",
    "AQUA 600ML",
    "BERAS RAMOS 5KG",
    "TEH KOTAK",
    "PLASTIK 25",
    "mie instan goreng",
    "SEPATU SNEAKERS",
    "🛒🧾💸",
    ("mie instan goreng " * 32)[:500],
    "SABUN\tLIFEBUOY\n2 pcs",
    "Rp 15.000 Sabun",
    "INDOMIE GR RENDANG 9",
    "bulgogi rice premium",
    "xyzzy",
    "aqua club 600ml",
    "sabun lifebuoy",
    "kapal api",
]


# ---------------------------------------------------------------------------
# Oracle orkestrator (padanan `ItemClassifier.classify` di Dart)
# ---------------------------------------------------------------------------
def _argmax(values) -> int:
    """Indeks nilai terbesar; seri dipecah oleh indeks terkecil.

    Sama dengan ``numpy.argmax`` dan dengan pengurutan Dart di
    ``LinearClassifier.predict`` yang memecah seri menurut indeks kelas.
    """
    best = 0
    for index in range(1, len(values)):
        if values[index] > values[best]:
            best = index
    return best


def _case(
    raw: str,
    source: str,
    top_label: str,
    category_id: int,
    confidence: float,
    needs_review: bool,
) -> dict:
    """Satu kasus paritas dengan urutan kunci yang stabil di berkas."""
    return {
        "raw": raw,
        "source": source,
        "topLabel": top_label,
        "categoryId": int(category_id),
        "confidence": float(confidence),
        "needsReview": bool(needs_review),
    }


def classify_expected(
    payload: dict,
    preprocessor: TextPreprocessor,
    catalog: CatalogMatcher,
    raw: str,
) -> dict:
    """Tiru ``ItemClassifier.classify`` memakai oracle Python.

    Urutannya **persis** sama dengan Dart:

    1. normalisasi sekali — kosong berarti fallback,
    2. katalog (``CatalogMatcher.match``, yang menormalkan sendiri),
    3. model (``export_linear.replay``, yang juga menormalkan sendiri),
    4. tidak ada yang siap -> fallback.

    ``raw`` diteruskan apa adanya ke katalog dan model; **jangan** menormalkan
    lebih dulu lalu memberi hasilnya ke keduanya, karena itu menormalkan dua
    kali dan bisa menyimpang dari Dart.
    """
    fallback_label = payload.get("fallback_label", "Perlu Review")
    label_to_category_id = payload.get("label_to_category_id", {})
    normalized = preprocessor.normalize(raw)
    if not normalized:
        return _case(raw, "fallback", fallback_label, 9, 0.0, True)

    hit = catalog.match(raw)
    if hit is not None:
        label, category_id, score = hit
        return _case(raw, "catalog", label, category_id, score, False)

    probabilities = replay(payload, raw)
    top = _argmax(probabilities)
    top_label = payload["classes"][top]
    confidence = float(probabilities[top])
    category_id = int(label_to_category_id.get(top_label, 9))
    needs_review = confidence < float(payload["review_threshold"])
    return _case(raw, "model", top_label, category_id, confidence, needs_review)


# ---------------------------------------------------------------------------
def build_eval_dataset(test: pd.DataFrame) -> list[dict]:
    """Ambil sampel berimbang per label dari split test."""
    grouped: dict[str, list[dict]] = defaultdict(list)
    for row in test.itertuples(index=False):
        grouped[row.kategori].append({"text": row.receipt_text, "label": row.kategori})

    quota = max(1, EVAL_SAMPLES // max(1, len(grouped)))
    samples: list[dict] = []
    for label in sorted(grouped):
        samples.extend(grouped[label][:quota])
    # Isi sisa kuota dari label yang masih punya stok.
    if len(samples) < EVAL_SAMPLES:
        used = {id(s) for s in samples}
        for label in sorted(grouped):
            for sample in grouped[label][quota:]:
                if len(samples) >= EVAL_SAMPLES:
                    break
                if id(sample) not in used:
                    samples.append(sample)
    return samples[:EVAL_SAMPLES]


def write_preprocessing_fixture(
    preprocessor: TextPreprocessor, rows: list[dict]
) -> None:
    """Tulis `preprocessing_parity.json` saja, tanpa memuat model."""
    FIXTURES.mkdir(parents=True, exist_ok=True)
    preprocessing_rows = [
        {"raw": row["text"], "expected": preprocessor.normalize(row["text"])}
        for row in rows
    ]

    # Blok adversarial: dedup berdasarkan `raw` (sampel menang) supaya uji Dart
    # bisa menuntut tidak ada `raw` ganda.
    seen = {row["raw"] for row in preprocessing_rows}
    for raw in ADVERSARIAL_RAW:
        if raw in seen:
            continue
        seen.add(raw)
        preprocessing_rows.append(
            {"raw": raw, "expected": preprocessor.normalize(raw)}
        )

    (FIXTURES / "preprocessing_parity.json").write_text(
        json.dumps(
            {
                "_comment": (
                    "Dibangkitkan ML/make_fixtures.py. `expected` berasal dari "
                    "ML/preprocessing.py; Dart wajib menghasilkan string identik. "
                    "Baris terakhir adalah kasus adversarial untuk cabang "
                    "normalisasi yang jarang muncul di sampel acak."
                ),
                "cases": preprocessing_rows,
            },
            ensure_ascii=False,
            indent=1,
        )
        + "\n",
        encoding="utf-8",
    )
    adversarial = len(preprocessing_rows) - len(rows)
    print(
        f"preprocessing_parity.json: {len(preprocessing_rows)} kasus "
        f"({len(rows)} sampel + {adversarial} adversarial)"
    )


def _assert_empty_vector_always_reviewed(payload: dict) -> None:
    """Pastikan aturan ``!hasFeatures`` Dart tidak bisa mengubah hasil.

    ``ItemClassifier`` menandai review bila vektor fitur kosong **atau**
    confidence di bawah ambang, sedangkan oracle di sini hanya memakai ambang.
    Keduanya identik selama ``softmax(intercept)`` top-1 selalu di bawah ambang
    (vektor kosong -> skor = intercept). Assertion ini menjaga invarian itu bila
    artefak diganti, alih-alih membiarkan fixture diam-diam menyimpang.
    """
    intercept = [float(value) for value in payload["intercept"]]
    top = max(intercept)
    exps = [math.exp(value - top) for value in intercept]
    peak = max(exps) / sum(exps)
    threshold = float(payload["review_threshold"])
    if peak >= threshold:
        raise AssertionError(
            "softmax(intercept) top-1 = "
            f"{peak:.6f} >= review_threshold {threshold:.6f}: aturan "
            "!hasFeatures di Dart bisa berbeda dari oracle; tangani eksplisit"
        )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--only-preprocessing",
        action="store_true",
        help="hanya tulis test/fixtures/preprocessing_parity.json (tanpa memuat model)",
    )
    args = parser.parse_args()

    preprocessor = TextPreprocessor()

    base = pd.read_csv(BASE_CSV).dropna(subset=["receipt_text", "kategori"])
    train, val, test = T.split_dataset(base, preprocessor)
    samples = build_eval_dataset(test)

    if args.only_preprocessing:
        write_preprocessing_fixture(preprocessor, samples[:PARITY_SAMPLES])
        return

    payload = json.loads(MODEL_JSON.read_text(encoding="utf-8"))
    catalog = CatalogMatcher(CATALOG_JSON, preprocessor)
    _assert_empty_vector_always_reviewed(payload)

    label_to_category_id = {
        str(label): int(value)
        for label, value in payload["label_to_category_id"].items()
    }

    # --- 1. Dataset evaluasi aplikasi --------------------------------------
    eval_samples = [
        {
            "raw": sample["text"],
            "kategori": sample["label"],
            "categoryId": label_to_category_id.get(sample["label"], 9),
        }
        for sample in samples
    ]
    EVAL_ASSET.write_text(
        json.dumps(
            {
                "_comment": (
                    "Data evaluasi gate akurasi aset. Diambil dari split TEST "
                    "Dataset_SmartReceipt_Sintetis.csv (produk tidak pernah "
                    "dilihat model, duplikat verbatim terhadap train sudah "
                    "dibuang), berimbang per label. `raw` adalah teks MENTAH "
                    "seperti keluaran OCR; aplikasi menormalkannya sendiri "
                    "sebelum memprediksi. `categoryId` adalah kebenaran dasar: "
                    "id kategori aplikasi dari `label_to_category_id` artefak "
                    "model. Dibangkitkan oleh ML/make_fixtures.py."
                ),
                "samples": eval_samples,
            },
            ensure_ascii=False,
            indent=1,
        )
        + "\n",
        encoding="utf-8",
    )
    print(f"{EVAL_ASSET.relative_to(PROJECT)}: {len(eval_samples)} sampel")

    # --- 2. Fixture paritas preprocessing ---------------------------------
    parity_rows = samples[:PARITY_SAMPLES]
    write_preprocessing_fixture(preprocessor, parity_rows)

    # --- 3. Fixture paritas orkestrator -----------------------------------
    prediction_rows: list[dict] = []
    seen_raw: set[str] = set()
    for row in parity_rows:
        raw = row["text"]
        if raw in seen_raw:
            continue
        seen_raw.add(raw)
        prediction_rows.append(
            classify_expected(payload, preprocessor, catalog, raw)
        )
    sampled_count = len(prediction_rows)
    for raw in PARITY_ADVERSARIAL_RAW:
        if raw in seen_raw:
            continue
        seen_raw.add(raw)
        prediction_rows.append(
            classify_expected(payload, preprocessor, catalog, raw)
        )

    (FIXTURES / "model_parity_predictions.json").write_text(
        json.dumps(
            {
                "_comment": (
                    "Dibangkitkan ML/make_fixtures.py dari aset yang dikirim "
                    "(model_kategori_linear.json + katalog_produk.json). Tiap "
                    "kasus adalah keluaran LENGKAP ItemClassifier.classify: "
                    "normalisasi -> katalog -> model -> fallback. `source` "
                    "adalah catalog|model|fallback; `confidence` adalah skor "
                    "katalog atau probabilitas softmax top-1; `needsReview` "
                    "mengikuti ambang review artefak. Dart wajib mencocokkan "
                    "kelima medan, bukan hanya label."
                ),
                "cases": prediction_rows,
            },
            ensure_ascii=False,
            indent=1,
        )
        + "\n",
        encoding="utf-8",
    )
    print(
        f"model_parity_predictions.json: {len(prediction_rows)} kasus "
        f"({sampled_count} sampel + {len(prediction_rows) - sampled_count} adversarial)"
    )

    # --- Ringkasan gate akurasi -------------------------------------------
    predictions = [
        classify_expected(payload, preprocessor, catalog, sample["raw"])
        for sample in eval_samples
    ]
    correct = sum(
        1
        for prediction, sample in zip(predictions, eval_samples)
        if prediction["categoryId"] == sample["categoryId"]
    )
    accepted = [
        (prediction, sample)
        for prediction, sample in zip(predictions, eval_samples)
        if not prediction["needsReview"]
    ]
    accepted_correct = sum(
        1
        for prediction, sample in accepted
        if prediction["categoryId"] == sample["categoryId"]
    )
    total = len(eval_samples)
    print(
        f"gate: accuracy={correct}/{total}={correct / total:.1%} "
        f"coverage={len(accepted)}/{total}={len(accepted) / total:.1%} "
        f"accuracy_accepted={accepted_correct}/{len(accepted)}="
        f"{(accepted_correct / len(accepted) if accepted else 0.0):.1%}"
    )
    print("source distribution:", dict(Counter(p["source"] for p in predictions)))
    print("label distribution:", dict(Counter(s["kategori"] for s in eval_samples)))


if __name__ == "__main__":
    main()
