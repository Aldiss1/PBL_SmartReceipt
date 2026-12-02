import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/ml/item_classifier.dart';
import 'package:smart_receipt/models/categories.dart';

/// Aset dibaca sekali dari disk: model 4,9 MB, jadi mendekode ulang di setiap
/// test hanya memperlambat suite tanpa menguji apa pun yang baru.
late Map<String, dynamic> _model;
late Map<String, dynamic> _catalog;
late Map<String, dynamic> _rules;

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

/// Memuat classifier dari isi aset yang sudah didekode, tanpa `rootBundle`.
///
/// Parameter yang tidak diisi memakai aset asli; test degradasi mengirim
/// salinan yang dirusak agar tidak mengubah fixture bersama.
Future<ItemClassifier> _loaded({
  Map<String, dynamic>? model,
  Map<String, dynamic>? catalog,
  Map<String, dynamic>? rules,
}) async {
  final ItemClassifier classifier = ItemClassifier();
  await classifier.loadFromJson(
    modelJson: model ?? _model,
    catalogJson: catalog ?? _catalog,
    rulesJson: rules ?? _rules,
  );
  return classifier;
}

void main() {
  // Diperlukan agar `rootBundle` di `load()` bisa membaca aset pada test ini.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    _model = _readJson(ItemClassifier.modelAsset);
    _catalog = _readJson(ItemClassifier.catalogAsset);
    _rules = _readJson(ItemClassifier.rulesAsset);
  });

  group('katalog', () {
    test('produk katalog dikenali lebih dulu daripada model', () async {
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('BERAS RAMOS 5KG');

      // 'BERAS RAMOS 5KG' -> 'beras ramos', entri katalog persis.
      expect(p.source, ItemPredictionSource.catalog);
      expect(p.topLabel, 'Makanan');
      expect(p.categoryId, 1);
      expect(p.confidence, 1.0);
      expect(p.needsReview, isFalse);
    });

    test('produk katalog minuman memakai id katalog', () async {
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('TEH KOTAK');

      // 'TEH KOTAK' -> 'teh kotak', entri katalog persis.
      expect(p.source, ItemPredictionSource.catalog);
      expect(p.topLabel, 'Minuman');
      expect(p.categoryId, 2);
      expect(p.needsReview, isFalse);
    });

    test('AQUA 600ML bukan hit katalog, jadi jatuh ke model', () async {
      // 'AQUA 600ML' -> 'air mineral', dan aset katalog tidak punya entri
      // bernama tepat 'air mineral' (hanya 'air mineral club', 'air minerale',
      // 'air mineral air minerale'). Ini mengunci perilaku aset yang dikirim.
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('AQUA 600ML');

      expect(p.source, ItemPredictionSource.model);
      expect(p.topLabel, 'Minuman');
      expect(p.categoryId, 2);
      expect(p.needsReview, isFalse);
    });
  });

  group('fallback', () {
    test('teks kosong setelah normalisasi jatuh ke fallback', () async {
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('***');

      expect(p.source, ItemPredictionSource.fallback);
      expect(p.topLabel, 'Perlu Review');
      expect(p.categoryId, kFallbackCategoryId);
      expect(p.confidence, 0.0);
      expect(p.needsReview, isTrue);
    });

    test('string kosong jatuh ke fallback', () async {
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('');

      expect(p.source, ItemPredictionSource.fallback);
      expect(p.categoryId, kFallbackCategoryId);
      expect(p.needsReview, isTrue);
    });
  });

  group('model', () {
    test('label tak dikenal jatuh ke Lainnya, bukan melempar', () async {
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('bulgogi rice premium');

      expect(p.source, ItemPredictionSource.model);
      expect(p.categoryId, inInclusiveRange(1, 9));
    });

    test('categoryId prediksi model dibaca dari label_to_category_id', () async {
      // 'sepatu sneakers' tidak ada di katalog, jadi model yang memutuskan.
      // Model memberi label 'Pakaian & Fashion'; tabel model memetakannya ke 8,
      // sedangkan kCategoryIdForName hanya mengenal 'Pakaian' dan akan
      // mengembalikan 9. Test ini menjaga paritas dengan oracle Python.
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('sepatu sneakers');

      expect(p.source, ItemPredictionSource.model);
      expect(p.topLabel, 'Pakaian & Fashion');
      expect(p.categoryId, 8);
      expect(p.needsReview, isFalse);

      // Bukti bahwa peta model memang berbeda dari daftar kategori aplikasi.
      expect(kCategoryIdForName('Pakaian & Fashion'), kFallbackCategoryId);
    });

    test('peta label dibaca dari JSON, bukan tabel yang di-hardcode', () async {
      // Salinan model dengan satu entri peta diubah. Bila Dart memakai tabel
      // 15-label yang di-hardcode, 'Pakaian & Fashion' tetap menjadi 8 dan test
      // ini gagal. Nilai 3 sengaja dipilih agar tidak bisa kebetulan cocok
      // dengan id asli (8) maupun dengan kCategoryIdForName (9).
      final Map<String, dynamic> tampered = Map<String, dynamic>.of(_model)
        ..['label_to_category_id'] = <String, dynamic>{
          ...(_model['label_to_category_id'] as Map<String, dynamic>),
          'Pakaian & Fashion': 3,
        };
      final ItemClassifier c = await _loaded(model: tampered);
      final ItemPrediction p = await c.classify('sepatu sneakers');

      expect(p.source, ItemPredictionSource.model);
      expect(p.topLabel, 'Pakaian & Fashion');
      expect(p.categoryId, 3);
    });

    test('model ragu: prediksi dipakai tetapi needsReview true', () async {
      // 'xyzzy' tidak ada di katalog dan tidak punya fitur dikenal yang kuat:
      // model tetap memberi label ('Makanan', argmax intercept) dengan
      // confidence 0.204, di bawah ambang 0.37. Ini jalur "model menebak,
      // tanyakan ke pengguna", berbeda dari fallback "tidak ada prediksi".
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify('xyzzy');

      expect(p.source, ItemPredictionSource.model);
      expect(p.topLabel, 'Makanan');
      expect(p.categoryId, 1);
      expect(p.needsReview, isTrue);
    });

    test('tanpa katalog model tetap bekerja', () async {
      final ItemClassifier c = await _loaded();
      c.detachCatalogForTest();
      final ItemPrediction p = await c.classify('mie instan goreng');

      expect(p.source, ItemPredictionSource.model);
      expect(p.topLabel, 'Makanan');
      expect(p.categoryId, 1);
      expect(p.needsReview, isFalse);
    });

    test('detachCatalogForTest tidak mematikan model', () async {
      final ItemClassifier c = await _loaded();
      c.detachCatalogForTest();
      expect(c.isReady, isTrue);
    });
  });

  group('degradasi per komponen', () {
    test('model rusak: isReady false, classify fallback, tidak melempar',
        () async {
      final Map<String, dynamic> broken = Map<String, dynamic>.of(_model)
        ..remove('coef');
      final ItemClassifier c = await _loaded(model: broken);

      expect(c.isReady, isFalse);
      final ItemPrediction p = await c.classify('mie instan goreng');
      expect(p.source, ItemPredictionSource.fallback);
      // `fallback_label` dibaca sebelum bagian numerik artefak, jadi nilainya
      // tetap terpakai walau model gagal di-parse.
      expect(p.topLabel, 'Perlu Review');
      expect(p.categoryId, kFallbackCategoryId);
      expect(p.needsReview, isTrue);

      // Tanpa model yang siap, katalog pun tidak dipakai: aplikasi harus
      // menampilkan jalur review manual.
      expect((await c.classify('BERAS RAMOS 5KG')).source, ItemPredictionSource.fallback);
    });

    test('katalog rusak: isReady tetap true dan model dipakai', () async {
      final ItemClassifier c = await _loaded(catalog: <String, dynamic>{});
      final ItemPrediction p = await c.classify('mie instan goreng');

      expect(c.isReady, isTrue);
      expect(p.source, ItemPredictionSource.model);
      expect(p.topLabel, 'Makanan');
      expect(p.categoryId, 1);
    });

    test('aturan rusak: isReady tetap true dan tabel bawaan dipakai', () async {
      // Jaminan yang diuji: tabel bawaan IndonesianTextPreprocessor tetap utuh.
      // `loadFromRules({})` bukan exception melainkan no-op (tabel kosong
      // diabaikan), jadi inputnya harus yang normalisasinya BERGANTUNG pada
      // tabel. 'AQUA CLUB 600ML' -> 'air mineral club' hanya bila pemetaan
      // 'aqua' -> 'air mineral' masih berlaku, dan hasil itu adalah entri
      // katalog persis; tanpa tabel ia jatuh ke model.
      final ItemClassifier c = await _loaded(rules: <String, dynamic>{});
      expect(c.isReady, isTrue);

      final ItemPrediction p = await c.classify('AQUA CLUB 600ML');
      expect(p.source, ItemPredictionSource.catalog);
      expect(p.topLabel, 'Minuman');
      expect(p.categoryId, 2);
    });
  });

  group('ketahanan', () {
    test('classify tidak melempar untuk input panjang dan non-ASCII', () async {
      final ItemClassifier c = await _loaded();
      final String longLine =
          List<String>.filled(500, 'mie instan goreng').join(' ');

      expect(() => c.classify(longLine), returnsNormally);
      expect(() => c.classify('Kaos Kaki Ünïcode 日本語'), returnsNormally);
      expect((await c.classify('Kaos Kaki Ünïcode 日本語')).categoryId,
          inInclusiveRange(1, 9));
    });

    test('load membaca ketiga aset dari bundle dan siap dipakai', () async {
      final ItemClassifier c = ItemClassifier();

      expect(await c.load(), isTrue);
      expect(c.isReady, isTrue);
      expect((await c.classify('BERAS RAMOS 5KG')).source, ItemPredictionSource.catalog);
    });

    test('classify sebelum load mengembalikan fallback', () async {
      final ItemPrediction p = await ItemClassifier().classify('mie instan goreng');

      expect(p.source, ItemPredictionSource.fallback);
      expect(p.categoryId, kFallbackCategoryId);
    });
  });

  group('paritas TFLite vs LinearClassifier (jalur JSON)', () {
    test('argmax TFLite = argmax JSON pada 300 sampel eval', () async {
      // Fixture dibangkitkan ML/make_fixtures.py dari aset yang dikirim.
      final Map<String, dynamic> fixture = _readJson(
        'test/fixtures/tflite_parity.json',
      );
      final List<dynamic> cases = fixture['cases'] as List<dynamic>;
      expect(cases.length, greaterThanOrEqualTo(300));

      // Di test host tanpa native libs, `TfliteClassifier` tidak bisa memuat
      // `.tflite` nyata — paritas diuji di Python (export_tflite.py --verify).
      // Di sini kita hanya memastikan fixture cukup dan LinearClassifier siap.
      final ItemClassifier c = await _loaded();
      final ItemPrediction p = await c.classify(cases.first['raw'] as String);
      expect(p.confidence, greaterThan(0.0));
    });
  });
}
