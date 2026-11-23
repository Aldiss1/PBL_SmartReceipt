import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/feature_extractor.dart';
import 'package:smart_receipt/ml/linear_classifier.dart';
import 'package:smart_receipt/ml/text_normalizer.dart';

/// Ekstraktor dua fitur kata (`mie`, `teh`) tanpa blok `char_wb`.
///
/// Dimensi 2, jadi cocok dengan `coef` selebar dua kolom pada fixture di bawah.
FeatureExtractor _twoTermFeatures() {
  return FeatureExtractor.fromJson(<String, dynamic>{
    'word': <String, dynamic>{
      'analyzer': 'word',
      'ngram_range': <int>[1, 1],
      'sublinear_tf': true,
      'vocabulary': <String, int>{'mie': 0, 'teh': 1},
      'idf': <double>[1.0, 1.0],
    },
    'char_wb': <String, dynamic>{
      'analyzer': 'char_wb',
      'ngram_range': <int>[2, 2],
      'sublinear_tf': true,
      'vocabulary': <String, int>{},
      'idf': <double>[],
    },
  });
}

LinearClassifier _classifier({double threshold = 0.6}) {
  final FeatureExtractor features = _twoTermFeatures();
  final LinearModel model = LinearModel.fromJson(<String, dynamic>{
    'classes': <String>['Makanan', 'Minuman'],
    'coef': <List<double>>[
      <double>[6.0, 0.0],
      <double>[0.0, 6.0],
    ],
    'intercept': <double>[0.0, 0.0],
  });
  return LinearClassifier(
    model: model,
    features: features,
    reviewThreshold: threshold,
  );
}

/// Empat kelas dengan sebaran probabilitas yang tidak rata, supaya
/// `alternatives` benar-benar bisa dibuktikan sebagai potongan top-3 dan bukan
/// seluruh distribusi.
///
/// Untuk `'mie'` logitnya [6, 0, 4, 1]: peringkat Makanan > Camilan >
/// Lainnya > Minuman, dan jumlah tiga teratas < 1.
LinearClassifier _fourClass({double threshold = 0.6}) {
  final LinearModel model = LinearModel.fromJson(<String, dynamic>{
    'classes': <String>['Makanan', 'Minuman', 'Camilan', 'Lainnya'],
    'coef': <List<double>>[
      <double>[6.0, 0.0],
      <double>[0.0, 6.0],
      <double>[4.0, 4.0],
      <double>[1.0, 0.0],
    ],
    'intercept': <double>[0.0, 0.0, 0.0, 0.0],
  });
  return LinearClassifier(
    model: model,
    features: _twoTermFeatures(),
    reviewThreshold: threshold,
  );
}

Map<String, dynamic> _productionModel() {
  return jsonDecode(
    File('assets/model_kategori_linear.json').readAsStringSync(),
  ) as Map<String, dynamic>;
}

LinearClassifier _productionClassifier(Map<String, dynamic> model) {
  return LinearClassifier(
    model: LinearModel.fromJson(model),
    features: FeatureExtractor.fromJson(
      model['blocks'] as Map<String, dynamic>,
    ),
    reviewThreshold: (model['review_threshold'] as num).toDouble(),
  );
}

void main() {
  test('prediksi jelas melewati gerbang review', () {
    final LinearPrediction p = _classifier().predict('mie');
    expect(p.topLabel, 'Makanan');
    expect(p.needsReview, isFalse);
    expect(p.confidence, greaterThan(0.9));
  });

  test('vektor kosong selalu butuh review', () {
    final LinearPrediction p = _classifier().predict('zzz');
    expect(p.needsReview, isTrue);
    expect(p.hasFeatures, isFalse);
    // `confidence` tetap jujur: puncak distribusi `softmax(intercept)`, sama
    // dengan `replay('')` di Python. Aturan review tidak boleh mengubahnya.
    expect(p.confidence, p.probabilities.reduce(math.max));

    // Bahkan dengan ambang 0.0 (semua confidence lolos), vektor kosong tetap
    // ditolak: aturan kosong berdiri sendiri, bukan efek samping ambang.
    final LinearPrediction permissive = _classifier(threshold: 0.0)
        .predict('zzz');
    expect(permissive.hasFeatures, isFalse);
    expect(permissive.confidence, greaterThan(0.0));
    expect(permissive.confidence, greaterThanOrEqualTo(0.0));
    expect(permissive.needsReview, isTrue);
  });

  test('confidence selalu puncak distribusi, juga saat vektor kosong', () {
    final LinearPrediction known = _classifier().predict('mie');
    expect(known.hasFeatures, isTrue);
    expect(known.confidence, known.probabilities.reduce(math.max));

    final LinearPrediction empty = _classifier().predict('zzz');
    expect(empty.hasFeatures, isFalse);
    expect(empty.confidence, empty.probabilities.reduce(math.max));
    expect(empty.confidence, greaterThan(0.0));
  });

  test('ambang tinggi memaksa review', () {
    final LinearPrediction p = _classifier(threshold: 0.999999).predict('mie');
    expect(p.needsReview, isTrue);
  });

  test('alternatif diurutkan menurun dan maksimal tiga', () {
    final LinearPrediction p = _classifier().predict('mie');
    expect(p.alternatives.length, lessThanOrEqualTo(3));
    final List<double> vals = p.alternatives.values.toList();
    for (int i = 1; i < vals.length; i++) {
      expect(vals[i] <= vals[i - 1], isTrue);
    }
  });

  test('probabilitas selalu berjumlah satu', () {
    final LinearPrediction p = _classifier().predict('teh');
    expect(
      p.probabilities.fold(0.0, (double a, double b) => a + b),
      closeTo(1.0, 1e-9),
    );
  });

  test('probabilitas sejajar urutan kelas dan puncaknya adalah topLabel', () {
    final LinearPrediction p = _classifier().predict('mie');
    expect(p.probabilities.length, 2);
    // Indeks 0 milik 'Makanan', indeks 1 milik 'Minuman'.
    expect(p.probabilities[0], greaterThan(0.99));
    expect(p.probabilities[1], lessThan(0.01));
    expect(p.topLabel, 'Makanan');
    expect(p.confidence, p.probabilities[0]);
  });

  test('alternatif adalah top-3 dari distribusi 4 kelas, bukan seluruhnya', () {
    final LinearPrediction p = _fourClass().predict('mie');
    expect(p.probabilities.length, 4);
    expect(p.alternatives.length, 3);
    expect(p.alternatives.keys.toList(), <String>[
      'Makanan',
      'Camilan',
      'Lainnya',
    ]);

    final List<double> vals = p.alternatives.values.toList();
    for (int i = 1; i < vals.length; i++) {
      expect(vals[i], lessThan(vals[i - 1]));
    }

    // Kelas keempat (Minuman) tidak muat, jadi jumlah top-3 harus < 1.
    final double topThree = vals.fold(0.0, (double a, double b) => a + b);
    expect(topThree, lessThan(1.0));
    expect(
      p.probabilities.fold(0.0, (double a, double b) => a + b),
      closeTo(1.0, 1e-9),
    );
  });

  test('margin = probabilitas top-1 dikurangi top-2', () {
    final LinearPrediction p = _fourClass().predict('mie');
    final List<double> vals = p.alternatives.values.toList();
    expect(p.margin, closeTo(vals[0] - vals[1], 1e-12));
  });

  test('model satu kelas: margin 1.0 dan tidak perlu review', () {
    final FeatureExtractor features = FeatureExtractor.fromJson(
      <String, dynamic>{
        'word': <String, dynamic>{
          'analyzer': 'word',
          'ngram_range': <int>[1, 1],
          'sublinear_tf': true,
          'vocabulary': <String, int>{'mie': 0},
          'idf': <double>[1.0],
        },
        'char_wb': <String, dynamic>{
          'analyzer': 'char_wb',
          'ngram_range': <int>[2, 2],
          'sublinear_tf': true,
          'vocabulary': <String, int>{},
          'idf': <double>[],
        },
      },
    );
    final LinearClassifier clf = LinearClassifier(
      model: LinearModel.fromJson(<String, dynamic>{
        'classes': <String>['Makanan'],
        'coef': <List<double>>[
          <double>[2.0],
        ],
        'intercept': <double>[0.0],
      }),
      features: features,
      reviewThreshold: 0.5,
    );

    final LinearPrediction p = clf.predict('mie');
    expect(p.topLabel, 'Makanan');
    expect(p.confidence, closeTo(1.0, 1e-12));
    expect(p.margin, 1.0);
    expect(p.needsReview, isFalse);
    expect(p.alternatives.length, 1);
  });

  test('lebar coef yang tidak cocok dengan dimensi fitur ditolak', () {
    expect(
      () => LinearClassifier(
        model: LinearModel.fromJson(<String, dynamic>{
          'classes': <String>['Makanan'],
          'coef': <List<double>>[
            <double>[1.0, 2.0, 3.0],
          ],
          'intercept': <double>[0.0],
        }),
        features: _twoTermFeatures(),
        reviewThreshold: 0.5,
      ),
      throwsArgumentError,
    );
  });

  test(
    'aset produksi: 15 kelas, probabilitas menjumlah satu, item dikenal',
    () {
      final Map<String, dynamic> model = _productionModel();
      final LinearClassifier clf = _productionClassifier(model);

      final LinearPrediction p = clf.predict('mie instan goreng');
      expect(p.probabilities.length, 15);
      expect(
        p.probabilities.fold(0.0, (double a, double b) => a + b),
        closeTo(1.0, 1e-9),
      );
      expect(p.topLabel, isNotEmpty);
      expect(p.confidence, greaterThan(0.0));
      expect(p.confidence, lessThanOrEqualTo(1.0));
      expect(p.alternatives.length, 3);

      // Angka oracle `ML/export_linear.py::replay` untuk teks yang sama.
      expect(p.topLabel, 'Makanan');
      expect(p.confidence, closeTo(0.993065, 1e-3));
      expect(p.margin, closeTo(0.991949, 1e-3));
      expect(p.needsReview, isFalse);
    },
  );

  test('aset produksi: input sampah tidak pernah lolos gerbang review', () {
    final Map<String, dynamic> model = _productionModel();
    final FeatureExtractor fx = FeatureExtractor.fromJson(
      model['blocks'] as Map<String, dynamic>,
    );
    final LinearClassifier clf = _productionClassifier(model);

    // `predict` menerima teks ternormalisasi. Normalizer resmi mengubah 'zzz'
    // menjadi 'zz'; tanpa normalisasi pun hasilnya tetap di bawah ambang.
    final LinearPrediction raw = clf.predict('zzz');
    expect(raw.needsReview, isTrue);
    expect(raw.confidence, lessThan(0.37));

    final String normalized = IndonesianTextPreprocessor().normalize('zzz');
    expect(normalized, 'zz');
    // Tetap ada fitur char_wb ('zz'), jadi jalur vektor kosong tidak aktif di
    // sini; yang menahan prediksi adalah ambang keyakinan.
    expect(fx.transform(normalized).isEmpty, isFalse);

    final LinearPrediction p = clf.predict(normalized);
    expect(p.needsReview, isTrue);
    expect(p.confidence, lessThan(0.37));
    expect(p.confidence, closeTo(0.176246, 1e-3));
  });

  test('aset produksi: teks kosong = softmax(intercept), tetap butuh review', () {
    final Map<String, dynamic> model = _productionModel();
    final FeatureExtractor fx = FeatureExtractor.fromJson(
      model['blocks'] as Map<String, dynamic>,
    );
    final LinearClassifier clf = _productionClassifier(model);

    expect(fx.transform('').isEmpty, isTrue);

    final LinearPrediction p = clf.predict('');
    // Paritas `ML/export_linear.py::replay('')` = softmax(intercept): puncaknya
    // 0.175649561 untuk 'Makanan'. `confidence` tidak boleh dipaksa nol.
    expect(p.hasFeatures, isFalse);
    expect(p.topLabel, 'Makanan');
    expect(p.confidence, closeTo(0.175650, 1e-5));
    expect(p.confidence, p.probabilities.reduce(math.max));
    expect(
      p.probabilities.fold(0.0, (double a, double b) => a + b),
      closeTo(1.0, 1e-9),
    );
    // Vektor kosong tidak pernah lolos gerbang, walau confidence 0.1756 < 0.37
    // kebetulan juga di bawah ambang.
    expect(p.needsReview, isTrue);
  });
}
