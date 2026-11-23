# ML/test_training_model.py
import numpy as np
import training as T

FRAME = [
    ("mie instan goreng", "Makanan"), ("nasi ayam", "Makanan"),
    ("air mineral", "Minuman"), ("teh botol", "Minuman"),
    ("sabun mandi", "Perawatan Diri"), ("sampo", "Perawatan Diri"),
]

def _fit():
    import pandas as pd
    frame = pd.DataFrame(FRAME, columns=["text", "kategori"])
    return T.build_model().fit(frame["text"], frame["kategori"])

def test_build_model_uses_logistic_regression():
    model = T.build_model()
    assert type(model.named_steps["clf"]).__name__ == "LogisticRegression"

def test_predict_proba_rows_sum_to_one():
    proba = _fit().predict_proba(["mie instan goreng"])
    assert np.isclose(proba.sum(), 1.0, atol=1e-9)

def test_predict_proba_is_not_saturated():
    """Posterior NB saturasi ~1.000; softmax LR harus memberi nilai antara."""
    proba = _fit().predict_proba(["mie instan goreng"]).max()
    assert 0.3 < proba < 1.0 - 1e-6
