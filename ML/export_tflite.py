"""Export the trained TF-IDF + Multinomial Naive Bayes model to TFLite.

The training artifact stays scikit-learn (``.joblib``). What ships to the app is
**not** JSON anymore:

* ``model_kategori_produk.tflite`` - the Naive Bayes weights as a dense layer
  (``logits = x @ feature_log_prob.T + class_log_prior``), so the on-device
  runtime executes a standard TFLite model.
* ``model_kategori_produk.bin``   - the vectorizer contract (char n-gram
  vocabulary, IDF, classes, n-gram range, review margin) plus a copy of the
  weights for the pure-Dart fallback used on desktop and in unit tests.

Both files are written next to ``--output``. Run from the ``ML`` folder:

    python export_tflite.py --model model_kategori_produk.joblib \
        --output ../smart_receipt/assets/model_kategori_produk
"""

from __future__ import annotations

import argparse
import struct
from pathlib import Path

import joblib
import numpy as np

BIN_MAGIC = b"SRNB1"


def _write_bin(payload: dict, path: Path) -> None:
    vocab = payload["vocabulary"]
    terms = [None] * len(vocab)
    for term, index in vocab.items():
        terms[int(index)] = term
    if any(term is None for term in terms):
        raise ValueError("Vocabulary indices are not contiguous 0..n-1")

    idf = np.asarray(payload["idf"], dtype=np.float32)
    prior = np.asarray(payload["class_log_prior"], dtype=np.float32)
    flp = np.asarray(payload["feature_log_prob"], dtype=np.float32)
    classes = payload["classes"]
    min_n, max_n = payload["ngram_range"]

    with path.open("wb") as handle:
        handle.write(BIN_MAGIC)
        handle.write(struct.pack("<HH", int(min_n), int(max_n)))
        handle.write(struct.pack("<B", 1 if payload["preprocessing"] == "flutter_id_v1" else 0))
        handle.write(struct.pack("<f", float(payload["review_margin"])))
        handle.write(struct.pack("<H", len(classes)))
        for name in classes:
            raw = name.encode("utf-8")
            handle.write(struct.pack("<H", len(raw)))
            handle.write(raw)
        handle.write(struct.pack("<I", len(terms)))
        for term in terms:
            raw = term.encode("utf-8")
            handle.write(struct.pack("<H", len(raw)))
            handle.write(raw)
        handle.write(idf.tobytes())
        handle.write(prior.tobytes())
        handle.write(flp.tobytes())


def _build_keras(vocab_size: int, classes: list[str], prior, flp):
    import tensorflow as tf

    weight = np.asarray(flp, dtype=np.float32).T  # (vocab, classes)
    bias = np.asarray(prior, dtype=np.float32)

    inputs = tf.keras.Input(shape=(vocab_size,), dtype=tf.float32, name="tfidf")
    logits = tf.keras.layers.Dense(
        len(classes), use_bias=True, name="naive_bayes_logits"
    )(inputs)
    model = tf.keras.Model(inputs=inputs, outputs=logits)
    model.get_layer("naive_bayes_logits").set_weights([weight, bias])
    return model


def export_model(
    pipeline,
    output_base: Path,
    threshold: float = 4.0,
    preprocessed: bool = False,
) -> None:
    """Write ``<output_base>.bin`` and ``<output_base>.tflite`` for [pipeline]."""
    tfidf = pipeline.named_steps["tfidf"]
    nb = pipeline.named_steps["nb"]

    vocab = {term: int(index) for term, index in tfidf.vocabulary_.items()}
    classes = [str(c) for c in nb.classes_]
    payload = {
        "classes": classes,
        "ngram_range": list(tfidf.ngram_range),
        "preprocessing": "flutter_id_v1" if preprocessed else None,
        "vocabulary": vocab,
        "idf": [float(v) for v in tfidf.idf_],
        "class_log_prior": [float(v) for v in nb.class_log_prior_],
        "feature_log_prob": [[float(v) for v in row] for row in nb.feature_log_prob_],
        "review_margin": threshold,
    }

    bin_path = output_base.with_suffix(".bin")
    _write_bin(payload, bin_path)
    print(f"Wrote {bin_path} ({bin_path.stat().st_size / 1024:.1f} KB)")

    keras_model = _build_keras(len(vocab), classes, payload["class_log_prior"], payload["feature_log_prob"])
    converter = __import__("tensorflow").lite.TFLiteConverter.from_keras_model(keras_model)
    converter.target_spec.supported_ops = [
        __import__("tensorflow").lite.OpsSet.TFLITE_BUILTINS
    ]
    tflite_model = converter.convert()

    tflite_path = output_base.with_suffix(".tflite")
    tflite_path.write_bytes(tflite_model)
    print(f"Wrote {tflite_path} ({len(tflite_model) / 1024:.1f} KB)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, default=Path("model_kategori_produk.joblib"))
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("../smart_receipt/assets/model_kategori_produk"),
    )
    parser.add_argument("--threshold", type=float, default=4.0)
    parser.add_argument(
        "--preprocessed",
        action="store_true",
        help="Mark the model as trained on preprocessed text (flutter_id_v1). "
        "The shipped model was trained on raw OCR text, so this is off by default.",
    )
    args = parser.parse_args()

    pipeline = joblib.load(args.model)
    export_model(pipeline, args.output, args.threshold, args.preprocessed)

    tfidf = pipeline.named_steps["tfidf"]
    nb = pipeline.named_steps["nb"]
    vocab = tfidf.vocabulary_
    classes = [str(c) for c in nb.classes_]
    payload = {
        "class_log_prior": [float(v) for v in nb.class_log_prior_],
        "feature_log_prob": [[float(v) for v in row] for row in nb.feature_log_prob_],
    }
    tflite_model = args.output.with_suffix(".tflite").read_bytes()

    # Parity check: the Dense layer must reproduce scikit-learn's decision
    # function exactly, otherwise the exported model is not the same model.
    import tensorflow as tf

    interpreter = tf.lite.Interpreter(model_content=tflite_model)
    interpreter.allocate_tensors()
    inp = interpreter.get_input_details()[0]
    out = interpreter.get_output_details()[0]
    rng = np.random.default_rng(0)
    # A realistic TF-IDF row is L2-normalized, so probe with one too; an
    # unnormalized random vector would only measure float32 accumulation noise.
    probe = rng.random(len(vocab), dtype=np.float32)
    probe[rng.random(len(vocab)) < 0.99] = 0
    probe /= np.linalg.norm(probe)
    probe = probe.reshape(1, -1)
    interpreter.set_tensor(inp["index"], probe)
    interpreter.invoke()
    tflite_logits = interpreter.get_tensor(out["index"])[0]
    expected = np.asarray(payload["class_log_prior"]) + np.asarray(payload["feature_log_prob"]) @ probe[0]
    print(f"Max |TFLite - sklearn| logit gap: {np.max(np.abs(tflite_logits - expected)):.6f}")


if __name__ == "__main__":
    main()
