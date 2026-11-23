# ML/test_export_linear.py
"""Kontrak artefak JSON model linear dan oracle paritas `replay`."""

import json
import math

import numpy as np
import pandas as pd
import pytest

import training as T
import export_linear as E


def _fitted():
    # Minimal 3 kelas: dengan 2 kelas sklearn memakai regresi logistik biner
    # (sigmoid, coef_ 1 x D), sedangkan kontrak artefak ini adalah softmax
    # multinomial seperti model produksi 15 kelas.
    frame = pd.DataFrame(
        [("mie instan goreng", "Makanan"), ("nasi ayam", "Makanan"),
         ("air mineral", "Minuman"), ("teh botol", "Minuman"),
         ("sabun mandi", "Perawatan Diri"), ("sampo", "Perawatan Diri")],
        columns=["text", "kategori"])
    return T.build_model().fit(frame["text"], frame["kategori"])


def test_export_writes_required_keys(tmp_path):
    payload = E.export_linear_model(_fitted(), tmp_path / "m.json", 0.6)
    for key in ("model_type", "classes", "blocks", "coef", "intercept",
                "preprocessing", "review_threshold", "fallback_label"):
        assert key in payload
    assert payload["model_type"] == "linear_softmax"
    assert payload["preprocessing"] == "flutter_id_v1"
    assert payload["fallback_label"] == "Perlu Review"
    assert payload["review_threshold"] == pytest.approx(0.6)


def test_blocks_export_full_vectorizer_config(tmp_path):
    """Blok harus membawa semua parameter yang dibutuhkan inferensi Dart.

    `weight` wajib ada: tiap blok dinormalkan L2 lalu dikalikan bobotnya
    sebelum digabung (lihat `features.BLOCK_WEIGHT`). Tanpa itu skor tidak
    bisa direproduksi.
    """
    payload = E.export_linear_model(_fitted(), tmp_path / "m.json", 0.6)
    assert list(payload["blocks"]) == ["word", "char_wb"]
    expected = {
        "word": {"analyzer": "word", "ngram_range": [1, 2]},
        "char_wb": {"analyzer": "char_wb", "ngram_range": [2, 5]},
    }
    for name in ("word", "char_wb"):
        block = payload["blocks"][name]
        for key in ("analyzer", "ngram_range", "sublinear_tf", "lowercase",
                    "norm", "vocabulary", "idf", "weight"):
            assert key in block, f"{name}: kunci {key!r} hilang"
        assert block["analyzer"] == expected[name]["analyzer"]
        assert block["ngram_range"] == expected[name]["ngram_range"]
        assert block["sublinear_tf"] is True
        assert block["lowercase"] is True
        assert block["norm"] == "l2"
        assert block["weight"] == pytest.approx(1 / math.sqrt(2))
        assert block["vocabulary"]
        assert len(block["vocabulary"]) == len(block["idf"])
    # Tokenisasi kata harus dipatok, bukan diserahkan ke default sklearn.
    assert payload["blocks"]["word"]["token_pattern"] == r"(?u)\b\w\w+\b"


def test_export_reproduces_sklearn_probabilities(tmp_path):
    model = _fitted()
    payload = E.export_linear_model(model, tmp_path / "m.json", 0.6)
    replayed = E.replay(payload, "mie instan goreng")
    expected = model.predict_proba(["mie instan goreng"])[0]
    assert np.allclose(replayed, expected, atol=1e-4)


def test_replay_matches_unseen_ocr_noisy_text(tmp_path):
    """Replay tidak boleh sekadar menghafal baris latih.

    Teks ini tidak pernah dilihat model; `replay` harus tetap sama dengan
    sklearn setelah membaca payload dari disk (JSON bulat, tanpa objek Python).
    """
    model = _fitted()
    path = tmp_path / "m.json"
    E.export_linear_model(model, path, 0.6)
    payload = json.loads(path.read_text(encoding="utf-8"))
    text = "m1e instan gor3ng"
    replayed = E.replay(payload, text)
    expected = model.predict_proba([text])[0]
    assert np.allclose(replayed, expected, atol=1e-4)


def test_coef_shape_matches_class_count(tmp_path):
    payload = E.export_linear_model(_fitted(), tmp_path / "m.json", 0.6)
    assert len(payload["coef"]) == len(payload["classes"])
    assert all(len(row) == len(payload["blocks"]["word"]["idf"])
               + len(payload["blocks"]["char_wb"]["idf"])
               for row in payload["coef"])


def test_review_threshold_is_a_probability(tmp_path):
    """Ambang review adalah probabilitas top-1, bukan margin log-odds."""
    frame = pd.DataFrame(
        [("mie instan goreng", "Makanan"), ("nasi ayam", "Makanan"),
         ("air mineral", "Minuman"), ("teh botol", "Minuman"),
         ("sabun mandi", "Perawatan Diri"), ("sampo", "Perawatan Diri")],
        columns=["text", "kategori"])
    model = T.build_model().fit(frame["text"], frame["kategori"])
    threshold, table = T.calibrate_review_threshold(model, frame)
    assert 0.0 <= threshold <= 1.0
    assert list(table.columns) == ["threshold", "coverage", "accuracy_accepted"]
    assert table["threshold"].min() == pytest.approx(0.0)
    assert table["threshold"].max() == pytest.approx(1.0)
    coverage, accuracy = T.review_report(model, frame, threshold)
    assert 0.0 <= coverage <= 1.0
    assert 0.0 <= accuracy <= 1.0


def test_calibration_warns_when_gate_is_unreachable():
    """Gate yang mustahil tidak boleh dilonggarkan diam-diam."""
    frame = pd.DataFrame(
        [("mie instan goreng", "Makanan"), ("nasi ayam", "Makanan"),
         ("air mineral", "Minuman"), ("teh botol", "Minuman"),
         ("sabun mandi", "Perawatan Diri"), ("sampo", "Perawatan Diri")],
        columns=["text", "kategori"])
    model = T.build_model().fit(frame["text"], frame["kategori"])
    with pytest.warns(UserWarning, match="Tidak ada ambang review"):
        threshold, _ = T.calibrate_review_threshold(
            model, frame, target_accuracy=1.01
        )
    assert 0.0 <= threshold <= 1.0
