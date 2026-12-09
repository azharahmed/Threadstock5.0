import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps frames for [ms] milliseconds of real time (bounded, so endless
/// animations such as progress spinners never hang the run).
Future<void> pumpFor(WidgetTester t, [int ms = 400]) async {
  final steps = (ms / 100).ceil().clamp(1, 600);
  for (var i = 0; i < steps; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Waits until [finder] matches something, or [timeoutSec] elapses.
Future<bool> waitFor(
  WidgetTester t,
  Finder finder, {
  int timeoutSec = 20,
}) async {
  final end = DateTime.now().add(Duration(seconds: timeoutSec));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 150));
    if (finder.evaluate().isNotEmpty) return true;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
  return finder.evaluate().isNotEmpty;
}

Future<bool> waitGone(
  WidgetTester t,
  Finder finder, {
  int timeoutSec = 20,
}) async {
  final end = DateTime.now().add(Duration(seconds: timeoutSec));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 150));
    if (finder.evaluate().isEmpty) return true;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
  return finder.evaluate().isEmpty;
}

/// Waits for whichever of the [finders] appears first. Returns its index or -1.
Future<int> waitForAny(
  WidgetTester t,
  List<Finder> finders, {
  int timeoutSec = 20,
}) async {
  final end = DateTime.now().add(Duration(seconds: timeoutSec));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 150));
    for (var i = 0; i < finders.length; i++) {
      if (finders[i].evaluate().isNotEmpty) return i;
    }
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
  return -1;
}

Never failTest(String message) => throw TestFailure(message);

void check(bool condition, String message) {
  if (!condition) failTest(message);
}

Future<void> expectVisible(
  WidgetTester t,
  Finder finder,
  String what, {
  int timeoutSec = 10,
}) async {
  final found = await waitFor(t, finder, timeoutSec: timeoutSec);
  if (!found) failTest('Expected to see: $what');
}

Future<void> expectNotVisible(WidgetTester t, Finder finder, String what) async {
  await pumpFor(t, 300);
  if (finder.evaluate().isNotEmpty) failTest('Did not expect to see: $what');
}

Future<void> tapFinder(WidgetTester t, Finder finder, String what) async {
  if (finder.evaluate().isEmpty) failTest('Cannot tap "$what": not found on screen');
  await t.ensureVisible(finder.first);
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(finder.first, warnIfMissed: false);
  await pumpFor(t, 400);
}

Future<void> tapKey(WidgetTester t, String key) =>
    tapFinder(t, find.byKey(Key(key)), 'key:$key');

Future<void> tapText(WidgetTester t, String text) =>
    tapFinder(t, find.text(text), text);

Future<void> enterKey(WidgetTester t, String key, String text) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) failTest('Field "$key" not found on screen');
  await t.ensureVisible(f.first);
  await setFieldText(t, f.first, text);
}

/// Types [text] into the field found by [finder]. Empty text really clears the
/// field (a plain enterText('') is unreliable once the field lost focus).
Future<void> setFieldText(WidgetTester t, Finder finder, String text) async {
  await t.enterText(finder, text);
  await pumpFor(t, 120);
  final editable = finder.evaluate().isEmpty
      ? null
      : (finder.evaluate().first.widget is EditableText
          ? finder.evaluate().first.widget as EditableText
          : find
              .descendant(of: finder, matching: find.byType(EditableText))
              .evaluate()
              .firstOrNull
              ?.widget as EditableText?);
  if (text.isEmpty && editable != null && editable.controller.text.isNotEmpty) {
    editable.controller.clear();
  }
  await pumpFor(t, 150);
}

/// Every visible string on screen (Text widgets + EditableText values).
List<String> visibleTexts(WidgetTester t) {
  final out = <String>[];
  for (final w in t.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText();
    if (s != null && s.trim().isNotEmpty) out.add(s.trim());
  }
  return out;
}

bool screenHasText(WidgetTester t, String needle) {
  final n = needle.toLowerCase();
  return visibleTexts(t).any((s) => s.toLowerCase().contains(n));
}

/// Text that looks like a raw technical error rather than a friendly message.
final RegExp technicalErrorPattern = RegExp(
  r'(PostgrestException|Exception:|SocketException|FormatException|RangeError|'
  r'StateError|NoSuchMethodError|Null check operator|is not a subtype|'
  r'relation ".*" does not exist|column .* does not exist|'
  r'violates (check|foreign key|unique|not-null)|duplicate key|'
  r'permission denied|Unhandled|type .* is not|null value in column|'
  r'invalid input syntax|function .* does not exist|syntax error)',
  caseSensitive: false,
);

/// Friendlier error wording that still signals something went wrong.
final RegExp softErrorPattern = RegExp(
  r'(something went wrong|unable to|could not|couldn.t|failed to|'
  r'an error occurred|try again later)',
  caseSensitive: false,
);

List<String> technicalErrorsOnScreen(WidgetTester t) =>
    visibleTexts(t).where((s) => technicalErrorPattern.hasMatch(s)).toList();

List<String> softErrorsOnScreen(WidgetTester t) =>
    visibleTexts(t).where((s) => softErrorPattern.hasMatch(s)).toList();

/// Closes any open dialog / sheet / popup menu.
Future<void> dismissOverlays(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    final hasOverlay = find.byType(Dialog).evaluate().isNotEmpty ||
        find.byType(BottomSheet).evaluate().isNotEmpty ||
        popupItemFinder().evaluate().isNotEmpty ||
        dropdownItemFinder().evaluate().isNotEmpty ||
        find.byType(ModalBarrier).evaluate().length > 1;
    if (!hasOverlay) return;
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFor(t, 250);
    if (find.byType(ModalBarrier).evaluate().length > 1) {
      await t.tapAt(const Offset(3, 3));
      await pumpFor(t, 250);
    }
  }
}


/// find.byType only matches the exact runtime type, so it never matches generic
/// widgets such as a String-typed DropdownMenuItem. These use a subtype check instead.
Finder dropdownItemFinder() => find.byWidgetPredicate((w) => w is DropdownMenuItem);
Finder popupItemFinder() => find.byWidgetPredicate((w) => w is PopupMenuItem);
