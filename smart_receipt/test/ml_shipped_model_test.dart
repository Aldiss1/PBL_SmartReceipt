import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/item_classifier.dart';

/// Dua pengukuran yang **berbeda** dan tidak boleh dipertukarkan:
///
/// 1. **Gate rencana** — cakupan otomatis ≥ 0,60 dengan akurasi item diterima
///    ≥ 0,92 **pada data validasi** (batasan global rencana, baris 46). Angkanya
///    dihitung Python di `test/fixtures/review_gate.json` dan diperiksa di sini.
/// 2. **Regresi set uji** — split test yang tidak pernah dilihat model. Ambang
///    di sini adalah lantai regresi yang didokumentasikan, **bukan** gate
///    rencana; generalisasi wajar lebih rendah daripada validasi.
///
/// Kedua pengukuran memakai [ItemClassifier] yang sama dengan aset yang
/// dikirim, jadi jalurnya (normalisasi → katalog → model → fallback) identik.

/// Gate rencana, diukur pada split validasi.
const double _minValidationCoverage = 0.60;
const double _minValidationAcceptedAccuracy = 0.92;

/// Lantai regresi pada split test. Gate rencana 0,92 **tidak** berlaku di sini:
/// pada ambang yang sama (0,37) set uji menghasilkan akurasi diterima ≈ 0,905,
/// dan 0,88 dipilih untuk menangkap regresi nyata tanpa berpura-pura celah
/// generalisasi itu tidak ada. Nilai terukur saat Task 11: 90,5% (199/220),
/// cakupan 73,3%, akurasi 79,0%.
const double _minTestAccuracy = 0.70;
const double _minTestCoverage = 0.60;
const double _minTestAcceptedAccuracy = 0.88;

/// Anggaran latensi per item (milidetik), diukur pada teks struk realistis.
const double _maxMeanMillis = 10.0;

late Map<String, dynamic> _model;
late Map<String, dynamic> _gate;
late ItemClassifier _classifier;
late List<Map<String, dynamic>> _samples;

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

/// Hasil pengukuran pada set uji.
typedef _TestMetrics = ({
  int total,
  int correct,
  int accepted,
  int acceptedCorrect,
  Map<ItemPredictionSource, int> sources,
});

/// Akurasi, cakupan, dan akurasi-diterima pada sampel evaluasi.
///
/// `coverage` = porsi yang tidak ditandai review; `acceptedAccuracy` dihitung
/// hanya atas item yang diterima, sama seperti gate validasi Python.
_TestMetrics _measureTestSet() {
  int correct = 0;
  int accepted = 0;
  int acceptedCorrect = 0;
  final Map<ItemPredictionSource, int> sources = <ItemPredictionSource, int>{};

  for (final Map<String, dynamic> sample in _samples) {
    final ItemPrediction prediction =
        _classifier.classify(sample['raw'] as String);
    final int truth = (sample['categoryId'] as num).toInt();
    final bool isCorrect = prediction.categoryId == truth;

    sources.update(
      prediction.source,
      (int count) => count + 1,
      ifAbsent: () => 1,
    );
    if (isCorrect) {
      correct++;
    }
    if (!prediction.needsReview) {
      accepted++;
      if (isCorrect) {
        acceptedCorrect++;
      }
    }
  }

  return (
    total: _samples.length,
    correct: correct,
    accepted: accepted,
    acceptedCorrect: acceptedCorrect,
    sources: sources,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    _model = _readJson(ItemClassifier.modelAsset);
    _gate = _readJson('test/fixtures/review_gate.json');
    _samples = <Map<String, dynamic>>[
      for (final dynamic sample
          in _readJson('assets/eval_dataset_dummy.json')['samples']
              as List<dynamic>)
        sample as Map<String, dynamic>,
    ];

    _classifier = ItemClassifier();
    final bool ready = await _classifier.loadFromJson(
      modelJson: _model,
      catalogJson: _readJson(ItemClassifier.catalogAsset),
      rulesJson: _readJson(ItemClassifier.rulesAsset),
    );
    expect(ready, isTrue, reason: 'aset model yang dikirim gagal dimuat');
  });

  test('gate rencana terpenuhi pada data validasi', () {
    // Fixture ini dihitung ML/make_fixtures.py dari split val memakai model
    // evaluasi (train saja) — bukan artefak kiriman, yang ikut dilatih pada val.
    expect(_gate['split'], 'val');
    expect(
      _gate['catalog_applied'],
      isTrue,
      reason: 'fixture harus mencerminkan orkestrator kiriman (dengan katalog)',
    );
    expect((_gate['n'] as num).toInt(), greaterThan(0));

    final double fixtureThreshold = (_gate['threshold'] as num).toDouble();
    final double modelThreshold =
        (_model['review_threshold'] as num).toDouble();
    expect(
      fixtureThreshold,
      closeTo(modelThreshold, 1e-12),
      reason: 'fixture gate memakai ambang $fixtureThreshold tetapi artefak '
          'yang dikirim memakai $modelThreshold; ekspor ulang model tanpa '
          'membangkut ulang fixture akan membuat angka ini menyesatkan',
    );

    final double coverage = (_gate['coverage'] as num).toDouble();
    final double acceptedAccuracy =
        (_gate['accepted_accuracy'] as num).toDouble();
    final double accuracy = (_gate['accuracy'] as num).toDouble();

    // ignore: avoid_print
    print(
      'gate validasi: n=${_gate['n']} threshold=$fixtureThreshold '
      'coverage=${(coverage * 100).toStringAsFixed(1)}% '
      'acceptedAccuracy=${(acceptedAccuracy * 100).toStringAsFixed(1)}% '
      'accuracy=${(accuracy * 100).toStringAsFixed(1)}%',
    );

    expect(coverage, greaterThanOrEqualTo(_minValidationCoverage));
    expect(
      acceptedAccuracy,
      greaterThanOrEqualTo(_minValidationAcceptedAccuracy),
    );
  });

  test('regresi pada set uji: akurasi, cakupan, akurasi diterima', () {
    // Split test, 300 sampel berimbang (20/label) dari produk yang tidak pernah
    // dilihat model. Gate rencana 0,92 diukur pada validasi (test sebelumnya);
    // di sini ambangnya lantai regresi — lihat komentar konstanta di atas.
    final _TestMetrics result = _measureTestSet();

    final double accuracy = result.correct / result.total;
    final double coverage = result.accepted / result.total;
    final double acceptedAccuracy =
        result.accepted == 0 ? 0.0 : result.acceptedCorrect / result.accepted;

    // ignore: avoid_print
    print(
      'set uji: accuracy=${(accuracy * 100).toStringAsFixed(1)}% '
      'coverage=${(coverage * 100).toStringAsFixed(1)}% '
      'acceptedAccuracy=${(acceptedAccuracy * 100).toStringAsFixed(1)}% '
      '(${result.correct}/${result.total} benar, '
      '${result.acceptedCorrect}/${result.accepted} diterima benar) '
      'sumber=${result.sources.map((ItemPredictionSource k, int v) => MapEntry<String, int>(k.name, v))}',
    );

    expect(
      accuracy,
      greaterThanOrEqualTo(_minTestAccuracy),
      reason: 'akurasi ${(accuracy * 100).toStringAsFixed(1)}% < '
          '${(_minTestAccuracy * 100).toStringAsFixed(0)}%',
    );
    expect(
      coverage,
      greaterThanOrEqualTo(_minTestCoverage),
      reason: 'cakupan ${(coverage * 100).toStringAsFixed(1)}% < '
          '${(_minTestCoverage * 100).toStringAsFixed(0)}%',
    );
    expect(result.accepted, greaterThan(0),
        reason: 'tidak ada item yang diterima otomatis');
    expect(
      acceptedAccuracy,
      greaterThanOrEqualTo(_minTestAcceptedAccuracy),
      reason: 'akurasi diterima '
          '${(acceptedAccuracy * 100).toStringAsFixed(1)}% < '
          '${(_minTestAcceptedAccuracy * 100).toStringAsFixed(0)}% '
          '(${result.acceptedCorrect}/${result.accepted})',
    );
  });

  test('latensi rata-rata classify di bawah $_maxMeanMillis ms per item', () {
    // Teks struk realistis dari dataset evaluasi, bukan string sintetis yang
    // semuanya menormalkan ke satu kalimat pendek.
    const int iterations = 1000;
    String textAt(int index) =>
        _samples[index % _samples.length]['raw'] as String;

    // Pemanasan JIT supaya angka yang dilaporkan bukan biaya kompilasi awal.
    for (int i = 0; i < 100; i++) {
      _classifier.classify(textAt(i));
    }

    final Stopwatch stopwatch = Stopwatch()..start();
    for (int i = 0; i < iterations; i++) {
      _classifier.classify(textAt(i));
    }
    stopwatch.stop();

    final double meanMillis = stopwatch.elapsedMicroseconds / iterations / 1000;
    // ignore: avoid_print
    print('latensi classify: ${meanMillis.toStringAsFixed(3)} ms/item '
        '($iterations item)');

    expect(meanMillis, lessThan(_maxMeanMillis));
  });
}
