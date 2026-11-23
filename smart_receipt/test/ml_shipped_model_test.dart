import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/item_classifier.dart';

/// Gate kualitas untuk aset yang benar-benar dikirim ke aplikasi.
///
/// Dataset evaluasi `assets/eval_dataset_dummy.json` berasal dari split **test**
/// `Dataset_SmartReceipt_Sintetis.csv` (produk tidak pernah dilihat model),
/// berimbang 20 baris per label = 300 sampel. Ground truth `categoryId` adalah
/// id kategori aplikasi dari `label_to_category_id` artefak model, jadi
/// perbandingan terjadi di ruang 9 kategori yang dipakai aplikasi.
///
/// Ambang di bawah adalah kontrak Task 11. **Jangan menurunkannya** untuk
/// membuat test hijau: bila gagal, itu temuan yang harus dilaporkan.
const double _minAccuracy = 0.70;
const double _minCoverage = 0.60;
const double _minAcceptedAccuracy = 0.92;

/// Anggaran latensi per item (milidetik), diukur pada teks struk realistis.
const double _maxMeanMillis = 10.0;

late ItemClassifier _classifier;
late List<Map<String, dynamic>> _samples;

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final Map<String, dynamic> fixture =
        _readJson('assets/eval_dataset_dummy.json');
    _samples = <Map<String, dynamic>>[
      for (final dynamic sample in fixture['samples'] as List<dynamic>)
        sample as Map<String, dynamic>,
    ];

    _classifier = ItemClassifier();
    final bool ready = await _classifier.loadFromJson(
      modelJson: _readJson(ItemClassifier.modelAsset),
      catalogJson: _readJson(ItemClassifier.catalogAsset),
      rulesJson: _readJson(ItemClassifier.rulesAsset),
    );
    expect(ready, isTrue, reason: 'aset model yang dikirim gagal dimuat');
  });

  test('aset yang dikirim memenuhi lantai akurasi, cakupan, dan akurasi '
      'yang diterima', () {
    expect(_samples.length, 300);

    int correct = 0;
    int accepted = 0;
    int acceptedCorrect = 0;
    final Map<ItemPredictionSource, int> sources =
        <ItemPredictionSource, int>{};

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

    final double accuracy = correct / _samples.length;
    final double coverage = accepted / _samples.length;
    final double acceptedAccuracy =
        accepted == 0 ? 0.0 : acceptedCorrect / accepted;

    // Dicetak agar angka gate terlihat di log CI, bukan hanya saat gagal.
    // ignore: avoid_print
    print(
      'gate aset: accuracy=${(accuracy * 100).toStringAsFixed(1)}% '
      'coverage=${(coverage * 100).toStringAsFixed(1)}% '
      'acceptedAccuracy=${(acceptedAccuracy * 100).toStringAsFixed(1)}% '
      '($correct/${_samples.length} benar, $acceptedCorrect/$accepted diterima '
      'benar) sumber=${sources.map((ItemPredictionSource k, int v) => MapEntry<String, int>(k.name, v))}',
    );

    expect(
      accuracy,
      greaterThanOrEqualTo(_minAccuracy),
      reason: 'akurasi ${(accuracy * 100).toStringAsFixed(1)}% < '
          '${(_minAccuracy * 100).toStringAsFixed(0)}%',
    );
    expect(
      coverage,
      greaterThanOrEqualTo(_minCoverage),
      reason: 'cakupan ${(coverage * 100).toStringAsFixed(1)}% < '
          '${(_minCoverage * 100).toStringAsFixed(0)}%',
    );
    expect(accepted, greaterThan(0),
        reason: 'tidak ada item yang diterima otomatis');
    expect(
      acceptedAccuracy,
      greaterThanOrEqualTo(_minAcceptedAccuracy),
      reason: 'akurasi diterima '
          '${(acceptedAccuracy * 100).toStringAsFixed(1)}% < '
          '${(_minAcceptedAccuracy * 100).toStringAsFixed(0)}% '
          '($acceptedCorrect/$accepted)',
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
