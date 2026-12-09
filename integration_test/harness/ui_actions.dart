import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'explorer.dart';
import 'helpers.dart';
import 'recorder.dart';

/// Texts inside currently visible snack bars.
List<String> snackTexts(WidgetTester t) => [
  for (final w in t.widgetList<Text>(find.descendant(of: find.byType(SnackBar), matching: find.byType(Text))))
    (w.data ?? w.textSpan?.toPlainText() ?? '').trim(),
].where((x) => x.isNotEmpty).toList();

bool snackHas(WidgetTester t, String needle) =>
    snackTexts(t).any((x) => x.toLowerCase().contains(needle.toLowerCase()));

/// Taps the first widget showing [text] (exact match, then "contains").
/// Returns false when nothing is found.
Future<bool> tapLabel(WidgetTester t, String text, {bool last = false}) async {
  var f = find.text(text);
  if (f.evaluate().isEmpty) f = find.textContaining(text);
  if (f.evaluate().isEmpty) return false;
  final target = last ? f.last : f.first;
  try {
    await t.ensureVisible(target);
  } catch (_) {}
  await pumpFor(t, 100);
  // Prefer the whole button around the text (same way a real click lands).
  final button = find.ancestor(of: target, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
  final inkwell = find.ancestor(of: target, matching: find.byType(InkWell));
  Finder click = target;
  if (button.evaluate().isNotEmpty) {
    click = button.first;
  } else if (inkwell.evaluate().isNotEmpty) {
    click = inkwell.first;
  }
  final box = click.evaluate().first.renderObject as RenderBox;
  await t.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
  await pumpFor(t, 900);
  return true;
}

Future<void> mustTap(WidgetTester t, String text, {bool last = false}) async {
  if (!await tapLabel(t, text, last: last)) failTest('Cannot find "$text" on screen');
}

/// Types into the text field whose hint / label matches [label] (equal, else contains).
Future<void> fillField(WidgetTester t, String label, String value) async {
  final fields = collectFields(t);
  FieldItem? hit;
  for (final f in fields) {
    if (f.label == label) hit = f;
  }
  hit ??= fields.where((f) => f.label.contains(label)).firstOrNull;
  if (hit == null) {
    failTest('Field "$label" not found (fields on screen: ${fields.map((f) => f.label).take(8).join(' | ')})');
  }
  final target = hit;
  final finder = find.byElementPredicate((e) => identical(e, target.element));
  try {
    await t.ensureVisible(finder);
  } catch (_) {}
  await setFieldText(t, finder, value);
}

bool hasField(WidgetTester t, String label) =>
    collectFields(t).any((f) => f.label == label || f.label.contains(label));

/// Opens the dropdown that currently shows [current] and picks [option].
Future<void> chooseOption(WidgetTester t, String current, String option) async {
  final dd = find.descendant(
    of: find.byWidgetPredicate((w) => w is DropdownButton),
    matching: find.text(current),
  );
  if (dd.evaluate().isEmpty) failTest('No dropdown currently showing "$current"');
  await t.tap(dd.first, warnIfMissed: false);
  await pumpFor(t, 700);
  final item = find.text(option);
  if (item.evaluate().isEmpty) failTest('Option "$option" is not in the dropdown list');
  await t.tap(item.last, warnIfMissed: false);
  await pumpFor(t, 500);
}

/// The first on-screen [Text] containing [anchorText], ignoring text typed into fields (e.g. a search box).
Element? _anchorElement(String anchorText) {
  for (final e in find.textContaining(anchorText).evaluate()) {
    if (e.widget is EditableText) continue;
    if (find.ancestor(of: find.byElementPredicate((x) => identical(x, e)), matching: find.byType(EditableText)).evaluate().isNotEmpty) {
      continue;
    }
    return e;
  }
  return null;
}

/// Opens the three-dot / popup menu that sits on the same row as [anchorText]
/// (or the first one on screen when no anchor is given) and taps [item].
Future<bool> popupAction(WidgetTester t, String item, {String? anchorText}) async {
  final menus = find.byWidgetPredicate((w) => w is PopupMenuButton).evaluate().toList();
  if (menus.isEmpty) return false;
  Element chosen = menus.first;
  if (anchorText != null) {
    final anchorEl = _anchorElement(anchorText);
    if (anchorEl == null) return false;
    final a = anchorEl.renderObject as RenderBox;
    final ay = a.localToGlobal(a.size.center(Offset.zero)).dy;
    double best = double.infinity;
    for (final m in menus) {
      final b = m.renderObject as RenderBox;
      final c = b.localToGlobal(b.size.center(Offset.zero));
      final d = (c.dy - ay).abs();
      if (d < best) {
        best = d;
        chosen = m;
      }
    }
  }
  final box = chosen.renderObject as RenderBox;
  final where = menus.map((m) {
    final b = m.renderObject as RenderBox;
    final c = b.localToGlobal(b.size.center(Offset.zero));
    return '(${c.dx.round()},${c.dy.round()})';
  }).join(' ');
  if (anchorText != null) {
    final a = _anchorElement(anchorText)!.renderObject as RenderBox;
    final ac = a.localToGlobal(a.size.center(Offset.zero));
    Recorder.instance.step('Anchor text "$anchorText" is at (${ac.dx.round()},${ac.dy.round()}); popup buttons at $where');
  }
  Recorder.instance.step('Found ${menus.length} popup menu button(s); opening the one at '
      '(${box.localToGlobal(box.size.center(Offset.zero)).dx.round()}, ${box.localToGlobal(box.size.center(Offset.zero)).dy.round()})');
  await t.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
  await pumpFor(t, 900);
  if (await tapLabel(t, item, last: true)) return true;

  // Fallback: a "..." / "more" icon on the same row, in case the menu is not a PopupMenuButton.
  Recorder.instance.step('"$item" not shown after the first try; looking for a more / dots icon on the row');
  await dismissOverlays(t);
  final icons = <Finder>[
    find.byIcon(Icons.more_horiz),
    find.byIcon(Icons.more_horiz_rounded),
    find.byIcon(Icons.more_vert),
    find.byIcon(Icons.more_vert_rounded),
  ].where((f) => f.evaluate().isNotEmpty).toList();
  if (icons.isEmpty) return false;
  double ay = 0;
  if (anchorText != null) {
    final anchorEl = _anchorElement(anchorText);
    if (anchorEl == null) return false;
    final a = anchorEl.renderObject as RenderBox;
    ay = a.localToGlobal(a.size.center(Offset.zero)).dy;
  }
  Element? best;
  double bestD = double.infinity;
  for (final f in icons) {
    for (final e in f.evaluate()) {
      final b = e.renderObject as RenderBox;
      final d = (b.localToGlobal(b.size.center(Offset.zero)).dy - ay).abs();
      if (d < bestD) {
        bestD = d;
        best = e;
      }
    }
  }
  if (best == null) return false;
  final bb = best.renderObject as RenderBox;
  await t.tapAt(bb.localToGlobal(bb.size.center(Offset.zero)));
  await pumpFor(t, 900);
  return tapLabel(t, item, last: true);
}

/// Everything visible, as a set (to see whether a tap changed the screen).
Set<String> textSet(WidgetTester t) => visibleTexts(t).toSet();
