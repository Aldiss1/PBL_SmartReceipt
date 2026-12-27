import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:smart_receipt/main.dart' as app;
import 'package:smart_receipt/navigation/app_nav.dart';
import 'package:smart_receipt/theme/currency_controller.dart';

/// Smoke test untuk tile `_LinkTile` yang bisa diketuk (pemilih mata uang),
/// dijalankan di emulator Android sungguhan.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('pemilih mata uang terbuka dari tile dan mengubah kode',
      (WidgetTester tester) async {
    app.main();
    await tester.pumpAndSettle(const Duration(seconds: 3));

    final context = tester.state(find.byType(Navigator)).context;
    navigateTab(context, 4); // tab Pengaturan
    await tester.pumpAndSettle(const Duration(seconds: 2));

    final currencyTile = find.text('Mata Uang');
    expect(currencyTile, findsOneWidget);

    // Tap tile: bottom sheet pemilih mata uang harus terbuka.
    await tester.tap(currencyTile);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Pilih Mata Uang'), findsOneWidget);

    // Pilih mata uang yang berbeda dari yang sekarang.
    final String before = currencyController.code;
    final CurrencyOption target = currencyController.options
        .firstWhere((CurrencyOption o) => o.code != before);
    await tester.tap(find.text(target.label));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(currencyController.code, target.code);
  });
}
