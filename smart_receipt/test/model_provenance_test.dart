import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smart_receipt/ocr/tfidf_classifier.dart';

/// Guards the `source_format` provenance marker.
///
/// The app can receive a model that was exported straight from the training
/// pipeline (JSON) or converted from a scikit-learn `.joblib` artifact. Dart
/// cannot read pickle, so the conversion happens in Python; this marker records
/// which path produced the weights. It must be purely informational: adding or
/// removing it may not change a single prediction.
Map<String, dynamic> _tinyModel({String? sourceFormat}) {
  return <String, dynamic>{
    'classes': <String>['Makanan', 'Minuman'],
    'analyzer': 'char_wb',
    'ngram_range': <int>[2, 4],
    'sublinear_tf': true,
    'norm': 'l2',
    'lowercase': true,
    'preprocessing': 'flutter_id_v1',
    'vocabulary': <String, int>{
      ' mi': 0,
      'mie': 1,
      'ie ': 2,
      ' ai': 3,
      'air': 4,
      'ir ': 5,
    },
    'idf': <double>[2.0, 2.0, 2.0, 3.0, 3.0, 3.0],
    'class_log_prior': <double>[-0.6931, -0.6931],
    'feature_log_prob': <List<double>>[
      <double>[-0.5, -0.5, -0.5, -3.0, -3.0, -3.0],
      <double>[-3.0, -3.0, -3.0, -0.5, -0.5, -0.5],
    ],
    'review_margin': 1.0,
    'fallback_label': 'Perlu Review',
    'source_format': ?sourceFormat,
  };
}

TfidfNaiveBayesEngine _engine(Map<String, dynamic> payload) {
  return TfidfNaiveBayesEngine()
    ..loadFromJsonString(jsonEncode(payload));
}

void main() {
  test('absent provenance marker reads as null', () {
    final TfidfNaiveBayesEngine engine = _engine(_tinyModel());
    expect(engine.sourceFormat, isNull);
    expect(engine.classCount, 2);
  });

  test('joblib provenance is recorded', () {
    final TfidfNaiveBayesEngine engine =
        _engine(_tinyModel(sourceFormat: 'joblib'));
    expect(engine.sourceFormat, 'joblib');
  });

  test('provenance marker never changes predictions', () {
    final TfidfNaiveBayesEngine plain = _engine(_tinyModel());
    final TfidfNaiveBayesEngine joblib =
        _engine(_tinyModel(sourceFormat: 'joblib'));

    for (final String text in <String>['mie', 'air', 'mie goreng']) {
      final TfidfPrediction a = plain.predict(text);
      final TfidfPrediction b = joblib.predict(text);
      expect(b.topLabel, a.topLabel, reason: 'text=$text');
      expect(b.margin, closeTo(a.margin, 1e-9), reason: 'text=$text');
      expect(b.needsReview, a.needsReview, reason: 'text=$text');
    }
  });

  test('shipped asset declares a known provenance value', () {
    final Map<String, dynamic> model = jsonDecode(
      File('assets/model_kategori_produk.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final TfidfNaiveBayesEngine engine = TfidfNaiveBayesEngine()
      ..loadFromJsonString(jsonEncode(model));

    expect(engine.classCount, 15);
    // null is valid: artifacts written before the marker existed.
    if (engine.sourceFormat != null) {
      expect(<String>['joblib', 'json'], contains(engine.sourceFormat));
    }
  });
}
