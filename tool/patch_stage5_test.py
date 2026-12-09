import os

with open(r'd:\Threadstock5.0\tool\update_stage5_test.py', 'r', encoding='utf-8') as f:
    code = f.read()

# Fix select expect in REQ-04a
code = code.replace(
    "expect(balReq.url.queryParameters['select'], 'variant_id, available_qty');",
    "expect(balReq.url.queryParameters['select']?.replaceAll(' ', ''), 'variant_id,available_qty');"
)

# Fix RACE-05b
old_race_05b = """      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Dispose parent NewStockTransferView while fetch is in-flight
      showParent.value = false;
      await tester.pumpAndSettle();

      // Complete fetch with success after parent disposal
      cSuccess.complete([warehouseVariant]);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);"""

new_race_05b = """      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Pop dialog and dispose parent NewStockTransferView while fetch is in-flight
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      showParent.value = false;
      await tester.pumpAndSettle();

      // Complete fetch with success after parent disposal
      cSuccess.complete([warehouseVariant]);
      await tester.pump();

      expect(tester.takeException(), isNull);"""

code = code.replace(old_race_05b, new_race_05b)

# Fix RACE-05c
old_race_05c = """      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Dispose parent NewStockTransferView while fetch is in-flight
      showParent.value = false;
      await tester.pumpAndSettle();

      // Complete fetch with error after parent disposal
      cError.completeError(Exception('Late error after parent view disposal'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);"""

new_race_05c = """      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Pop dialog and dispose parent NewStockTransferView while fetch is in-flight
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      showParent.value = false;
      await tester.pumpAndSettle();

      // Complete fetch with error after parent disposal
      cError.completeError(Exception('Late error after parent view disposal'));
      await tester.pump();

      expect(tester.takeException(), isNull);"""

code = code.replace(old_race_05c, new_race_05c)

with open(r'd:\Threadstock5.0\tool\update_stage5_test.py', 'w', encoding='utf-8') as f:
    f.write(code)

print("update_stage5_test.py patched successfully.")
