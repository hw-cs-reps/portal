import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'portal_service.dart';
import 'timetable_sync.dart' show SyncFailed, SyncNeedsSignIn;

/// The student's details and official results, read from Student Self
/// Service (Ellucian Banner) with their own sign-in.
///
/// Banner has no API for students, so MyHWU opens its pages out of sight and
/// reads what they show: labelled details ("Name", "Programme"...) and
/// results tables. It only reads. It never follows links that change
/// anything (update, pay, register, log out...), never reads password
/// fields, and only fills in drop-downs (like "choose a term") on pages
/// about grades or transcripts.
class SelfServiceData {
  const SelfServiceData({required this.profile, required this.results, required this.fetched, this.pages = 0});

  /// Details by kind: name, studentId, programme, campus, year, email.
  final Map<String, String> profile;
  final List<ResultTable> results;
  final DateTime fetched;

  /// How many pages were read, to explain an empty result.
  final int pages;

  bool get hasResults => results.any((t) => t.rows.isNotEmpty);

  Map<String, dynamic> toJson() => {
    'profile': profile,
    'results': [for (final t in results) t.toJson()],
    'fetched': fetched.toIso8601String(),
    'pages': pages,
  };

  factory SelfServiceData.fromJson(Map<String, dynamic> j) => SelfServiceData(
    profile: {for (final e in (j['profile'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'},
    results: [for (final t in (j['results'] as List? ?? const [])) ResultTable.fromJson(t as Map<String, dynamic>)],
    fetched: DateTime.tryParse(j['fetched'] as String? ?? '') ?? DateTime(2000),
    pages: (j['pages'] as num?)?.toInt() ?? 0,
  );
}

/// One table of results as Self Service shows it, e.g. a term's grades.
class ResultTable {
  const ResultTable({required this.title, required this.headers, required this.rows});

  final String title;
  final List<String> headers;
  final List<List<String>> rows;

  int _col(RegExp r) => headers.indexWhere((h) => r.hasMatch(h));

  /// Which column holds what, by its heading (-1 when there's none).
  int get codeCol => _col(RegExp(r'\b(course|module|subject)\s*(code)?\b|^code$|^crn$', caseSensitive: false));
  int get titleCol => _col(RegExp(r'title|description|name', caseSensitive: false));
  int get markCol => _col(RegExp(r'mark|score|percent|%', caseSensitive: false));
  int get gradeCol => _col(RegExp(r'grade|result|decision|outcome|award', caseSensitive: false));
  int get creditCol => _col(RegExp(r'credit|scqf|points|hours', caseSensitive: false));

  /// Columns that show how the student did (hidden when grades are hidden).
  bool isResultCol(int i) => i == markCol || i == gradeCol;

  Map<String, dynamic> toJson() => {'title': title, 'headers': headers, 'rows': rows};

  factory ResultTable.fromJson(Map<String, dynamic> j) => ResultTable(
    title: j['title'] as String? ?? '',
    headers: [for (final h in (j['headers'] as List? ?? const [])) '$h'],
    rows: [
      for (final r in (j['rows'] as List? ?? const [])) [for (final c in r as List) '$c'],
    ],
  );
}

/// What one page showed, as the reading script sent it.
class CapturedPage {
  const CapturedPage({
    required this.url,
    required this.title,
    required this.text,
    this.tables = const [],
    this.pairs = const [],
    this.links = const [],
    this.forms = const [],
  });

  final String url;
  final String title;
  final String text;

  /// Each table: caption, then rows of cells (with whether each is a heading).
  final List<({String caption, List<List<({String text, bool head})>> rows})> tables;
  final List<(String, String)> pairs;
  final List<({String text, String href})> links;

  /// Forms with only drop-downs: index, then each select's name and options.
  final List<({int index, List<({String name, List<String> values})> selects})> forms;

  factory CapturedPage.fromJson(Map<String, dynamic> j) => CapturedPage(
    url: j['url'] as String? ?? '',
    title: j['title'] as String? ?? '',
    text: j['text'] as String? ?? '',
    tables: [
      for (final t in (j['tables'] as List? ?? const []))
        (
          caption: '${(t as Map)['caption'] ?? ''}',
          rows: [
            for (final r in (t['rows'] as List? ?? const []))
              [for (final c in r as List) (text: '${(c as Map)['t'] ?? ''}', head: c['h'] == true)],
          ],
        ),
    ],
    pairs: [
      for (final p in (j['pairs'] as List? ?? const []))
        if (p is List && p.length == 2) ('${p[0]}', '${p[1]}'),
    ],
    links: [
      for (final l in (j['links'] as List? ?? const []))
        if (l is List && l.length == 2) (text: '${l[0]}', href: '${l[1]}'),
    ],
    forms: [
      for (final f in (j['forms'] as List? ?? const []))
        (
          index: ((f as Map)['i'] as num?)?.toInt() ?? 0,
          selects: [
            for (final s in (f['selects'] as List? ?? const []))
              (name: '${(s as Map)['name']}', values: [for (final v in (s['values'] as List? ?? const [])) '$v']),
          ],
        ),
    ],
  );
}

String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[:*]\s*$'), '').trim();

/// Label/value pairs from a page: its own pairs, two-cell table rows
/// ("Name | Jo Bloggs") and "Label: value" lines.
List<(String, String)> pagePairs(CapturedPage p) {
  final out = <(String, String)>[...p.pairs];
  for (final t in p.tables) {
    for (final r in t.rows) {
      // Heading cell followed by a value cell, possibly several per row.
      for (var i = 0; i + 1 < r.length; i++) {
        if (r[i].head && !r[i + 1].head && r[i].text.isNotEmpty) out.add((r[i].text, r[i + 1].text));
      }
      if (r.length == 2 && !r[0].head && r[0].text.endsWith(':')) out.add((r[0].text, r[1].text));
    }
  }
  for (final line in p.text.split('\n')) {
    final m = RegExp(r'^\s*([A-Za-z][A-Za-z /()&.-]{1,38}):\s+(\S.{0,120})$').firstMatch(line);
    if (m != null) out.add((m.group(1)!, m.group(2)!));
  }
  return [
    for (final (k, v) in out)
      if (_clean(k).isNotEmpty && _clean(v).isNotEmpty) (_clean(k), _clean(v)),
  ];
}

final _profileLabels = <String, RegExp>{
  'name': RegExp(r'^(full |preferred |student |legal )?name$', caseSensitive: false),
  'studentId': RegExp(
    r'^(student|hw|heriot-watt|registration|matric(ulation)?)\s*(id|no\.?|number)$|^(id|student)$',
    caseSensitive: false,
  ),
  'programme': RegExp(
    r'^(programme|program|course of study|degree|programme (title|name)|primary programme|curriculum)$',
    caseSensitive: false,
  ),
  'campus': RegExp(r'^(campus|location|study location|campus of study)$', caseSensitive: false),
  'year': RegExp(r'^((year|stage|level) of study|year|stage|class|level)$', caseSensitive: false),
  'email': RegExp(r'^(university |hw |student )?e-?mail( address)?$', caseSensitive: false),
};

/// The student's details from the pages read. The first page that names a
/// detail wins. A first name and surname are joined when there's no full name.
Map<String, String> parseProfile(List<CapturedPage> pages) {
  final out = <String, String>{};
  String? first, last;
  for (final p in pages) {
    for (final (k, v) in pagePairs(p)) {
      for (final e in _profileLabels.entries) {
        if (!out.containsKey(e.key) && e.value.hasMatch(k) && v.length <= 120) out[e.key] = v;
      }
      if (RegExp(r'^(preferred |legal )?(first|given|fore)\s*names?$', caseSensitive: false).hasMatch(k)) first ??= v;
      if (RegExp(r'^(last name|surname|family name)$', caseSensitive: false).hasMatch(k)) last ??= v;
    }
  }
  if (!out.containsKey('name') && first != null) out['name'] = [first, ?last].join(' ');
  // Names in Banner are often "SURNAME, First" or "Mr First Surname"; show
  // them as people write them, without the title.
  String tidy(String n) {
    final m = RegExp(r'^([^,]+),\s*(.+)$').firstMatch(n);
    return withoutTitle(m == null ? n : '${m.group(2)} ${m.group(1)}')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w == w.toUpperCase() && w.length > 1 ? '${w[0]}${w.substring(1).toLowerCase()}' : w)
        .join(' ');
  }

  if (out['name'] case final n?) {
    final t = tidy(n);
    t.isEmpty ? out.remove('name') : out['name'] = t;
  }
  final f = first == null ? '' : tidy(first);
  final fromName = out['name']?.split(' ').first ?? '';
  if (f.isNotEmpty || fromName.isNotEmpty) out['firstName'] = f.isNotEmpty ? f.split(' ').first : fromName;
  return out;
}

final _title = RegExp(r'^(mr|mrs|ms|miss|mx|dr|prof|professor|sir|dame|rev|master)\.?(\s+|$)', caseSensitive: false);

/// [name] without a leading title ("Mr", "Dr."...), possibly several.
String withoutTitle(String name) {
  var n = name.trim();
  while (_title.hasMatch(n)) {
    n = n.replaceFirst(_title, '').trim();
  }
  return n;
}

/// Whether [word] is only a title, like a name saved as "Mr".
bool isTitle(String word) => word.trim().isNotEmpty && withoutTitle(word).isEmpty;

/// Results tables from the pages read: any table with a heading row that
/// has a grade, mark or result column. Repeats (the same table on two
/// pages) are kept once.
List<ResultTable> parseResults(List<CapturedPage> pages) {
  final out = <ResultTable>[];
  final seen = <String>{};
  for (final p in pages) {
    for (final t in p.tables) {
      final headerAt = t.rows.indexWhere((r) => r.length >= 2 && r.where((c) => c.head).length >= 2);
      final header = headerAt >= 0 ? t.rows[headerAt] : (t.rows.isEmpty ? null : t.rows.first);
      if (header == null) continue;
      final headers = [for (final c in header) _clean(c.text)];
      if (!headers.any((h) => RegExp(r'grade|mark|result|decision|outcome|score', caseSensitive: false).hasMatch(h))) {
        continue;
      }
      final rows = [
        for (final r in t.rows.skip((headerAt < 0 ? 0 : headerAt) + 1))
          if (r.length >= 2 && r.any((c) => c.text.trim().isNotEmpty) && !r.every((c) => c.head))
            [for (final c in r) _clean(c.text)],
      ];
      if (rows.isEmpty) continue;
      final title = _clean(t.caption).isNotEmpty ? _clean(t.caption) : _clean(p.title);
      final table = ResultTable(title: title, headers: headers, rows: rows);
      if (seen.add(jsonEncode(table.toJson()))) out.add(table);
    }
  }
  return out;
}

/// Links worth reading: details and results pages, and the menus that lead
/// there. Never ones that change something or sign out.
bool isUsefulLink(String text, String href, {required String host}) {
  final u = Uri.tryParse(href);
  if (u == null || u.host != host || u.scheme != 'https') return false;
  final t = '$text ${u.path}'.toLowerCase();
  if (RegExp(
    r'log ?out|sign ?out|logoff|exit|update|change|edit|pay|register|registration|add|drop|delete|'
    r'submit|apply|withdraw|password|pin|consent|survey|email|order|purchase',
  ).hasMatch(t)) {
    return false;
  }
  return RegExp(
    r'personal|profile|details|student (record|services|information)|records?|academic|grade|result|'
    r'transcript|marks?|progress|programme|curriculum',
  ).hasMatch(t);
}

/// Whether a page is about grades or a transcript (where choosing a term
/// in a drop-down is allowed).
bool isResultsPage(CapturedPage p) =>
    RegExp(r'grade|result|transcript|marks|academic record', caseSensitive: false).hasMatch('${p.title} ${p.url}');

class SelfServiceSync {
  static const host = 'banner.hw.ac.uk';

  /// Reads one page. Runs only on Banner; skips password and hidden fields.
  static const readScript = r'''
(function () {
  if (location.hostname !== 'banner.hw.ac.uk') return null;
  function t(e) { return ((e && (e.innerText || e.textContent)) || '').replace(/\s+/g, ' ').trim(); }
  function heading(el) {
    for (var p = el, up = 0; p && up < 4; p = p.parentElement, up++) {
      for (var s = p.previousElementSibling, n = 0; s && n < 4; s = s.previousElementSibling, n++) {
        if (/^H[1-6]$/.test(s.tagName) || /header|title|caption/i.test(s.className || '')) return t(s);
      }
    }
    return '';
  }
  var tables = [].map.call(document.querySelectorAll('table'), function (tb) {
    return {
      caption: tb.caption ? t(tb.caption) : (tb.getAttribute('summary') || heading(tb)),
      rows: [].map.call(tb.rows, function (r) {
        return [].map.call(r.cells, function (c) { return {t: t(c), h: c.tagName === 'TH'}; });
      })
    };
  });
  var pairs = [];
  [].forEach.call(document.querySelectorAll('dt'), function (dt) {
    var dd = dt.nextElementSibling;
    if (dd && dd.tagName === 'DD') pairs.push([t(dt), t(dd)]);
  });
  [].forEach.call(document.querySelectorAll('label'), function (l) {
    var f = l.htmlFor ? document.getElementById(l.htmlFor) : l.nextElementSibling;
    if (!f || f.type === 'password' || f.type === 'hidden') return;
    var v = f.tagName === 'SELECT' ? t(f.options[f.selectedIndex]) : (f.value || t(f));
    if (v) pairs.push([t(l), v]);
  });
  var links = [].map.call(document.querySelectorAll('a[href]'), function (a) {
    return [t(a) || a.title || '', a.href];
  });
  var forms = [];
  [].forEach.call(document.forms, function (f, i) {
    var ok = true, selects = [];
    [].forEach.call(f.elements, function (e) {
      var type = (e.type || '').toLowerCase();
      if (e.tagName === 'SELECT') {
        selects.push({name: e.name, values: [].map.call(e.options, function (o) { return o.value; })});
      } else if (!(type === 'hidden' || type === 'submit' || type === 'button' || type === 'reset')) {
        ok = false;
      }
    });
    if (ok && selects.length) forms.push({i: i, selects: selects});
  });
  return JSON.stringify({
    url: location.href, title: document.title,
    text: (document.body ? document.body.innerText : '').slice(0, 60000),
    tables: tables, pairs: pairs, links: links, forms: forms
  });
})()
''';

  /// Reads the student's details and results. Needs the Self Service
  /// sign-in to still be valid; otherwise [SyncNeedsSignIn].
  static Future<SelfServiceData> fetch({Duration timeout = const Duration(seconds: 90), int maxPages = 14}) async {
    final loaded = StreamController<WebUri?>.broadcast();
    final view = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(PortalService.selfService.loginUrl)),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true, thirdPartyCookiesEnabled: true),
      onLoadStop: (c, url) => loaded.add(url),
    );
    final pages = <CapturedPage>[];
    try {
      await view.run();
      final c = view.webViewController!;
      final deadline = DateTime.now().add(timeout);
      Duration left() => deadline.difference(DateTime.now());

      // Wait until the sign-in redirects end on Banner itself.
      Future<WebUri?> settle() async {
        WebUri? last;
        while (left() > Duration.zero) {
          try {
            last = await loaded.stream.first.timeout(const Duration(seconds: 6));
          } on TimeoutException {
            last = await c.getUrl();
            break; // quiet for a while: the page is done redirecting
          }
        }
        return last;
      }

      // Stopping anywhere but Banner (the Microsoft or university sign-in
      // pages) means the sign-in has run out.
      final landing = await settle();
      if (landing == null || landing.host != host) throw SyncNeedsSignIn();

      Future<CapturedPage?> read() async {
        // Newer Banner pages fill in after loading: wait for the text to settle.
        var lastLen = -1;
        for (var i = 0; i < 12; i++) {
          final len = await c.evaluateJavascript(source: 'document.body ? document.body.innerText.length : 0');
          if (len == lastLen) break;
          lastLen = len is num ? len.toInt() : -1;
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
        final raw = await c.evaluateJavascript(source: readScript);
        if (raw is! String) return null;
        final page = CapturedPage.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        pages.add(page);
        await _dump(page, raw, pages.length);
        return page;
      }

      final visited = <String>{};
      final queue = <(String, int)>[];
      void follow(CapturedPage p, int depth) {
        if (depth > 2) return;
        for (final l in p.links) {
          final key = l.href.split('#').first;
          if (visited.contains(key) || !isUsefulLink(l.text, l.href, host: host)) continue;
          visited.add(key);
          queue.add((l.href, depth));
        }
      }

      final first = await read();
      if (first == null) throw SyncFailed('Self Service didn\'t open.');
      visited.add(first.url.split('#').first);
      follow(first, 1);

      while (queue.isNotEmpty && pages.length < maxPages && left() > Duration.zero) {
        final (url, depth) = queue.removeAt(0);
        await c.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
        final at = await settle();
        if (at == null || at.host != host) continue;
        final p = await read();
        if (p == null) continue;
        follow(p, depth + 1);
        // "Choose a term" pages: try each choice of the first drop-down
        // (most recent first, as Banner lists them), up to a few terms.
        if (isResultsPage(p) && parseResults([p]).isEmpty && p.forms.isNotEmpty) {
          final f = p.forms.first;
          final select = f.selects.first;
          for (final v in select.values.where((v) => v.trim().isNotEmpty).take(6)) {
            if (pages.length >= maxPages || left() <= Duration.zero) break;
            await c.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
            await settle();
            await c.evaluateJavascript(
              source:
                  '(function(){var f=document.forms[${f.index}]; if(!f||location.hostname!=="$host")return;'
                  'f.elements[${jsonEncode(select.name)}].value=${jsonEncode(v)}; f.submit();})()',
            );
            await settle();
            await read();
          }
        }
      }
      return SelfServiceData(
        profile: parseProfile(pages),
        results: parseResults(pages),
        fetched: DateTime.now(),
        pages: pages.length,
      );
    } finally {
      await loaded.close();
      await view.dispose();
    }
  }

  /// For developers tuning the reader to Heriot-Watt's pages: with
  /// `--dart-define=MYHWU_DUMP_SELF_SERVICE=true` in a debug build, each page
  /// read is saved in the app's own folder on this device (it holds the
  /// student's own details, so it never leaves the device).
  static Future<void> _dump(CapturedPage page, String raw, int n) async {
    if (!kDebugMode || !const bool.fromEnvironment('MYHWU_DUMP_SELF_SERVICE')) return;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/selfservice_dump');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File('${dir.path}/${n.toString().padLeft(2, '0')}.json');
    await f.writeAsString(raw);
    debugPrint('MyHWU: saved Self Service page $n (${page.url}) to ${f.path}');
  }
}
