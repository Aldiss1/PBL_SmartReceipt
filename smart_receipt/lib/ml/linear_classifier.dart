import 'dart:math' as math;

import 'feature_extractor.dart';

/// Model linear-softmax yang dibaca dari artefak JSON.
///
/// Bentuknya sama dengan keluaran `ML/export_linear.py`: `coef` berbentuk
/// `classes.length × dimension` dan barisnya sejajar dengan [classes].
class LinearModel {
  LinearModel({
    required this.classes,
    required this.coef,
    required this.intercept,
  }) {
    if (classes.isEmpty) {
      throw ArgumentError.value(classes, 'classes', 'tidak boleh kosong');
    }
    if (coef.length != classes.length) {
      throw ArgumentError(
        'coef punya ${coef.length} baris, tetapi ada '
        '${classes.length} kelas',
      );
    }
    if (intercept.length != classes.length) {
      throw ArgumentError(
        'intercept punya ${intercept.length} nilai, tetapi ada '
        '${classes.length} kelas',
      );
    }
    final int width = coef.first.length;
    for (int c = 0; c < coef.length; c++) {
      if (coef[c].length != width) {
        throw ArgumentError(
          'baris coef ke-$c selebar ${coef[c].length}, '
          'seharusnya $width',
        );
      }
    }
  }

  /// Membaca model dari objek JSON artefak.
  ///
  /// Hanya tiga kunci yang dipakai; `blocks`, `preprocessing`,
  /// `review_threshold`, dan `fallback_label` dibaca pemanggil lain.
  factory LinearModel.fromJson(Map<String, dynamic> json) {
    final Object? rawClasses = json['classes'];
    if (rawClasses is! List) {
      throw ArgumentError.value(rawClasses, 'classes', 'harus berupa list');
    }
    final Object? rawCoef = json['coef'];
    if (rawCoef is! List) {
      throw ArgumentError.value(rawCoef, 'coef', 'harus berupa list');
    }
    final Object? rawIntercept = json['intercept'];
    if (rawIntercept is! List) {
      throw ArgumentError.value(rawIntercept, 'intercept', 'harus berupa list');
    }

    return LinearModel(
      classes: <String>[for (final Object? c in rawClasses) c as String],
      coef: <List<double>>[
        for (final Object? row in rawCoef)
          <double>[
            for (final Object? value in row as List) (value as num).toDouble(),
          ],
      ],
      intercept: <double>[
        for (final Object? value in rawIntercept) (value as num).toDouble(),
      ],
    );
  }

  /// Label kelas, urutan ini yang menentukan indeks [coef] dan probabilitas.
  final List<String> classes;

  /// Bobot linear, `classes.length` baris selebar `dimension`.
  final List<List<double>> coef;

  /// Bias per kelas, sejajar dengan [classes].
  final List<double> intercept;

  /// Lebar satu baris [coef].
  int get dimension => coef.first.length;
}

/// Hasil satu prediksi.
class LinearPrediction {
  LinearPrediction({
    required this.topLabel,
    required this.confidence,
    required this.margin,
    required this.needsReview,
    required this.alternatives,
    required this.probabilities,
  });

  /// Label dengan probabilitas tertinggi.
  ///
  /// Saat vektor fitur kosong label ini tetap diisi (argmax dari `intercept`),
  /// tetapi [confidence] dipaksa 0 dan [needsReview] true, jadi pemanggil tidak
  /// boleh memakainya sebagai keputusan akhir.
  final String topLabel;

  /// Probabilitas softmax top-1, 0..1.
  ///
  /// Khusus vektor fitur kosong nilainya 0.0: model tidak melihat apa pun,
  /// jadi keyakinannya dinyatakan nol walau [probabilities] tetap berisi
  /// distribusi dari `intercept`.
  final double confidence;

  /// Selisih probabilitas top-1 dan top-2, 0..1.
  ///
  /// Untuk model satu kelas tidak ada top-2, jadi nilainya didefinisikan 1.0
  /// (selalu yakin, finite) alih-alih `double.infinity`.
  final double margin;

  /// True bila [confidence] di bawah ambang review **atau** vektor kosong.
  final bool needsReview;

  /// Tiga label teratas, terurut menurun, sebagai tampilan ringkas.
  ///
  /// Ini potongan top-k, bukan seluruh distribusi: jumlahnya bisa kurang dari
  /// satu bila kelasnya lebih dari tiga. Untuk distribusi penuh pakai
  /// [probabilities].
  final Map<String, double> alternatives;

  /// Seluruh probabilitas softmax, sejajar dengan [LinearModel.classes].
  ///
  /// Jumlahnya selalu 1 (galat pembulatan floating point), termasuk saat
  /// vektor fitur kosong.
  final List<double> probabilities;
}

/// Pengklasifikasi linear-softmax dengan gerbang review terkalibrasi.
///
/// [predict] menerima teks yang **sudah** dinormalkan oleh
/// `IndonesianTextPreprocessor`. Biaya hitungnya `O(nnz × classes)`: setiap
/// baris koefisien dihitung lewat [SparseVector.dot], yang hanya menyentuh
/// fitur non-nol.
class LinearClassifier {
  LinearClassifier({
    required this.model,
    required this.features,
    required this.reviewThreshold,
  }) {
    if (model.dimension != features.dimension) {
      throw ArgumentError(
        'lebar coef (${model.dimension}) tidak sama dengan dimensi fitur '
        '(${features.dimension})',
      );
    }
  }

  /// Bobot dan label model.
  final LinearModel model;

  /// Ekstraktor yang mengubah teks ternormalisasi menjadi vektor renggang.
  final FeatureExtractor features;

  /// Ambang keyakinan minimum untuk menerima prediksi tanpa review.
  final double reviewThreshold;

  /// Mengklasifikasi [normalizedText] yang sudah dinormalkan.
  ///
  /// Skor tiap kelas = `intercept[c] + coef[c] · x`, lalu softmax dengan
  /// pengurangan nilai maksimum agar stabil secara numerik. Gerbang review:
  /// `confidence < reviewThreshold` atau vektor fitur kosong.
  LinearPrediction predict(String normalizedText) {
    final SparseVector vector = features.transform(normalizedText);
    final int classCount = model.classes.length;

    final List<double> logits = List<double>.filled(classCount, 0.0);
    for (int c = 0; c < classCount; c++) {
      logits[c] = model.intercept[c] + vector.dot(model.coef[c]);
    }

    final List<double> probabilities = _softmax(logits);

    final List<int> order = List<int>.generate(classCount, (int i) => i)
      ..sort((int a, int b) {
        final int byProbability = probabilities[b].compareTo(probabilities[a]);
        // Seri dipecah oleh indeks kelas agar urutan deterministik.
        return byProbability != 0 ? byProbability : a.compareTo(b);
      });

    final int top = order.first;
    final double confidence = vector.isEmpty ? 0.0 : probabilities[top];
    final double margin = classCount < 2
        ? 1.0
        : probabilities[order[0]] - probabilities[order[1]];

    final Map<String, double> alternatives = <String, double>{
      for (final int index in order.take(math.min(3, classCount)))
        model.classes[index]: probabilities[index],
    };

    return LinearPrediction(
      topLabel: model.classes[top],
      confidence: confidence,
      margin: margin,
      needsReview: vector.isEmpty || confidence < reviewThreshold,
      alternatives: alternatives,
      probabilities: probabilities,
    );
  }

  /// Softmax stabil: kurangi maksimum sebelum `exp`.
  static List<double> _softmax(List<double> logits) {
    double maxLogit = logits.first;
    for (final double value in logits) {
      if (value > maxLogit) {
        maxLogit = value;
      }
    }

    final List<double> result = List<double>.filled(logits.length, 0.0);
    double sum = 0.0;
    for (int i = 0; i < logits.length; i++) {
      final double value = math.exp(logits[i] - maxLogit);
      result[i] = value;
      sum += value;
    }
    for (int i = 0; i < result.length; i++) {
      result[i] /= sum;
    }
    return result;
  }
}
