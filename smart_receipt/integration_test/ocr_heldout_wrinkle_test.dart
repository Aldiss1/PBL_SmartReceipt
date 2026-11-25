// Held-out set D, degraded to look like a crumpled receipt.
//
//   dart run tool/make_wrinkle_fixtures.dart \
//     test_assets/struk/heldout_d test_assets/struk/heldout_wrinkle 0.85 14
//   cp test_assets/struk/heldout_d/ground_truth.json \
//     test_assets/struk/heldout_wrinkle/
//   bash tool/ocr_assets.sh run heldout_wrinkle
//
// The images are generated, not committed: the degradation is deterministic
// per file name, so the numbers stay comparable between runs.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'ocr_harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('creased receipts through ML Kit (synthetic wrinkle set)',
      (WidgetTester tester) async {
    await runReceiptSet(
      tester,
      label: 'WRINKLE SET (held-out D, degraded)',
      setName: 'heldout_wrinkle',
    );
  });
}
