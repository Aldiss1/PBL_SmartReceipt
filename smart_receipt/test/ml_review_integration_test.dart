import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:smart_receipt/ml/item_classifier.dart';
import 'package:smart_receipt/ml/suggested_category.dart';
import 'package:smart_receipt/models/categories.dart';
import 'package:smart_receipt/models/receipt_model.dart' as db;
import 'package:smart_receipt/screens/review_transaction.dart';
import 'package:smart_receipt/widgets/app_widgets.dart';

/// Memuat classifier dari aset yang dikirim, sama seperti aplikasi saat startup.
Future<ItemClassifier> _classifier() async {
  final ItemClassifier c = ItemClassifier();
  await c.loadFromJson(
    modelJson: jsonDecode(File('assets/model_kategori_linear.json').readAsStringSync())
        as Map<String, dynamic>,
    catalogJson: jsonDecode(File('assets/katalog_produk.json').readAsStringSync())
        as Map<String, dynamic>,
    rulesJson: jsonDecode(File('assets/text_normalization_id.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return c;
}

/// Receipt tanpa item, sehingga satu-satunya chip kategori di layar adalah
/// chip di dalam sheet item — pencarian teks tidak ambigu.
db.Receipt _emptyReceipt() {
  final DateTime stamp = DateTime(2026, 9, 13, 19, 14);
  return db.Receipt(
    storeName: 'Indomaret',
    transactionDate: stamp,
    totalAmount: 0,
    taxAmount: 0,
    subtotal: 0,
    paymentMethod: 'Tunai',
    status: 'saved',
    createdAt: stamp,
    transactions: const <db.Transaction>[],
  );
}

/// Menampilkan layar edit transaksi dengan [receipt].
///
/// [classifier] null berarti provider tidak dipasang sama sekali, meniru route
/// atau test yang tidak membawa classifier.
Future<void> _pumpReview(
  WidgetTester tester,
  ItemClassifier? classifier,
  db.Receipt receipt,
) async {
  final Widget screen = ReviewTransactionScreen(
    receipt: receipt,
    categoryName: kCategoryNameForId,
  );

  await tester.pumpWidget(
    classifier == null
        ? MaterialApp(home: screen)
        : Provider<ItemClassifier>.value(
            value: classifier,
            child: MaterialApp(home: screen),
          ),
  );
  await tester.pumpAndSettle();
}

/// Menampilkan layar edit transaksi lalu membuka sheet "Tambah Item".
Future<void> _openItemSheet(
  WidgetTester tester,
  ItemClassifier? classifier,
) async {
  await _pumpReview(tester, classifier, _emptyReceipt());
  await tester.tap(find.widgetWithText(SecondaryButton, 'Tambah Item'));
  await tester.pumpAndSettle();
}

/// Receipt dengan satu item, untuk menguji mode edit.
db.Receipt _receiptWithItem() {
  final DateTime stamp = DateTime(2026, 9, 13, 19, 14);
  return db.Receipt(
    storeName: 'Indomaret',
    transactionDate: stamp,
    totalAmount: 3500,
    taxAmount: 0,
    subtotal: 3500,
    paymentMethod: 'Tunai',
    status: 'saved',
    createdAt: stamp,
    transactions: <db.Transaction>[
      db.Transaction(
        receiptId: 0,
        categoryId: 2,
        itemName: 'Teh Kotak',
        quantity: 1,
        unitPrice: 3500,
        totalPrice: 3500,
        discount: 0,
        createdAt: stamp,
      ),
    ],
  );
}

/// Mengetik ke field nama item lalu menunggu debounce 250 ms selesai.
Future<void> _typeName(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('suggestCategory', () {
    test('nama item yang yakin menyarankan kategori', () async {
      final ItemClassifier c = await _classifier();
      final SuggestedCategory? s = suggestCategory(c, 'mie instan goreng');

      expect(s, isNotNull);
      expect(s!.label, 'Makanan');
      expect(s.categoryId, 1);
      expect(s.showCheckHint, isFalse);
    });

    test('teks kosong tidak menyarankan apa pun', () async {
      final ItemClassifier c = await _classifier();
      expect(suggestCategory(c, '***'), isNull);
      expect(suggestCategory(c, ''), isNull);
      expect(suggestCategory(c, '   '), isNull);
    });

    test('prediksi ragu menyarankan kategori tetapi meminta dicek', () async {
      final ItemClassifier c = await _classifier();
      final SuggestedCategory? s = suggestCategory(c, 'xyzzy');

      expect(s, isNotNull);
      expect(s!.label, 'Makanan');
      expect(s.categoryId, 1);
      expect(s.showCheckHint, isTrue);
    });

    test('classifier yang belum siap tidak menyarankan apa pun', () {
      expect(suggestCategory(ItemClassifier(), 'mie instan goreng'), isNull);
    });
  });

  group('sheet item', () {
    testWidgets('mengetik nama item mengisi chip kategori', (
      WidgetTester tester,
    ) async {
      final ItemClassifier c = await _classifier();
      await _openItemSheet(tester, c);

      expect(find.widgetWithText(CategoryChip, 'Lainnya'), findsOneWidget);

      await _typeName(tester, 'mie instan goreng');

      expect(find.widgetWithText(CategoryChip, 'Makanan'), findsOneWidget);
      expect(find.widgetWithText(CategoryChip, 'Lainnya'), findsNothing);
    });

    testWidgets('pilihan manual tidak ditimpa oleh ketikan berikutnya', (
      WidgetTester tester,
    ) async {
      final ItemClassifier c = await _classifier();
      await _openItemSheet(tester, c);

      await _typeName(tester, 'mie instan goreng');
      expect(find.widgetWithText(CategoryChip, 'Makanan'), findsOneWidget);

      // Pengguna memilih kategori lain secara manual.
      await tester.tap(find.text('Ubah'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elektronik'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(CategoryChip, 'Elektronik'), findsOneWidget);

      // Ketikan berikutnya tidak boleh mengembalikan chip ke Makanan.
      await _typeName(tester, 'mie instan goreng lagi');
      expect(find.widgetWithText(CategoryChip, 'Elektronik'), findsOneWidget);
      expect(find.widgetWithText(CategoryChip, 'Makanan'), findsNothing);
    });

    testWidgets('prediksi ragu menampilkan petunjuk cek kategori', (
      WidgetTester tester,
    ) async {
      final ItemClassifier c = await _classifier();
      await _openItemSheet(tester, c);

      await _typeName(tester, 'xyzzy');

      expect(find.text('Kategori perlu dicek'), findsOneWidget);
      // Kategori tidak dipilih otomatis saat prediksi masih ragu.
      expect(find.widgetWithText(CategoryChip, 'Lainnya'), findsOneWidget);
    });

    testWidgets('tanpa provider classifier sheet tetap bekerja', (
      WidgetTester tester,
    ) async {
      await _openItemSheet(tester, null);

      await _typeName(tester, 'mie instan goreng');

      expect(find.widgetWithText(CategoryChip, 'Lainnya'), findsOneWidget);
      expect(find.text('Kategori perlu dicek'), findsNothing);
    });

    testWidgets('mode edit tidak mengubah kategori item lama', (
      WidgetTester tester,
    ) async {
      final ItemClassifier c = await _classifier();
      await _pumpReview(tester, c, _receiptWithItem());

      // Membuka item yang sudah ada lewat kartunya.
      await tester.tap(find.text('Teh Kotak'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(CategoryChip, 'Minuman'), findsWidgets);

      await _typeName(tester, 'mie instan goreng');

      // Kategori tersimpan tidak boleh berubah hanya karena nama diketik ulang.
      expect(find.widgetWithText(CategoryChip, 'Makanan'), findsNothing);
      expect(find.widgetWithText(CategoryChip, 'Minuman'), findsWidgets);
    });
  });
}
