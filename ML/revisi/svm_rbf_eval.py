"""Evaluasi SVM kernel RBF untuk SmartReceipt (revisi).

Memakai pipeline data & TF-IDF yang identik dengan notebook UTS
(``ML/uts/pipeline_utils.py``) supaya perbandingan dengan Naive Bayes, kNN,
LinearSVM, dan Random Forest adil.

Keluaran:
* ``hasil_svm_rbf.csv``          - ringkasan metrik data uji
* ``hasil_svm_rbf_per_kategori.csv`` - presisi/recall/F1/miss per kategori
* ``confusion_svm_rbf.csv``      - confusion matrix (baris aktual)
* ``confusion_svm_rbf_norm.csv`` - confusion matrix ternormalisasi per baris
"""

from __future__ import annotations

import sys
import time
from pathlib import Path

import pandas as pd
from sklearn.metrics import (
    accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
    precision_score,
    recall_score,
)
from sklearn.svm import SVC

REVISI_DIR = Path(__file__).resolve().parent
UTS_DIR = REVISI_DIR.parent / "uts"
sys.path.insert(0, str(UTS_DIR))

import pipeline_utils as pu  # noqa: E402


def main() -> None:
    train, val, test = pu.load_splits()
    vectorizer, x_train = pu.fit_features(train)
    x_val = vectorizer.transform(val["text"])
    x_test = vectorizer.transform(test["text"])

    y_train = train["kategori"]
    y_val = val["kategori"]
    y_test = test["kategori"]

    # Small grid searched on the validation split only; the test split stays
    # untouched until the final report.
    best = None
    for c in (1.0, 3.0, 10.0):
        for gamma in ("scale", 0.01):
            model = SVC(kernel="rbf", C=c, gamma=gamma, class_weight="balanced")
            model.fit(x_train, y_train)
            val_f1 = f1_score(y_val, model.predict(x_val), average="macro", zero_division=0)
            print(f"C={c:<5} gamma={gamma:<6} val_macro_f1={val_f1:.4f}")
            if best is None or val_f1 > best[0]:
                best = (val_f1, c, gamma, model)

    val_f1, best_c, best_gamma, model = best
    print(f"\nTerpilih: C={best_c}, gamma={best_gamma} (val_macro_f1={val_f1:.4f})")

    started = time.perf_counter()
    SVC(kernel="rbf", C=best_c, gamma=best_gamma, class_weight="balanced").fit(x_train, y_train)
    train_seconds = round(time.perf_counter() - started, 2)

    y_pred = model.predict(x_test)
    labels = sorted(set(y_test) | set(y_pred))

    summary = {
        "Model": "Support Vector Machine (RBF)",
        "Akurasi": accuracy_score(y_test, y_pred),
        "Presisi (macro)": precision_score(y_test, y_pred, average="macro", zero_division=0),
        "Recall (macro)": recall_score(y_test, y_pred, average="macro", zero_division=0),
        "F1-Score (macro)": f1_score(y_test, y_pred, average="macro", zero_division=0),
        "F1-Score (weighted)": f1_score(y_test, y_pred, average="weighted", zero_division=0),
        "C": best_c,
        "gamma": best_gamma,
        "Waktu Latih (detik)": train_seconds,
    }
    pd.DataFrame([summary]).to_csv(REVISI_DIR / "hasil_svm_rbf.csv", index=False)
    print("\n=== RINGKASAN DATA UJI ===")
    for key, value in summary.items():
        print(f"{key:22}: {value}")

    print("\n=== CLASSIFICATION REPORT ===")
    report_text = classification_report(y_test, y_pred, digits=4, zero_division=0, labels=labels)
    print(report_text)

    # Per-category detail incl. miss percentage and top confusion partner.
    cm = confusion_matrix(y_test, y_pred, labels=labels)
    rows = []
    for i, label in enumerate(labels):
        support = int(cm[i].sum())
        correct = int(cm[i, i])
        predicted = int(cm[:, i].sum())
        tp = correct
        fp = predicted - correct
        fn = support - correct
        precision = tp / predicted if predicted else 0.0
        recall = tp / support if support else 0.0
        f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
        partners = [(labels[j], int(cm[i, j])) for j in range(len(labels)) if j != i and cm[i, j] > 0]
        partners.sort(key=lambda item: item[1], reverse=True)
        top = partners[0] if partners else ("-", 0)
        rows.append(
            {
                "Kategori": label,
                "Presisi": round(precision, 4),
                "Recall": round(recall, 4),
                "F1": round(f1, 4),
                "Support": support,
                "Benar": correct,
                "Miss (%)": round((1 - recall) * 100, 2),
                "Sering tertukar jadi": top[0],
                "Jumlah tertukar": top[1],
            }
        )
    detail = pd.DataFrame(rows).sort_values("F1", ascending=False)
    detail.to_csv(REVISI_DIR / "hasil_svm_rbf_per_kategori.csv", index=False)
    print("\n=== PER KATEGORI ===")
    print(detail.to_string(index=False))

    cm_df = pd.DataFrame(cm, index=[f"Aktual: {l}" for l in labels], columns=[f"Prediksi: {l}" for l in labels])
    cm_df.to_csv(REVISI_DIR / "confusion_svm_rbf.csv")
    norm = cm.astype(float) / cm.sum(axis=1, keepdims=True).clip(min=1)
    pd.DataFrame(
        norm.round(4),
        index=[f"Aktual: {l}" for l in labels],
        columns=[f"Prediksi: {l}" for l in labels],
    ).to_csv(REVISI_DIR / "confusion_svm_rbf_norm.csv")

    # Update the shared comparison table so the team CSV includes RBF.
    existing = pd.read_csv(pu.RESULTS_CSV)
    existing = existing[existing["Model"] != summary["Model"]]
    row = pd.DataFrame([{k: summary[k] for k in ("Model", "Akurasi", "Presisi (macro)", "Recall (macro)", "F1-Score (macro)", "F1-Score (weighted)", "Waktu Latih (detik)")}])
    pd.concat([existing, row], ignore_index=True).to_csv(pu.RESULTS_CSV, index=False)
    print(f"\nTabel pembanding diperbarui: {pu.RESULTS_CSV}")


if __name__ == "__main__":
    main()
