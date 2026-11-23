import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/feature_extractor.dart';

/// Model mini yang meniru bentuk artefak asli: dua blok, bobot 1/akar(2),
/// sehingga gabungan keduanya (masing-masing L2 = 1) juga bernorma 1.
Map<String, dynamic> _tinyBlocks({double? weight}) {
  final double w = weight ?? 1 / math.sqrt(2);
  return <String, dynamic>{
    'word': <String, dynamic>{
      'analyzer': 'word',
      'ngram_range': <int>[1, 2],
      'sublinear_tf': true,
      'lowercase': true,
      'norm': 'l2',
      'token_pattern': r'(?u)\b\w\w+\b',
      'vocabulary': <String, int>{'mie': 0, 'instan': 1, 'mie instan': 2},
      'idf': <double>[1.0, 1.0, 1.0],
      'weight': w,
    },
    'char_wb': <String, dynamic>{
      'analyzer': 'char_wb',
      'ngram_range': <int>[2, 2],
      'sublinear_tf': true,
      'lowercase': true,
      'norm': 'l2',
      'vocabulary': <String, int>{' m': 0, 'mi': 1, 'ie': 2},
      'idf': <double>[1.0, 1.0, 1.0],
      'weight': w,
    },
  };
}

FeatureExtractor _tiny({double? weight}) =>
    FeatureExtractor.fromJson(_tinyBlocks(weight: weight));

double _norm(SparseVector v) =>
    math.sqrt(
      v.values.values.fold<double>(0.0, (double s, double x) => s + x * x),
    );

void main() {
  test('dimensi = jumlah fitur dua blok', () {
    expect(_tiny().dimension, 6);
  });

  test('vektor hasil transform ternormalisasi L2', () {
    final SparseVector v = _tiny().transform('mie instan');
    expect(_norm(v), closeTo(1.0, 1e-9));
  });

  test('bobot blok benar-benar diterapkan, bukan diabaikan', () {
    // Tanpa bobot 1/akar(2) tiap blok, norma gabungan = akar(2).
    final SparseVector v = _tiny(weight: 1.0).transform('mie instan');
    expect(_norm(v), closeTo(math.sqrt(2), 1e-9));
  });

  test('teks tanpa token dikenal menghasilkan vektor kosong', () {
    expect(_tiny().transform('xyz').values, isEmpty);
  });

  test('norm selain l2 ditolak, bukan diabaikan', () {
    final Map<String, dynamic> blocks = _tinyBlocks();
    (blocks['word'] as Map<String, dynamic>)['norm'] = 'l1';
    expect(() => FeatureExtractor.fromJson(blocks), throwsArgumentError);
  });

  test('sublinear_tf false memakai tf mentah', () {
    final FeatureExtractor fx = FeatureExtractor.fromJson(<String, dynamic>{
      'word': <String, dynamic>{
        'analyzer': 'word',
        'ngram_range': <int>[1, 1],
        'sublinear_tf': false,
        'lowercase': true,
        'vocabulary': <String, int>{'aa': 0, 'bb': 1},
        'idf': <double>[1.0, 1.0],
        'weight': 1.0,
      },
      'char_wb': <String, dynamic>{
        'analyzer': 'char_wb',
        'ngram_range': <int>[2, 2],
        'sublinear_tf': false,
        'lowercase': true,
        'vocabulary': <String, int>{},
        'idf': <double>[],
        'weight': 1.0,
      },
    });
    final SparseVector v = fx.transform('aa aa bb');
    // tf mentah: aa=2, bb=1 -> [2, 1] / akar(5).
    expect(v.values[0], closeTo(2 / math.sqrt(5), 1e-12));
    expect(v.values[1], closeTo(1 / math.sqrt(5), 1e-12));
  });

  test('teks sangat panjang tidak meledak', () {
    final String long = List<String>.filled(400, 'mie instan').join(' ');
    final Stopwatch sw = Stopwatch()..start();
    _tiny().transform(long);
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(200));
  });

  test('konfigurasi aset produksi termuat dan menghasilkan vektor unit', () {
    final Map<String, dynamic> model = jsonDecode(
      File('assets/model_kategori_linear.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final FeatureExtractor fx = FeatureExtractor.fromJson(
      model['blocks'] as Map<String, dynamic>,
    );
    expect(fx.dimension, 30000);
    final SparseVector v = fx.transform('mie instan goreng');
    expect(v.values, isNotEmpty);
    final double norm =
        v.values.values.fold(0.0, (double s, double x) => s + x * x);
    expect(norm, closeTo(1.0, 1e-9));
  });
}
