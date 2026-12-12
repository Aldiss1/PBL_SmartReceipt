// Held-out set E: a fresh draw, added after the OCR pipeline was rebuilt.
//
//   bash tool/ocr_assets.sh run heldout_e
//
// Sets A, B and C were each used to find and fix parser defects, so a new
// honest figure was needed for the rebuilt pipeline. This is a fifth draw from
// the CORD v2 validation receipts that the earlier sets did not consume
// (seed 2028 in `ML/draw_heldout_set.py`), measured once with no tuning
// afterwards.
//
// Same two caveats apply: CORD receipts are restaurant receipts while the
// parser targets Indonesian minimarkets, and item names are dataset
// annotations kept verbatim (including annotation artefacts).
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'ocr_harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ten unseen receipts through ML Kit (held-out set E)',
      (WidgetTester tester) async {
    await runReceiptSet(
      tester,
      label: 'HELD-OUT SET E (10, unseen)',
      setName: 'heldout_e',
    );
  });
}
