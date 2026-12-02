import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;

import '../models/categories.dart';
import 'catalog_matcher.dart';
import 'feature_extractor.dart';
import 'linear_classifier.dart';
import 'text_normalizer.dart';
import 'tflite_classifier.dart';

/// Lapisan yang menghasilkan sebuah [ItemPrediction].
enum ItemPredictionSource {
  /// Kecocokan persis/token-set/fuzzy dengan katalog produk.
  catalog,

  /// Prediksi model linear setelah teks dinormalkan.
  model,

  /// Tidak ada sinyal yang bisa dipakai; pemanggil harus meminta konfirmasi.
  fallback,
}

/// Satu prediksi kategori untuk satu baris item struk.
class ItemPrediction {
  const ItemPrediction({
    required this.topLabel,
    required this.categoryId,
    required this.confidence,
    required this.needsReview,
    required this.source,
  });

  /// Label kategori pemenang, mis. `'Makanan'` atau `'Pakaian & Fashion'`.
  ///
  /// Pada jalur [ItemPredictionSource.fallback] nilainya `fallback_label` dari
  /// artefak model (`'Perlu Review'`), bukan label kategori.
  final String topLabel;

  /// Id kategori aplikasi (`kAppCategories`), selalu 1..9.
  final int categoryId;

  /// Skor keyakinan 0..1: skor katalog atau probabilitas softmax model.
  ///
  /// Selalu 0.0 pada jalur fallback.
  final double confidence;

  /// True bila prediksi tidak boleh diterima otomatis.
  final bool needsReview;

  /// Asal prediksi.
  final ItemPredictionSource source;
}

/// Titik masuk inferensi kategori untuk satu baris item struk.
///
/// Urutannya: normalisasi teks **sekali**, lalu katalog, lalu model linear.
/// Katalog hanya lapisan opsional di depan model — bila asetnya hilang atau
/// rusak, model tetap dipakai (Review Focus 2). Bila model sendiri tidak bisa
/// dimuat, [classify] mengembalikan fallback dan tidak pernah melempar.
///
/// Pemanggil tipikal:
///
/// ```dart
/// final ItemClassifier classifier = ItemClassifier();
/// await classifier.load();
/// final ItemPrediction prediction = classifier.classify('BERAS RAMOS 5KG');
/// ```
class ItemClassifier {
  /// Artefak model linear-softmax beserta `label_to_category_id`.
  static const String modelAsset = 'assets/model_kategori_linear.json';

  /// Aset katalog produk; opsional saat runtime.
  static const String catalogAsset = 'assets/katalog_produk.json';

  /// Tabel aturan normalisasi teks.
  static const String rulesAsset = 'assets/text_normalization_id.json';

  /// Model TFLite; jalur utama inferensi. Bila gagal dimuat, jalur JSON
  /// ([modelAsset]) dipakai.
  static const String tfliteAsset = 'assets/model_kategori_linear.tflite';

  /// Ambang review bila artefak tidak menuliskan `review_threshold`.
  static const double _defaultReviewThreshold = 0.5;

  /// Label fallback bila artefak tidak menuliskan `fallback_label`.
  static const String _defaultFallbackLabel = 'Perlu Review';

  IndonesianTextPreprocessor _preprocessor = IndonesianTextPreprocessor();
  LinearClassifier? _classifier;
  TfliteClassifier? _tflite;
  CatalogMatcher? _catalog;
  /// Dimensi input TFLite; diambil dari `blocks` artefak JSON.
  int _tfliteDimension = 0;

  /// `label_to_category_id` dari artefak model.
  ///
  /// Sengaja dibaca dari JSON, bukan lewat [kCategoryIdForName]: model punya 15
  /// label sedangkan aplikasi 9, sehingga `'Pakaian & Fashion'` harus menjadi 8
  /// (bukan 9). Label yang absen dari peta jatuh ke [kFallbackCategoryId].
  Map<String, int> _labelToCategoryId = const <String, int>{};

  String _fallbackLabel = _defaultFallbackLabel;
  bool _isReady = false;

  /// True bila model sudah termuat dan [classify] boleh memakainya.
  ///
  /// Katalog dan tabel aturan tidak memengaruhi nilai ini: keduanya boleh gagal
  /// tanpa mematikan model.
  bool get isReady => _isReady;

  /// Memuat ketiga aset lewat `rootBundle`, lalu mendelegasikan ke
  /// [loadFromJson].
  ///
  /// Tidak pernah melempar: setiap aset yang gagal dibaca atau didekode dicatat
  /// lewat [debugPrint] dan komponennya dimatikan sendirian. Kembaliannya sama
  /// dengan [isReady].
  ///
  /// Model TFLite dicoba lebih dulu; bila gagal (aset tidak ada, runtime
  /// LiteRT tidak tersedia, model rusak), jalur JSON tetap dipakai dan
  /// kegagalan dicatat lewat [debugPrint].
  Future<bool> load() async {
    final Map<String, dynamic>? modelJson = await _readAsset(modelAsset);
    final Map<String, dynamic>? catalogJson = await _readAsset(catalogAsset);
    final Map<String, dynamic>? rulesJson = await _readAsset(rulesAsset);
    final bool ready = _apply(
      modelJson: modelJson,
      catalogJson: catalogJson,
      rulesJson: rulesJson,
    );
    if (ready) {
      await _tryLoadTflite();
    }
    return ready;
  }

  /// Mencoba memuat model TFLite; tidak pernah melempar.
  Future<void> _tryLoadTflite() async {
    try {
      final LiteRtRunner runner = await LiteRtRunner.fromAsset(tfliteAsset);
      _tflite?.close();
      _tflite = TfliteClassifier(runner);
    } catch (error) {
      _tflite = null;
      debugPrint('ItemClassifier: TFLite gagal dimuat, jalur JSON aktif: $error');
    }
  }

  /// Jalur pemuatan untuk test: memakai isi aset yang sudah dibaca pemanggil,
  /// sehingga test tidak butuh `rootBundle`.
  ///
  /// Kegagalan ditangani per komponen, sama seperti [load]:
  ///
  /// * model gagal → [isReady] false, [classify] mengembalikan fallback,
  /// * katalog gagal → tanpa katalog, [isReady] tetap true,
  /// * aturan gagal → tabel bawaan [IndonesianTextPreprocessor], [isReady]
  ///   tetap true.
  Future<bool> loadFromJson({
    required Map<String, dynamic> modelJson,
    required Map<String, dynamic> catalogJson,
    required Map<String, dynamic> rulesJson,
  }) async {
    return _apply(
      modelJson: modelJson,
      catalogJson: catalogJson,
      rulesJson: rulesJson,
    );
  }

  /// Mengklasifikasi satu baris item struk mentah.
  ///
  /// Tidak pernah melempar, untuk input apa pun (termasuk `''`, teks sangat
  /// panjang, dan karakter non-ASCII). Teks dinormalkan tepat sekali; hasilnya
  /// dipakai bersama oleh pencocok katalog dan ekstraktor fitur.
  ///
  /// Sebelum [load]/[loadFromJson] berhasil dan setelah [dispose], hasilnya
  /// selalu prediksi fallback (`needsReview` true, id [kFallbackCategoryId]),
  /// bukan exception: pemanggil boleh memanggilnya kapan saja.
  Future<ItemPrediction> classify(String rawText) async {
    final String normalized;
    try {
      normalized = _preprocessor.normalize(rawText);
    } catch (error) {
      debugPrint('ItemClassifier: normalisasi gagal: $error');
      return _fallbackPrediction();
    }

    if (normalized.isEmpty) {
      return _fallbackPrediction();
    }

    // Model tidak siap berarti aplikasi sedang di jalur review manual; katalog
    // pun tidak dipakai supaya perilakunya seragam.
    if (!_isReady) {
      return _fallbackPrediction();
    }

    final CatalogMatcher? catalog = _catalog;
    if (catalog != null) {
      try {
        final CatalogHit? hit = catalog.match(normalized);
        if (hit != null) {
          return ItemPrediction(
            topLabel: hit.label,
            categoryId: hit.categoryId,
            confidence: hit.score,
            needsReview: false,
            source: ItemPredictionSource.catalog,
          );
        }
      } catch (error) {
        // Katalog rusak saat dipakai tidak boleh menjatuhkan inferensi.
        debugPrint('ItemClassifier: pencocokan katalog gagal: $error');
      }
    }

    final LinearClassifier? classifier = _classifier;
    if (classifier == null) {
      return _fallbackPrediction();
    }

    // Jalur TFLite: dicoba lebih dulu; kegagalan satu kali jatuh ke JSON.
    final TfliteClassifier? tflite = _tflite;
    if (tflite != null) {
      try {
        return await _classifyWithTflite(tflite, classifier, normalized);
      } catch (error) {
        debugPrint('ItemClassifier: prediksi TFLite gagal, jalur JSON: $error');
      }
    }

    try {
      final LinearPrediction prediction = classifier.predict(normalized);
      return ItemPrediction(
        topLabel: prediction.topLabel,
        categoryId: _categoryIdForLabel(prediction.topLabel),
        confidence: prediction.confidence,
        needsReview: prediction.needsReview,
        source: ItemPredictionSource.model,
      );
    } catch (error) {
      debugPrint('ItemClassifier: prediksi model gagal: $error');
      return _fallbackPrediction();
    }
  }

  /// Prediksi lewat TFLite dengan metadata gerbang review dari jalur JSON.
  Future<ItemPrediction> _classifyWithTflite(
    TfliteClassifier tflite,
    LinearClassifier classifier,
    String normalized,
  ) async {
    final SparseVector vector = classifier.features.transform(normalized);
    if (vector.isEmpty) {
      // Vektor kosong: paritas dengan jalur JSON — needsReview true, label
      // argmax dari intercept (TFLite tetap dipanggil agar distribusi jujur).
      final Float32List zeroInput = Float32List(_tfliteDimension);
      final Float32List probabilities = await tflite.predictDense(zeroInput);
      return _predictionFromProbabilities(
        probabilities,
        classifier,
        hasFeatures: false,
      );
    }
    final Float32List dense = Float32List(_tfliteDimension);
    vector.values.forEach((int index, double value) {
      if (index >= 0 && index < _tfliteDimension) {
        dense[index] = value;
      }
    });
    final Float32List probabilities = await tflite.predictDense(dense);
    return _predictionFromProbabilities(
      probabilities,
      classifier,
      hasFeatures: true,
    );
  }

  /// Mengubah distribusi probabilitas TFLite menjadi [ItemPrediction],
  /// memakai ambang review dan peta label dari artefak JSON.
  ItemPrediction _predictionFromProbabilities(
    Float32List probabilities,
    LinearClassifier classifier,
    {required bool hasFeatures}
  ) {
    int top = 0;
    for (int i = 1; i < probabilities.length; i++) {
      if (probabilities[i] > probabilities[top]) {
        top = i;
      }
    }
    final String topLabel = classifier.model.classes[top];
    final double confidence = probabilities[top];
    return ItemPrediction(
      topLabel: topLabel,
      categoryId: _categoryIdForLabel(topLabel),
      confidence: confidence,
      needsReview: !hasFeatures || confidence < classifier.reviewThreshold,
      source: ItemPredictionSource.model,
    );
  }

  /// Melepas lapisan katalog; dipakai test untuk membuktikan model tetap
  /// bekerja tanpa katalog (Review Focus 2).
  ///
  /// [isReady] tidak berubah: model tetap siap.
  void detachCatalogForTest() {
    _catalog = null;
  }

  /// Melepas referensi model dan katalog.
  ///
  /// Setelah dipanggil [classify] mengembalikan fallback; pemanggilan ulang
  /// [load] atau [loadFromJson] memulihkannya.
  void dispose() {
    _classifier = null;
    _tflite?.close();
    _tflite = null;
    _catalog = null;
    _isReady = false;
  }

  // ---------------------------------------------------------------------------
  // Pemuatan per komponen
  // ---------------------------------------------------------------------------

  /// Menerapkan isi aset ke setiap komponen secara terpisah.
  ///
  /// Parameter null berarti aset itu gagal dibaca. Metode ini tidak melempar.
  bool _apply({
    required Map<String, dynamic>? modelJson,
    required Map<String, dynamic>? catalogJson,
    required Map<String, dynamic>? rulesJson,
  }) {
    _classifier = null;
    _catalog = null;
    _isReady = false;
    _preprocessor = IndonesianTextPreprocessor();
    _labelToCategoryId = const <String, int>{};
    _fallbackLabel = _defaultFallbackLabel;

    // Metadata model dibaca lebih dulu agar label fallback tetap terpakai walau
    // bagian numerik artefak rusak.
    if (modelJson != null) {
      final Object? rawFallback = modelJson['fallback_label'];
      if (rawFallback is String && rawFallback.trim().isNotEmpty) {
        _fallbackLabel = rawFallback;
      }
      _labelToCategoryId = _readLabelMap(modelJson['label_to_category_id']);
    }

    if (rulesJson != null) {
      try {
        _preprocessor.loadFromRules(rulesJson);
      } catch (error) {
        // Tabel bawaan preprocessor tetap berlaku.
        debugPrint('ItemClassifier: aturan normalisasi gagal: $error');
      }
    }

    if (catalogJson != null) {
      try {
        _catalog = CatalogMatcher.fromJson(catalogJson);
      } catch (error) {
        // Katalog hanya lapisan opsional; model tetap boleh dipakai.
        debugPrint('ItemClassifier: katalog gagal dimuat: $error');
      }
    }

    if (modelJson != null) {
      try {
        final LinearModel model = LinearModel.fromJson(modelJson);
        final FeatureExtractor features = FeatureExtractor.fromJson(
          _asJsonObject(modelJson['blocks'], 'blocks'),
        );
        final double reviewThreshold =
            (modelJson['review_threshold'] as num?)?.toDouble() ??
                _defaultReviewThreshold;
        _classifier = LinearClassifier(
          model: model,
          features: features,
          reviewThreshold: reviewThreshold,
        );
        _isReady = true;
      } catch (error) {
        debugPrint('ItemClassifier: model gagal dimuat: $error');
        _classifier = null;
        _isReady = false;
      }
    }

    // Dimensi input TFLite mengikuti lebar koefisien artefak (word + char_wb);
    // default nol saat artefak JSON tidak tersedia.
    _tfliteDimension = _classifier?.model.dimension ?? 0;

    return _isReady;
  }

  /// Membaca satu aset JSON; null (setelah [debugPrint]) bila gagal.
  Future<Map<String, dynamic>?> _readAsset(String assetPath) async {
    try {
      final String raw = await rootBundle.loadString(assetPath);
      return _asJsonObject(jsonDecode(raw), assetPath);
    } catch (error) {
      debugPrint('ItemClassifier: gagal membaca $assetPath: $error');
      return null;
    }
  }

  /// Id kategori untuk [label] dari peta model, fallback [kFallbackCategoryId].
  int _categoryIdForLabel(String label) =>
      _labelToCategoryId[label] ?? kFallbackCategoryId;

  ItemPrediction _fallbackPrediction() {
    return ItemPrediction(
      topLabel: _fallbackLabel,
      categoryId: kFallbackCategoryId,
      confidence: 0.0,
      needsReview: true,
      source: ItemPredictionSource.fallback,
    );
  }

  /// Membaca `label_to_category_id`; nilai non-numerik diabaikan.
  static Map<String, int> _readLabelMap(Object? raw) {
    if (raw == null) {
      return const <String, int>{};
    }
    if (raw is! Map) {
      debugPrint(
        'ItemClassifier: label_to_category_id bukan objek JSON; '
        'semua label jatuh ke $kFallbackCategoryId',
      );
      return const <String, int>{};
    }
    return <String, int>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.value is num)
          entry.key.toString(): (entry.value as num).toInt(),
    };
  }

  static Map<String, dynamic> _asJsonObject(Object? value, String name) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return <String, dynamic>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key.toString(): entry.value,
      };
    }
    throw ArgumentError.value(value, name, 'harus berupa objek JSON');
  }
}
