"""Bandingkan varian pengklasifikasi pada data uji sintetis dan struk asli.

Untuk setiap entri `training.MODEL_VARIANTS` skrip ini melatih model evaluasi
dengan protokol yang sama seperti `train_real_model.py` (train saja + augmentasi
noise + data struk asli untuk latihan + katalog tanpa produk held-out), lalu
mencetak dan menulis satu baris metrik:

    variant, synthetic_acc_15, synthetic_acc_9, synthetic_macro_f1_15,
    real_acc_15, real_acc_9, real_macro_f1_9

Selisih terhadap `baseline_metrics.json` (Naive Bayes lama) ikut dicetak.

Usage (dari direktori `ML/`):

    .venv/bin/python compare_models.py \
        --base Dataset_SmartReceipt_Sintetis.csv \
        --catalog Dataset_Katalog_Indonesia_Sintetis_v1.csv \
        --real-train real_struk_train.csv \
        --real-test real_struk_indonesia.csv

    # grid C untuk lr_union
    .venv/bin/python compare_models.py ... --c-grid

Metrik hanya diukur pada test sintetis (`split == "test"`) dan `--real-test`;
tidak ada baris uji yang masuk pelatihan (lihat `training.split_dataset` dan
`training.fit_eval_model`).
"""

from __future__ import annotations

import argparse
import json
import time
from functools import partial
from pathlib import Path

import pandas as pd
from sklearn.metrics import accuracy_score, f1_score

import training as T
from preprocessing import TextPreprocessor
from train_real_model import load_csv

HERE = Path(__file__).resolve().parent
CSV_PATH = HERE / "hasil_perbandingan_model.csv"
GRID_CSV_PATH = HERE / "hasil_grid_C.csv"
BASELINE_PATH = HERE / "baseline_metrics.json"

#: Nilai `C` yang diuji pada `--c-grid` (Task 3 Step 7).
C_GRID: tuple[float, ...] = (0.5, 1.0, 2.0, 4.0, 8.0)

#: Batas penurunan `synthetic_acc_15` yang masih boleh ditukar dengan kenaikan
#: `real_acc_9` saat memilih `C`.
SYNTHETIC_DROP_TOLERANCE = 0.01

METRIC_KEYS = (
    "synthetic_acc_15",
    "synthetic_acc_9",
    "synthetic_macro_f1_15",
    "real_acc_15",
    "real_acc_9",
    "real_macro_f1_9",
)


def evaluate(model, synthetic_test: pd.DataFrame, real_test: pd.DataFrame | None) -> dict:
    """Hitung metrik pada test sintetis dan (bila ada) test struk asli."""
    synthetic_pred = model.predict(synthetic_test["text"])
    synthetic_truth = synthetic_test["kategori"]
    row = {
        "synthetic_acc_15": float(accuracy_score(synthetic_truth, synthetic_pred)),
        "synthetic_acc_9": float(
            accuracy_score(
                T.to_app_categories(synthetic_truth),
                T.to_app_categories(synthetic_pred),
            )
        ),
        "synthetic_macro_f1_15": float(
            f1_score(synthetic_truth, synthetic_pred, average="macro")
        ),
    }
    if real_test is not None:
        real_pred = model.predict(real_test["text"])
        real_truth = real_test["kategori"]
        row.update(
            {
                "real_acc_15": float(accuracy_score(real_truth, real_pred)),
                "real_acc_9": float(
                    accuracy_score(
                        T.to_app_categories(real_truth),
                        T.to_app_categories(real_pred),
                    )
                ),
                "real_macro_f1_9": float(
                    f1_score(
                        T.to_app_categories(real_truth),
                        T.to_app_categories(real_pred),
                        average="macro",
                    )
                ),
            }
        )
    return row


def print_table(rows: list[dict]) -> None:
    frame = pd.DataFrame(rows)
    columns = ["variant", *[key for key in METRIC_KEYS if key in frame.columns]]
    print()
    print(frame[columns].to_string(index=False, float_format=lambda v: f"{v:.3f}"))


def print_baseline_deltas(rows: list[dict]) -> None:
    if not BASELINE_PATH.exists():
        print(f"\n[baseline] {BASELINE_PATH.name} tidak ada; selisih dilewati")
        return
    baseline = json.loads(BASELINE_PATH.read_text(encoding="utf-8"))
    print("\nSelisih terhadap baseline Naive Bayes lama:")
    for row in rows:
        deltas = [
            f"{key} {row[key] - baseline[key]:+.3f}"
            for key in METRIC_KEYS
            if key in row and key in baseline
        ]
        print(f"  {row['variant']:<18} " + ", ".join(deltas))


def report_gate(rows: list[dict]) -> bool:
    """Cetak status gerbang Step 6: lr_union - nb_char pada real_acc_9 >= 0.03."""
    by_variant = {row["variant"]: row for row in rows}
    if "nb_char" not in by_variant or "lr_union" not in by_variant:
        return False
    if "real_acc_9" not in by_variant["lr_union"]:
        print("\n[gate] --real-test tidak diberikan; gerbang real_acc_9 tidak bisa diuji")
        return False
    delta = by_variant["lr_union"]["real_acc_9"] - by_variant["nb_char"]["real_acc_9"]
    passed = delta >= 0.03 - 1e-12
    print(
        f"\n[gate] real_acc_9 lr_union - nb_char = {delta:+.3f} "
        f"(butuh >= +0.030) -> {'LULUS' if passed else 'GAGAL'}"
    )
    return passed


def select_c(grid_rows: list[dict]) -> dict:
    """Pilih C dengan real_acc_9 tertinggi yang tidak menjatuhkan sintetis.

    Ambang penurunan `synthetic_acc_15` diukur terhadap model yang digantikan
    (`baseline_metrics.json`, Naive Bayes lama): aturannya adalah "jangan
    menukar lebih dari 0,01 akurasi sintetis untuk akurasi struk asli".
    Bila baseline tidak ada, acuannya nilai terbaik di grid.
    """
    anchor = max(row["synthetic_acc_15"] for row in grid_rows)
    anchor_label = "nilai terbaik di grid"
    if BASELINE_PATH.exists():
        baseline = json.loads(BASELINE_PATH.read_text(encoding="utf-8"))
        if "synthetic_acc_15" in baseline:
            anchor = float(baseline["synthetic_acc_15"])
            anchor_label = "baseline nb_char"
    floor = anchor - SYNTHETIC_DROP_TOLERANCE
    eligible = [row for row in grid_rows if row["synthetic_acc_15"] >= floor]
    chosen = max(eligible, key=lambda row: (row["real_acc_9"], row["C"]))
    print(
        f"\n[grid] acuan synthetic_acc_15 = {anchor:.3f} ({anchor_label}); "
        f"batas bawah = {floor:.3f}"
    )
    print(
        "[grid] memenuhi batas: "
        + ", ".join(f"C={row['C']:g}" for row in eligible)
    )
    print(
        f"[grid] C terpilih = {chosen['C']:g} "
        f"(real_acc_9={chosen['real_acc_9']:.3f}, "
        f"synthetic_acc_15={chosen['synthetic_acc_15']:.3f})"
    )
    return chosen


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", type=Path, required=True)
    parser.add_argument("--catalog", type=Path, action="append", default=[])
    parser.add_argument("--real-train", type=Path, action="append", default=[])
    parser.add_argument("--real-test", type=Path)
    parser.add_argument(
        "--rules",
        type=Path,
        default=None,
        help="Override tabel aturan preprocessing (default: assets/text_normalization_id.json)",
    )
    parser.add_argument("--noise-copies", type=int, default=T.DEFAULT_NOISE_COPIES)
    parser.add_argument(
        "--real-noise-copies",
        type=int,
        default=T.DEFAULT_REAL_NOISE_COPIES,
    )
    parser.add_argument(
        "--c-grid",
        action="store_true",
        help=(
            "Alih-alih tabel tiga varian, latih lr_union untuk C di "
            f"{list(C_GRID)} dan pilih C terbaik."
        ),
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help=(
            "Path CSV hasil (default: hasil_perbandingan_model.csv, atau "
            "hasil_grid_C.csv saat --c-grid)"
        ),
    )
    args = parser.parse_args()
    output = args.output or (GRID_CSV_PATH if args.c_grid else CSV_PATH)

    preprocessor = TextPreprocessor(args.rules)
    base = load_csv(args.base, preprocessor)
    train, validation, test = T.split_dataset(base, preprocessor)

    catalogs = [load_csv(path, preprocessor) for path in args.catalog]
    catalog = pd.concat(catalogs, ignore_index=True) if catalogs else None

    real_train_frames = [load_csv(path, preprocessor) for path in args.real_train]
    real_train = (
        pd.concat(real_train_frames, ignore_index=True)
        if real_train_frames
        else None
    )
    real_test = (
        T.prepare(load_csv(args.real_test, preprocessor), preprocessor)
        if args.real_test
        else None
    )
    if real_train is not None and real_test is not None:
        shared = set(real_train["receipt_text"]) & set(real_test["receipt_text"])
        assert not shared, (
            f"{len(shared)} teks muncul di --real-train dan --real-test, "
            f"mis. {sorted(shared)[:3]}"
        )

    held_out: set[str] = set()
    for frame in (validation, test):
        if "nama_produk" in frame.columns:
            held_out |= set(frame["nama_produk"])

    print(
        f"train={len(train)}, val={len(validation)}, test sintetis={len(test)}, "
        f"real-train={0 if real_train is None else len(real_train)}, "
        f"real-test={0 if real_test is None else len(real_test)}"
    )

    if args.c_grid:
        variants = [
            (f"lr_union(C={C:g})", partial(T.build_model, C=C), C) for C in C_GRID
        ]
    else:
        variants = [(name, factory, None) for name, factory in T.MODEL_VARIANTS.items()]

    rows: list[dict] = []
    started = time.perf_counter()
    for label, factory, C in variants:
        variant_started = time.perf_counter()
        model = T.fit_eval_model(
            train,
            catalog,
            preprocessor,
            held_out_products=held_out,
            n_noisy=args.noise_copies,
            seed=1,
            real_train=real_train,
            real_noise_copies=args.real_noise_copies,
            model_factory=factory,
        )
        row = {"variant": label, **evaluate(model, test, real_test)}
        if C is not None:
            row["C"] = C
        rows.append(row)
        elapsed = time.perf_counter() - variant_started
        print(f"  selesai {label} dalam {elapsed:.1f} detik", flush=True)
    total = time.perf_counter() - started

    print_table(rows)
    if not args.c_grid:
        print_baseline_deltas(rows)
        report_gate(rows)
    else:
        select_c(rows)

    frame = pd.DataFrame(rows)
    frame.to_csv(output, index=False)
    print(f"\nTabel ditulis ke {output}")
    print(f"Total waktu pelatihan+evaluasi: {total:.1f} detik")


if __name__ == "__main__":
    main()
