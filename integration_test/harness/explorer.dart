import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'recorder.dart';

/// Buttons whose label matches this are never pressed: they end the session or
/// open native OS dialogs (file pickers, print, share) that would freeze an
/// unattended run.
final RegExp _neverPress = RegExp(
  r'(sign\s?-?out|log\s?-?out|delete (my )?account|deactivate|'
  r'upload|browse|choose file|select file|attach|take photo|camera|'
  r'print|download|export|share|save as pdf|open in browser)',
  caseSensitive: false,
);

class UiItem {
  UiItem({
    required this.kind,
    required this.label,
    required this.element,
    required this.rect,
    required this.enabled,
  });

  final String kind;
  final String label;
  final Element element;
  final Rect rect;
  final bool enabled;

  String get id =>
      '$kind|$label|${rect.center.dx.round() ~/ 6},${rect.center.dy.round() ~/ 6}';
  String get nameOnly => '$kind|$label';
  bool get blocked => _neverPress.hasMatch(label);
}

class FieldItem {
  FieldItem({
    required this.element,
    required this.editable,
    required this.label,
    required this.rect,
  });

  final Element element;
  final EditableText editable;
  final String label;
  final Rect rect;

  String get id => 'field|$label|${rect.center.dx.round() ~/ 6},${rect.center.dy.round() ~/ 6}';
}

String _iconLabel(IconData icon) {
  final table = <IconData, String>{
    Icons.add: 'add',
    Icons.add_rounded: 'add',
    Icons.close: 'close',
    Icons.close_rounded: 'close',
    Icons.search: 'search',
    Icons.search_rounded: 'search',
    Icons.delete_outline: 'delete',
    Icons.delete_outline_rounded: 'delete',
    Icons.edit_outlined: 'edit',
    Icons.edit_rounded: 'edit',
    Icons.more_horiz: 'more',
    Icons.more_horiz_rounded: 'more',
    Icons.more_vert: 'more',
    Icons.more_vert_rounded: 'more',
    Icons.filter_list_rounded: 'filter',
    Icons.tune_rounded: 'filters',
    Icons.refresh: 'refresh',
    Icons.refresh_rounded: 'refresh',
    Icons.arrow_back: 'back',
    Icons.arrow_back_rounded: 'back',
    Icons.arrow_forward_rounded: 'forward',
    Icons.notifications_none_rounded: 'notifications',
    Icons.notifications_outlined: 'notifications',
    Icons.visibility_outlined: 'show',
    Icons.visibility_off_outlined: 'hide',
    Icons.settings_outlined: 'settings',
    Icons.keyboard_arrow_down_rounded: 'expand',
    Icons.expand_more: 'expand',
    Icons.chevron_right_rounded: 'next',
    Icons.chevron_left_rounded: 'previous',
    Icons.map_outlined: 'map',
    Icons.copy_rounded: 'copy',
    Icons.content_copy: 'copy',
    Icons.info_outline: 'info',
    Icons.help_outline: 'help',
  };
  return table[icon] ?? 'icon U+${icon.codePoint.toRadixString(16)}';
}

String describe(Element root, {String? tooltip}) {
  final texts = <String>[];
  IconData? icon;
  String? tip = tooltip;
  void visit(Element el) {
    final w = el.widget;
    if (w is Text) {
      final s = w.data ?? w.textSpan?.toPlainText();
      if (s != null && s.trim().isNotEmpty) texts.add(s.trim().replaceAll('\n', ' '));
    } else if (w is Icon) {
      icon ??= w.icon;
    } else if (w is Tooltip) {
      tip ??= w.message;
    }
    el.visitChildren(visit);
  }

  visit(root);
  String label;
  if (texts.isNotEmpty) {
    label = texts.take(3).join(' / ');
  } else if (tip != null && tip!.isNotEmpty) {
    label = tip!;
  } else if (icon != null) {
    label = '[${_iconLabel(icon!)}]';
  } else {
    label = '[unlabelled]';
  }
  return label.length > 60 ? '${label.substring(0, 57)}...' : label;
}

Rect? _rectOf(Element e) {
  final ro = e.renderObject;
  if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
  try {
    return ro.localToGlobal(Offset.zero) & ro.size;
  } catch (_) {
    return null;
  }
}

/// Snapshot of what is visible; two snapshots are compared to decide whether a
/// tap did anything.
class Sig {
  Sig(this.texts, this.dialogs, this.snackbars, this.menus, this.route, this.fields);

  final Set<String> texts;
  final int dialogs;
  final int snackbars;
  final int menus;
  final String route;
  final int fields;

  static final RegExp _clock = RegExp(r'\d{1,2}:\d{2}');

  static Sig capture(WidgetTester t) {
    final texts = visibleTexts(t).where((s) => !_clock.hasMatch(s)).toSet();
    String route = '';
    final scaffolds = find.byType(Scaffold).evaluate();
    if (scaffolds.isNotEmpty) {
      route = ModalRoute.of(scaffolds.last)?.settings.name ?? '';
    }
    return Sig(
      texts,
      find.byType(Dialog).evaluate().length + find.byType(BottomSheet).evaluate().length,
      find.byType(SnackBar).evaluate().length,
      popupItemFinder().evaluate().length +
          dropdownItemFinder().evaluate().length,
      route,
      find.byType(EditableText).evaluate().length,
    );
  }

  String get fingerprint {
    final sorted = texts.toList()..sort();
    return '$route|$dialogs|${sorted.take(15).join('~')}';
  }

  double similarity(Sig o) {
    if (texts.isEmpty && o.texts.isEmpty) return 1;
    final inter = texts.intersection(o.texts).length;
    final union = texts.union(o.texts).length;
    return union == 0 ? 1 : inter / union;
  }

  bool sameAs(Sig o) =>
      route == o.route &&
      dialogs == o.dialogs &&
      snackbars == o.snackbars &&
      menus == o.menus &&
      fields == o.fields &&
      texts.length == o.texts.length &&
      texts.difference(o.texts).isEmpty;
}

List<UiItem> collectButtons(WidgetTester t) {
  final byCenter = <String, UiItem>{};
  final view = t.view;
  final window = Offset.zero & (view.physicalSize / view.devicePixelRatio);

  void add(Element e, String kind, bool enabled, {String? tooltip}) {
    final r = _rectOf(e);
    if (r == null || r.width < 8 || r.height < 8) return;
    if (!r.overlaps(window.inflate(4000))) return;
    final cKey = '${r.center.dx.round() ~/ 6},${r.center.dy.round() ~/ 6}';
    if (byCenter.containsKey(cKey)) return;
    byCenter[cKey] = UiItem(
      kind: kind,
      label: describe(e, tooltip: tooltip),
      element: e,
      rect: r,
      enabled: enabled,
    );
  }

  // Order matters: more specific widgets first so they win the de-duplication.
  for (final e in find.byType(FloatingActionButton).evaluate()) {
    add(e, 'fab', (e.widget as FloatingActionButton).onPressed != null);
  }
  for (final e in find.byType(IconButton).evaluate()) {
    final w = e.widget as IconButton;
    add(e, 'icon-button', w.onPressed != null, tooltip: w.tooltip);
  }
  for (final e in find
      .byWidgetPredicate((w) => w is ButtonStyleButton)
      .evaluate()) {
    add(e, 'button', (e.widget as ButtonStyleButton).enabled);
  }
  for (final e in find.byWidgetPredicate((w) => w is PopupMenuButton).evaluate()) {
    add(e, 'menu', true);
  }
  for (final e in find.byType(Tab).evaluate()) {
    add(e, 'tab', true);
  }
  for (final e in find.byType(Checkbox).evaluate()) {
    add(e, 'checkbox', (e.widget as Checkbox).onChanged != null);
  }
  for (final e in find.byType(Switch).evaluate()) {
    add(e, 'switch', (e.widget as Switch).onChanged != null);
  }
  for (final e in find.byWidgetPredicate((w) => w is ChoiceChip || w is FilterChip || w is ActionChip || w is InputChip).evaluate()) {
    add(e, 'chip', true);
  }
  for (final e in find.byWidgetPredicate((w) => w is DropdownButton).evaluate()) {
    add(e, 'dropdown', (e.widget as dynamic).onChanged != null);
  }
  for (final e in find.byWidgetPredicate((w) => w is ListTile && w.onTap != null).evaluate()) {
    add(e, 'tile', true);
  }
  for (final e in find.byWidgetPredicate((w) => w is InkWell && w.onTap != null).evaluate()) {
    add(e, 'tappable', true);
  }
  for (final e in find.byWidgetPredicate((w) => w is GestureDetector && w.onTap != null).evaluate()) {
    add(e, 'tappable', true);
  }

  var found = byCenter.values.toList();
  if (find.byType(Dialog).evaluate().isNotEmpty) {
    // A modal dialog is open: controls behind it cannot be used.
    found = found.where((i) => i.element.findAncestorWidgetOfExactType<Dialog>() != null).toList();
  }
  final items = found
    ..sort((a, b) {
      final dy = a.rect.top.compareTo(b.rect.top);
      return dy != 0 ? dy : a.rect.left.compareTo(b.rect.left);
    });
  return items;
}

List<FieldItem> collectFields(WidgetTester t) {
  final out = <FieldItem>[];
  final seen = <String>{};
  for (final e in find.byType(EditableText).evaluate()) {
    final r = _rectOf(e);
    if (r == null || r.width < 8 || r.height < 8) continue;
    final tf = e.findAncestorWidgetOfExactType<TextField>();
    String label = tf?.decoration?.hintText ??
        tf?.decoration?.labelText ??
        tf?.decoration?.hint?.toString() ??
        '';
    final key = tf?.key ?? e.findAncestorWidgetOfExactType<TextFormField>()?.key;
    if (label.isEmpty && key is ValueKey) label = '${key.value}';
    if (label.isEmpty) label = '[unlabelled field]';
    final f = FieldItem(
      element: e,
      editable: e.widget as EditableText,
      label: label,
      rect: r,
    );
    if (seen.add(f.id)) out.add(f);
  }
  if (find.byType(Dialog).evaluate().isNotEmpty) {
    out.retainWhere((f) => f.element.findAncestorWidgetOfExactType<Dialog>() != null);
  }
  out.sort((a, b) {
    final dy = a.rect.top.compareTo(b.rect.top);
    return dy != 0 ? dy : a.rect.left.compareTo(b.rect.left);
  });
  return out;
}

String sampleValueFor(FieldItem f) {
  final tf = f.element.findAncestorWidgetOfExactType<TextField>();
  final key = tf?.key is ValueKey ? '${(tf!.key as ValueKey).value}' : '';
  final h = '${f.label} $key'.toLowerCase();
  final kb = f.editable.keyboardType;
  final raw = f.label.trim();
  if (f.editable.obscureText) return 'QaTest#12345';
  // Hints that are themselves examples ("+91 98765 43210", "merchant@domain.com", "e.g. azhar_merchant").
  if (raw.contains('@')) return 'qa.field@example.com';
  if (RegExp(r'^\+?[\d\s()\-]{7,}$').hasMatch(raw)) return '+91 98765 43210';
  if (raw.toLowerCase().startsWith('e.g.') && raw.contains('_')) return 'qa_test_user';
  if (h.contains('email')) return 'qa.field@example.com';
  if (h.contains('phone') || h.contains('mobile') || h.contains('whatsapp')) {
    return '9876543210';
  }
  if (h.contains('pin') || h.contains('postal') || h.contains('zip')) return '560001';
  if (h.contains('gstin')) return '29ABCDE1234F1Z5';
  if (h.contains('url') || h.contains('website')) return 'https://example.com';
  if (h.contains('sku')) return 'QA-SKU-001';
  if (h.contains('barcode')) return '890123456789';
  if (h.contains('search')) return 'shirt';
  if (h.contains('quantity') || h.contains('qty') || h.contains('stock')) return '5';
  if (h.contains('price') || h.contains('cost') || h.contains('amount') || h.contains('rate')) {
    return '499';
  }
  if (h.contains('percent') || h.contains('%') || h.contains('discount')) return '10';
  if (kb == TextInputType.number ||
      kb.index == const TextInputType.numberWithOptions().index) {
    return '12';
  }
  if (h.contains('name')) return 'QA Test Name';
  if (h.contains('city')) return 'Bengaluru';
  if (h.contains('address') || h.contains('street')) return '12 Test Street';
  if (h.contains('note') || h.contains('description') || h.contains('reason')) {
    return 'Automated QA note';
  }
  return 'QA Test Value';
}

class ExploreSummary {
  int fields = 0;
  int buttons = 0;
  int passed = 0;
  int failed = 0;
  int warnings = 0;
  int skipped = 0;
}

/// Generic screen crawler: exercises every text field and every button/tappable
/// on the current screen and records one test case for each.
class Explorer {
  Explorer(this.t, {required this.module});

  final WidgetTester t;
  final String module;
  final Recorder rec = Recorder.instance;

  /// Items (by name-only id) that belong to persistent app chrome; they are
  /// tested once, not on every screen.
  final Set<String> chrome = {};

  /// Screens already crawled (so the same dialog is not crawled 20 times).
  final Set<String> visited = {};

  /// Called after a case that raised a framework error, to rebuild the app view
  /// so the next controls are tested on a healthy screen.
  Future<void> Function()? onBroken;

  static final RegExp _lastPattern = RegExp(
    r'(cancel|close|back|discard|delete|remove|save|confirm|submit|create|apply|done|finish|continue|publish|complete|add )',
    caseSensitive: false,
  );

  Future<ExploreSummary> explore({
    required String screen,
    Future<void> Function()? restore,
    bool testFields = true,
    bool testButtons = true,
    bool includeChrome = false,
    int depth = 0,
  }) async {
    final summary = ExploreSummary();
    await pumpFor(t, 500);
    if (depth == 0) await dismissOverlays(t);

    if (testFields) {
      final fields = collectFields(t);
      summary.fields = fields.length;
      var n = 0;
      for (final f in fields) {
        if (n++ >= RunSettings.maxFieldsPerScreen) break;
        await _testField(screen, f, summary);
      }
    }

    if (testButtons) {
      final items = collectButtons(t)
          .where((i) => includeChrome || !chrome.contains(i.nameOnly))
          .toList();
      // Buttons that close / submit / delete go last so a dialog stays open
      // long enough to test everything else inside it.
      final normal = items
          .where((i) => !_lastPattern.hasMatch(i.label) && i.kind != 'tab')
          .toList();
      final tabs = items.where((i) => i.kind == 'tab').toList();
      final late = items
          .where((i) => _lastPattern.hasMatch(i.label) && i.kind != 'tab')
          .toList();
      items
        ..clear()
        ..addAll([...normal, ...late, ...tabs]);
      summary.buttons = items.length;
      var n = 0;
      final done = <String>{};
      for (final planned in items) {
        if (n++ >= RunSettings.maxButtonsPerScreen) {
          rec.skip(module, '$screen/limit', '$screen: more buttons not tested',
              'Limit of ${RunSettings.maxButtonsPerScreen} buttons per screen reached', kind: 'button');
          break;
        }
        if (!done.add(planned.id)) continue;
        await _testButton(screen, planned, restore, summary, depth);
      }
    }
    return summary;
  }

  Future<void> _testField(String screen, FieldItem planned, ExploreSummary sum) async {
    final id = '$screen/field/${planned.label}';
    final title = '[$screen] Text field "${planned.label}" accepts input';
    // Re-resolve, screen may have changed.
    var current = collectFields(t).where((f) => f.id == planned.id).toList();
    if (current.isEmpty) {
      current = collectFields(t).where((f) => f.label == planned.label).toList();
    }
    if (current.isEmpty) {
      rec.skip(module, id, title, 'Field disappeared before it could be tested', kind: 'field');
      sum.skipped++;
      return;
    }
    final f = current.first;
    if (f.editable.readOnly) {
      rec.skip(module, id, title, 'Field is read-only', kind: 'field');
      sum.skipped++;
      return;
    }
    await rec.runCase(module, id, title, () async {
      if (!f.element.mounted) {
        rec.warn('Field was removed before it could be tested');
        return;
      }
      final finder = find.byElementPredicate((e) => identical(e, f.element));
      final original = f.editable.controller.text;
      await t.ensureVisible(finder);
      await pumpFor(t, 100);

      final sample = sampleValueFor(f);
      rec.step('Typing valid value "$sample"');
      await setFieldText(t, finder, sample);
      await pumpFor(t, 250);
      final typed = f.editable.controller.text;
      if (typed.isEmpty) {
        rec.fail('Field ignored the input (still empty after typing "$sample")');
      } else if (typed != sample) {
        final hasFormatter = (f.editable.inputFormatters ?? const []).isNotEmpty;
        if (hasFormatter) {
          rec.step('The field filtered the input ("$sample" became "$typed") - it has an input formatter');
        } else {
          rec.warn('Field changed the input: typed "$sample", shows "$typed" '
              '(no input formatter declared, check this field)');
        }
      }

      final long = 'X' * 260;
      rec.step('Typing a 260-character value');
      await setFieldText(t, finder, long);
      await pumpFor(t, 250);

      const special = "<b>'\";--  ₹ é 日本 😀";
      rec.step('Typing special characters / emoji / SQL-like text');
      await setFieldText(t, finder, special);
      await pumpFor(t, 250);

      rec.step('Clearing the field');
      await setFieldText(t, finder, '');
      await pumpFor(t, 200);

      final tech = technicalErrorsOnScreen(t);
      for (final e in tech) {
        rec.fail('Raw technical error visible: $e');
      }
      await setFieldText(t, finder, original);
      await pumpFor(t, 150);
    }, kind: 'field', tester: t);
    _tally(sum);
    if (rec.results.last.status == CaseStatus.failed && onBroken != null) {
      rec.step('Recovering the app view after a framework error');
      await onBroken!();
    }
  }

  Future<void> _testButton(
    String screen,
    UiItem planned,
    Future<void> Function()? restore,
    ExploreSummary sum,
    int depth,
  ) async {
    final id = '$screen/${planned.kind}/${planned.label}';
    final title = '[$screen] ${_kindName(planned.kind)} "${planned.label}"';

    if (planned.blocked) {
      rec.skip(module, id, title,
          'Not pressed on purpose: ends the session or opens a native OS dialog',
          kind: 'button');
      sum.skipped++;
      return;
    }

    // Find the item again in the live tree.
    UiItem? live;
    for (final c in collectButtons(t)) {
      if (c.id == planned.id) {
        live = c;
        break;
      }
    }
    live ??= collectButtons(t).where((c) => c.nameOnly == planned.nameOnly).firstOrNull;
    if (live == null && depth == 0 && restore != null) {
      // The screen moved on (a previous tap changed it). Rebuild it and look again.
      await restore();
      await pumpFor(t, 400);
      live = collectButtons(t).where((c) => c.nameOnly == planned.nameOnly).firstOrNull;
    }
    if (live == null) {
      rec.skip(module, id, title, 'Control disappeared before it could be tested (screen changed)',
          kind: 'button');
      sum.skipped++;
      return;
    }
    if (!live.enabled) {
      rec.skip(module, id, title, 'Control is disabled in the current state', kind: 'button');
      sum.skipped++;
      return;
    }

    final item = live;
    Sig? deferredBefore;
    Sig? deferredAfter;
    await rec.runCase(module, id, title, () async {
      if (!item.element.mounted) {
        rec.warn('Control was removed before tapping');
        return;
      }
      try {
        await Scrollable.ensureVisible(item.element,
            duration: Duration.zero, alignment: 0.4);
      } catch (_) {}
      await pumpFor(t, 150);
      final rect = _rectOf(item.element) ?? item.rect;
      final before = Sig.capture(t);

      rec.step('Tapping at (${rect.center.dx.round()}, ${rect.center.dy.round()})');
      await t.tapAt(rect.center);
      await pumpFor(t, 800);

      final after = Sig.capture(t);
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error shown after tap: $e');
      }
      for (final e in softErrorsOnScreen(t)) {
        if (!before.texts.contains(e)) {
          rec.warn('Error message shown after tap: "$e"');
        }
      }

      final stateful = const {'checkbox', 'switch', 'dropdown', 'menu', 'chip', 'tab'};
      final toggleLike = RegExp(r'^\[(show|hide|expand|copy)\]').hasMatch(item.label);
      final changed = !before.sameAs(after);
      if (!changed && !stateful.contains(item.kind) && !toggleLike) {
        rec.warn('No visible reaction after tapping (possible dead button) — verify manually');
      } else {
        rec.step(changed ? 'Screen reacted to the tap' : 'Toggle-type control, no text change');
      }

      final openedDialog = after.dialogs > before.dialogs;
      final navigated = after.route != before.route || after.similarity(before) < 0.45;
      // Sidebar / top-bar entries are crawled as pages of their own; do not
      // descend into them again from the Overview page.
      final canDescend = depth < RunSettings.crawlDepth &&
          (openedDialog || navigated) &&
          !chrome.contains(item.nameOnly) &&
          visited.add(after.fingerprint);
      if (canDescend) {
        // Leave the new screen open; it is crawled right after this case.
        deferredBefore = before;
        deferredAfter = after;
        rec.step(openedDialog ? 'Opened a dialog (crawled next)' : 'Opened a sub-screen (crawled next)');
        return;
      }

      // Put the screen back as it was.
      if (openedDialog || after.menus > before.menus) {
        rec.step('Closing the opened dialog / menu');
        await dismissOverlays(t);
      } else if (navigated) {
        rec.step('Screen changed a lot, returning');
        await _goBack(before, restore);
      }
    }, kind: 'button', tester: t);
    _tally(sum);
    if (rec.results.last.status == CaseStatus.failed && onBroken != null) {
      await onBroken!();
      if (restore != null) await restore();
      return;
    }

    final b = deferredBefore;
    final a = deferredAfter;
    if (b != null && a != null) {
      final isDialog = a.dialogs > b.dialogs;
      final nestedName = '$screen › ${item.label}';
      await explore(
        screen: nestedName,
        depth: depth + 1,
        restore: isDialog ? () => dismissOverlays(t) : restore,
      );
      await dismissOverlays(t);
      final now = Sig.capture(t);
      if (now.route != b.route || now.similarity(b) < 0.6) {
        await _goBack(b, restore);
      }
    }
  }

  Future<void> _goBack(Sig original, Future<void> Function()? restore) async {
    try {
      final scaffolds = find.byType(Scaffold).evaluate();
      if (scaffolds.isNotEmpty) {
        final nav = Navigator.of(scaffolds.last);
        if (nav.canPop()) {
          await nav.maybePop();
          await pumpFor(t, 500);
        }
      }
    } catch (_) {}
    await dismissOverlays(t);
    final now = Sig.capture(t);
    if (now.route != original.route || now.similarity(original) < 0.6) {
      if (restore != null) {
        await restore();
        await pumpFor(t, 500);
      }
    }
  }

  void _tally(ExploreSummary sum) {
    final r = rec.results.last;
    switch (r.status) {
      case CaseStatus.passed:
        sum.passed++;
      case CaseStatus.failed:
        sum.failed++;
      case CaseStatus.warning:
        sum.warnings++;
      case CaseStatus.skipped:
        sum.skipped++;
    }
  }

  String _kindName(String kind) => switch (kind) {
    'button' => 'Button',
    'icon-button' => 'Icon button',
    'fab' => 'Floating button',
    'menu' => 'Menu',
    'tab' => 'Tab',
    'checkbox' => 'Checkbox',
    'switch' => 'Switch',
    'chip' => 'Chip',
    'dropdown' => 'Dropdown',
    'tile' => 'List item',
    _ => 'Clickable',
  };

  /// Handy for spreading effort: how many controls are on this screen?
  static int estimate(WidgetTester t) =>
      math.min(collectButtons(t).length, RunSettings.maxButtonsPerScreen);
}

/// Names (kind|label) of controls currently on screen.
Set<String> controlNames(WidgetTester t) =>
    collectButtons(t).map((i) => i.nameOnly).toSet();
