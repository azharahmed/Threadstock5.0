// Turns test_reports/<run>/results.json into a self-contained report.html.
// Usage:  dart tool/generate_report.dart <report-dir>
import 'dart:convert';
import 'dart:io';

String esc(Object? v) => (v ?? '')
    .toString()
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart tool/generate_report.dart <report-dir>');
    exit(64);
  }
  final dir = Directory(args.first);
  final file = File('${dir.path}${Platform.pathSeparator}results.json');
  if (!file.existsSync()) {
    stderr.writeln('No results.json in ${dir.path}. The test run produced no results.');
    exit(1);
  }
  final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final meta = (data['meta'] as Map<String, dynamic>?) ?? {};
  final results = ((data['results'] as List?) ?? []).cast<Map<String, dynamic>>();

  int count(String s) => results.where((r) => r['status'] == s).length;
  final total = results.length;
  final passed = count('passed');
  final failed = count('failed');
  final warned = count('warning');
  final skipped = count('skipped');
  final executed = total - skipped;
  final rate = executed == 0 ? 0 : (passed * 100 / executed).round();

  final modules = <String, List<Map<String, dynamic>>>{};
  for (final r in results) {
    modules.putIfAbsent('${r['module']}', () => []).add(r);
  }

  String badge(String status) {
    const labels = {
      'passed': 'WORKING',
      'failed': 'NOT WORKING',
      'warning': 'CHECK',
      'skipped': 'SKIPPED',
    };
    return '<span class="badge $status">${labels[status] ?? status}</span>';
  }

  String detail(Map<String, dynamic> r) {
    final b = StringBuffer();
    final failures = (r['failures'] as List).cast<String>();
    final warnings = (r['warnings'] as List).cast<String>();
    final steps = (r['steps'] as List).cast<String>();
    if (r['skipReason'] != null) {
      b.writeln('<p class="skip">Skipped: ${esc(r['skipReason'])}</p>');
    }
    if (failures.isNotEmpty) {
      b.writeln('<div class="box fail"><b>What failed</b><ul>');
      for (final f in failures) {
        b.writeln('<li>${esc(f)}</li>');
      }
      b.writeln('</ul></div>');
    }
    if (warnings.isNotEmpty) {
      b.writeln('<div class="box warn"><b>Needs a look</b><ul>');
      for (final w in warnings) {
        b.writeln('<li>${esc(w)}</li>');
      }
      b.writeln('</ul></div>');
    }
    if (steps.isNotEmpty) {
      b.writeln('<div class="box steps"><b>What the test did</b><ol>');
      for (final s in steps) {
        b.writeln('<li>${esc(s)}</li>');
      }
      b.writeln('</ol></div>');
    }
    if (r['screenshot'] != null) {
      b.writeln('<a href="${esc(r['screenshot'])}" target="_blank">'
          '<img class="shot" loading="lazy" src="${esc(r['screenshot'])}" alt="screenshot"></a>');
    }
    return b.toString();
  }

  String row(Map<String, dynamic> r) {
    final status = '${r['status']}';
    final ms = (r['durationMs'] as num?)?.toInt() ?? 0;
    return '''
<details class="case $status" data-status="$status" data-kind="${esc(r['kind'])}" data-text="${esc('${r['id']} ${r['title']} ${(r['failures'] as List).join(' ')} ${(r['warnings'] as List).join(' ')}'.toLowerCase())}">
  <summary>${badge(status)}<span class="kind">${esc(r['kind'])}</span><span class="title">${esc(r['title'])}</span><span class="id">${esc(r['id'])}</span><span class="dur">${ms >= 1000 ? '${(ms / 1000).toStringAsFixed(1)}s' : '${ms}ms'}</span></summary>
  <div class="body">${detail(r)}</div>
</details>''';
  }

  final problems = results.where((r) => r['status'] == 'failed').toList();
  final checks = results.where((r) => r['status'] == 'warning').toList();

  String problemList(List<Map<String, dynamic>> list, String cls) {
    if (list.isEmpty) return '<p class="none">Nothing here.</p>';
    final b = StringBuffer('<table class="tbl $cls"><tr><th>Area</th><th>Test</th><th>Problem</th></tr>');
    for (final r in list) {
      final msgs = [
        ...(r['failures'] as List).cast<String>(),
        ...(r['warnings'] as List).cast<String>(),
      ];
      b.writeln('<tr><td>${esc(r['module'])}</td><td>${esc(r['title'])}</td>'
          '<td>${esc(msgs.isEmpty ? '' : msgs.first)}${msgs.length > 1 ? ' <i>(+${msgs.length - 1} more)</i>' : ''}</td></tr>');
    }
    b.writeln('</table>');
    return b.toString();
  }

  // Group identical errors (one broken screen repeats its error in dozens of
  // cases) so the report shows the distinct problems, not the echo.
  final groups = <String, List<Map<String, dynamic>>>{};
  final groupText = <String, String>{};
  for (final r in results.where((r) => r['status'] == 'failed')) {
    for (final f in (r['failures'] as List).cast<String>()) {
      final norm = f.contains('RenderBox was not laid out')
          ? 'RenderBox was not laid out (follow-on of an earlier layout error)'
          : f
          .replaceAll(RegExp(r' \(x\d+\)$'), '')
          .replaceAll(RegExp(r'#[0-9a-f]{4,}'), '#N')
          .replaceAll(RegExp(r'\d+'), 'N');
      groups.putIfAbsent(norm, () => []).add(r);
      groupText.putIfAbsent(norm, () => f.replaceAll(RegExp(r' \(x\d+\)$'), ''));
    }
  }
  final sortedGroups = groups.keys.toList()
    ..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
  final uniqueProblems = StringBuffer();
  if (sortedGroups.isEmpty) {
    uniqueProblems.writeln('<p class="none">Nothing here.</p>');
  } else {
    uniqueProblems.writeln('<table class="tbl fail"><tr><th>Cases</th><th>Distinct problem</th><th>First seen in</th></tr>');
    for (final k in sortedGroups.take(40)) {
      final ids = groups[k]!.map((r) => '${r['id']}').toSet().toList();
      uniqueProblems.writeln('<tr><td>${ids.length}</td><td>${esc(groupText[k])}</td>'
          '<td>${esc(ids.take(3).join(' · '))}${ids.length > 3 ? ' …' : ''}</td></tr>');
    }
    uniqueProblems.writeln('</table>');
  }

  final moduleRows = StringBuffer();
  modules.forEach((name, list) {
    int c(String s) => list.where((r) => r['status'] == s).length;
    final fields = list.where((r) => r['kind'] == 'field').length;
    final buttons = list.where((r) => r['kind'] == 'button').length;
    moduleRows.writeln('<tr><td>${esc(name)}</td><td>${list.length}</td>'
        '<td class="g">${c('passed')}</td><td class="r">${c('failed')}</td>'
        '<td class="y">${c('warning')}</td><td>${c('skipped')}</td>'
        '<td>$fields</td><td>$buttons</td></tr>');
  });

  final sections = StringBuffer();
  modules.forEach((name, list) {
    final hasFail = list.any((r) => r['status'] == 'failed');
    sections.writeln('<details class="module" ${hasFail ? 'open' : ''}><summary><h3>${esc(name)}'
        ' <small>${list.length} tests</small></h3></summary>');
    for (final r in list) {
      sections.writeln(row(r));
    }
    sections.writeln('</details>');
  });

  final html = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>ThreadStock test report</title>
<style>
:root{--bg:#f7f5f0;--card:#fff;--ink:#1e1c1a;--mut:#6b655b;--line:#e7dfc7;--g:#1a7f4b;--r:#c0362c;--y:#b7791f;--s:#8a8478}
@media (prefers-color-scheme:dark){:root{--bg:#141312;--card:#1e1c1a;--ink:#f6f1ea;--mut:#a69f94;--line:#332f2a}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:14px/1.45 system-ui,Segoe UI,sans-serif}
.wrap{max-width:1180px;margin:0 auto;padding:24px 16px 80px}
h1{margin:0 0 4px;font-size:26px}h2{margin:34px 0 10px;font-size:19px}h3{margin:0;font-size:16px}
.sub{color:var(--mut)}small{color:var(--mut);font-weight:400}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px;margin:18px 0}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px 16px}
.card b{display:block;font-size:30px;line-height:1.1}.card span{color:var(--mut)}
.card.g b{color:var(--g)}.card.r b{color:var(--r)}.card.y b{color:var(--y)}
.bar{height:10px;background:var(--line);border-radius:9px;overflow:hidden;margin:6px 0 2px;display:flex}
.bar i{display:block;height:100%}
.tbl{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);border-radius:10px;overflow:hidden}
.tbl th,.tbl td{padding:8px 10px;text-align:left;border-bottom:1px solid var(--line);vertical-align:top}
.tbl th{font-size:12px;text-transform:uppercase;letter-spacing:.04em;color:var(--mut)}
td.g{color:var(--g);font-weight:600}td.r{color:var(--r);font-weight:600}td.y{color:var(--y);font-weight:600}
.tbl.fail td:nth-child(3){color:var(--r)}.tbl.warn td:nth-child(3){color:var(--y)}
.none{color:var(--mut)}
.toolbar{position:sticky;top:0;background:var(--bg);padding:10px 0;z-index:5;display:flex;gap:8px;flex-wrap:wrap;align-items:center}
.toolbar button,.toolbar select{border:1px solid var(--line);background:var(--card);color:var(--ink);padding:7px 12px;border-radius:8px;cursor:pointer;font:inherit}
.toolbar button.on{background:var(--ink);color:var(--bg)}
.toolbar input{flex:1;min-width:180px;border:1px solid var(--line);background:var(--card);color:var(--ink);padding:8px 10px;border-radius:8px;font:inherit}
details.module{background:var(--card);border:1px solid var(--line);border-radius:12px;margin:12px 0;padding:6px 14px}
details.module>summary{cursor:pointer;padding:8px 0;list-style:none}
details.case{border-top:1px solid var(--line)}
details.case>summary{display:flex;gap:10px;align-items:center;padding:8px 2px;cursor:pointer;list-style:none}
.badge{font-size:11px;font-weight:700;padding:3px 8px;border-radius:99px;white-space:nowrap;min-width:92px;text-align:center}
.badge.passed{background:#d9f2e4;color:#0f5c34}.badge.failed{background:#fbe0dd;color:#8f231b}
.badge.warning{background:#fdf0d2;color:#7d4f0a}.badge.skipped{background:#ece9e2;color:#5f5a50}
.kind{font-size:11px;color:var(--mut);border:1px solid var(--line);border-radius:6px;padding:1px 6px}
.title{flex:1}.id{color:var(--mut);font-size:12px}.dur{color:var(--mut);font-size:12px;min-width:48px;text-align:right}
.body{padding:4px 0 14px 8px}.box{border-radius:8px;padding:8px 12px;margin:8px 0}
.box ul,.box ol{margin:6px 0 0 18px;padding:0}
.box.fail{background:rgba(192,54,44,.10);border-left:4px solid var(--r)}
.box.warn{background:rgba(183,121,31,.12);border-left:4px solid var(--y)}
.box.steps{background:rgba(120,120,120,.08);color:var(--mut)}
.skip{color:var(--mut)}.shot{max-width:100%;border:1px solid var(--line);border-radius:8px;margin-top:8px}
.hidden{display:none!important}
</style></head><body><div class="wrap">
<h1>ThreadStock — automated test report</h1>
<div class="sub">Run started ${esc(meta['startedAt'])} · finished ${esc(meta['finishedAt'] ?? 'NOT FINISHED (the app stopped early — see the log)')} ·
mode: ${meta['smokeOnly'] == true ? 'smoke (no backend)' : 'full'} · test account: ${esc(meta['testAccount'])}</div>

<div class="cards">
  <div class="card"><b>$total</b><span>tests recorded</span></div>
  <div class="card g"><b>$passed</b><span>working</span></div>
  <div class="card r"><b>$failed</b><span>not working</span></div>
  <div class="card y"><b>$warned</b><span>need a look</span></div>
  <div class="card"><b>$skipped</b><span>skipped / blocked</span></div>
  <div class="card"><b>$rate%</b><span>pass rate of executed tests</span></div>
</div>
<div class="bar" title="green = working, red = not working, amber = need a look, grey = skipped">
  <i style="width:${total == 0 ? 0 : passed * 100 / total}%;background:var(--g)"></i>
  <i style="width:${total == 0 ? 0 : failed * 100 / total}%;background:var(--r)"></i>
  <i style="width:${total == 0 ? 0 : warned * 100 / total}%;background:var(--y)"></i>
  <i style="width:${total == 0 ? 0 : skipped * 100 / total}%;background:var(--s)"></i>
</div>

<h2>❌ Not working ($failed cases)</h2>
<p class="sub">Grouped: the same error repeats across cases (a broken screen keeps failing until it is left), so this is the list of <b>distinct</b> problems.</p>
$uniqueProblems
<details><summary class="sub" style="cursor:pointer">Show every failing case (${problems.length})</summary>
${problemList(problems, 'fail')}
</details>

<h2>⚠️ Needs a look — dead buttons, layout overflow, error messages ($warned)</h2>
${problemList(checks, 'warn')}

<h2>Coverage by area</h2>
<table class="tbl"><tr><th>Area</th><th>Tests</th><th>Working</th><th>Not working</th><th>Check</th><th>Skipped</th><th>Text fields tried</th><th>Buttons tried</th></tr>
$moduleRows</table>

<h2>All tests</h2>
<div class="toolbar">
  <button data-f="all" class="on">All</button><button data-f="failed">Not working</button>
  <button data-f="warning">Check</button><button data-f="passed">Working</button><button data-f="skipped">Skipped</button>
  <select id="kind"><option value="all">All types</option><option value="field">Text fields</option>
  <option value="button">Buttons</option><option value="functional">Functional</option></select>
  <input id="q" placeholder="Search tests, e.g. login, price, sale">
</div>
$sections
</div>
<script>
let status='all',kind='all',q='';
function apply(){
  document.querySelectorAll('details.case').forEach(c=>{
    const ok=(status==='all'||c.dataset.status===status)&&(kind==='all'||c.dataset.kind===kind)&&(!q||c.dataset.text.includes(q));
    c.classList.toggle('hidden',!ok);
  });
  document.querySelectorAll('details.module').forEach(m=>{
    const any=m.querySelector('details.case:not(.hidden)');
    m.classList.toggle('hidden',!any);
    if(status!=='all'||q)m.open=true;
  });
}
document.querySelectorAll('.toolbar button').forEach(b=>b.onclick=()=>{
  document.querySelectorAll('.toolbar button').forEach(x=>x.classList.remove('on'));
  b.classList.add('on');status=b.dataset.f;apply();});
document.getElementById('kind').onchange=e=>{kind=e.target.value;apply();};
document.getElementById('q').oninput=e=>{q=e.target.value.toLowerCase();apply();};
</script></body></html>''';

  final out = File('${dir.path}${Platform.pathSeparator}report.html');
  out.writeAsStringSync(html);
  stdout.writeln('Report written: ${out.path}');
  stdout.writeln('Total $total | working $passed | NOT working $failed | check $warned | skipped $skipped');
}
