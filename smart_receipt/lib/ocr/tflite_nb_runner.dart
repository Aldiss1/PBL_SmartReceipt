import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

/// Runs the exported Naive Bayes weights as a TFLite dense layer.
///
/// The model is a single `Dense(classes)` layer over the L2-normalized TF-IDF
/// vector, so its output is exactly the Naive Bayes log-joint scores
/// (`class_log_prior + feature_log_prob · x`). Returning logits instead of a
/// softmax keeps the top-1/top-2 margin meaningful for the review decision.
///
/// Loading is best-effort: on a platform without the TFLite native library
/// (desktop unit tests, for example) [load] returns `false` and the caller
/// falls back to the pure-Dart scoring path.
class TfliteNaiveBayesRunner {
  Interpreter? _interpreter;
  int _classCount = 0;

  bool get isReady => _interpreter != null;

  Future<bool> load({
    required int vocabSize,
    required int classCount,
    String assetPath = 'assets/model_kategori_produk.tflite',
  }) async {
    try {
      _interpreter = await Interpreter.fromAsset(assetPath);
      _classCount = classCount;
      final List<int> inputShape = _interpreter!.getInputTensor(0).shape;
      final List<int> outputShape = _interpreter!.getOutputTensor(0).shape;
      if (inputShape.length != 2 || inputShape[1] != vocabSize) {
        await close();
        return false;
      }
      if (outputShape.length != 2 || outputShape[1] != classCount) {
        await close();
        return false;
      }
      return true;
    } catch (_) {
      _interpreter = null;
      return false;
    }
  }

  /// Returns the per-class log-joint scores, or `null` when the runner is not
  /// available (the caller then uses the pure-Dart path).
  List<double>? logits(Float32List vector) {
    final Interpreter? interpreter = _interpreter;
    if (interpreter == null) {
      return null;
    }
    final List<List<double>> input = <List<double>>[vector.toList()];
    final List<List<double>> output = <List<double>>[
      List<double>.filled(_classCount, 0),
    ];
    interpreter.run(input, output);
    return output.first;
  }

  Future<void> close() async {
    _interpreter?.close();
    _interpreter = null;
  }
}
