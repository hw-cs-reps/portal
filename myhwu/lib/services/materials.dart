import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'canvas_api.dart';
import 'portal_service.dart';

/// One entry in a Canvas module: a file, page, link, assignment...
class ModuleItem {
  const ModuleItem({
    required this.id,
    required this.title,
    required this.type,
    this.contentId,
    this.pageUrl,
    this.htmlUrl,
    this.externalUrl,
    this.indent = 0,
  });

  final String id;
  final String title;

  /// Canvas's type: File, Page, ExternalUrl, Assignment, Quiz, Discussion,
  /// SubHeader, ExternalTool.
  final String type;
  final String? contentId;
  final String? pageUrl;
  final String? htmlUrl;
  final String? externalUrl;
  final int indent;

  bool get isFile => type == 'File' && contentId != null;
  bool get isPage => type == 'Page' && pageUrl != null;

  /// What this is for revising. Courses lay modules out differently: some
  /// upload slides, some write pages that link to them, some mostly link to
  /// quizzes or other sites.
  StudyKind? get studyKind => switch (type) {
    'File' when contentId != null => StudyKind.file,
    'Page' when pageUrl != null => StudyKind.page,
    'Quiz' when contentId != null => StudyKind.quiz,
    'Assignment' when contentId != null => StudyKind.assignment,
    'Discussion' when contentId != null => StudyKind.discussion,
    'ExternalUrl' || 'ExternalTool' => StudyKind.link,
    _ => null, // SubHeader: a heading, not material
  };

  /// The address to open it at: the outside site for links, else Canvas.
  String? get openUrl => externalUrl ?? htmlUrl;
}

enum StudyKind {
  file('File'),
  page('Page'),
  quiz('Quiz'),
  assignment('Assignment'),
  discussion('Discussion'),
  link('Link');

  const StudyKind(this.label);
  final String label;

  /// Whether MyHWU can read the content itself, or only pass on a link.
  bool get readable => this != StudyKind.link;
}

class CanvasModule {
  const CanvasModule({required this.id, required this.name, required this.items});

  final String id;
  final String name;
  final List<ModuleItem> items;
}

/// A course file, with the short-lived address Canvas gives for downloading.
class CanvasFile {
  const CanvasFile({
    required this.id,
    required this.courseId,
    required this.name,
    required this.size,
    required this.contentType,
    required this.downloadUrl,
    this.updatedAt,
  });

  final String id;
  final String courseId;
  final String name;
  final int size;
  final String contentType;
  final String downloadUrl;
  final DateTime? updatedAt;

  String get extension {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }
}

extension CanvasMaterials on CanvasApi {
  /// The course's modules with their items, in Canvas's order.
  Future<List<CanvasModule>> modules(String courseId) async {
    final data = await getList('/courses/$courseId/modules', {'include[]': 'items'});
    return [
      for (final m in data)
        if (m is Map && m['published'] != false)
          CanvasModule(
            id: '${m['id']}',
            name: m['name'] as String? ?? 'Module',
            items: [
              for (final i in (m['items'] as List? ?? const []))
                if (i is Map && i['published'] != false)
                  ModuleItem(
                    id: '${i['id']}',
                    title: i['title'] as String? ?? '',
                    type: i['type'] as String? ?? '',
                    contentId: i['content_id'] == null ? null : '${i['content_id']}',
                    pageUrl: i['page_url'] as String?,
                    htmlUrl: i['html_url'] as String?,
                    externalUrl: i['external_url'] as String?,
                    indent: (i['indent'] as num?)?.toInt() ?? 0,
                  ),
            ],
          ),
    ];
  }

  /// Every file in the course's Files area, when the course shows it to
  /// students. Throws [CanvasNoAccess] when it doesn't.
  Future<List<CanvasFile>> files(String courseId) async {
    final data = await getList('/courses/$courseId/files', {'sort': 'updated_at', 'order': 'desc'});
    return [
      for (final f in data)
        if (f is Map) _file(courseId, f),
    ];
  }

  Future<CanvasFile> file(String courseId, String fileId) async =>
      _file(courseId, await getObject('/courses/$courseId/files/$fileId'));

  /// A Canvas page's title, its text without the HTML, and the course
  /// files it links to (lecturers often put slides in a page as links).
  Future<({String title, String text, List<String> fileIds, List<PageLink> links})> page(
    String courseId,
    String pageUrl,
  ) async {
    final p = await getObject('/courses/$courseId/pages/${Uri.encodeComponent(pageUrl)}');
    final body = p['body'] as String? ?? '';
    return (
      title: p['title'] as String? ?? pageUrl,
      text: htmlToText(body),
      fileIds: linkedFileIds(body, courseId),
      links: pageLinks(body, courseId),
    );
  }

  /// What Canvas shows a student about a quiz before they take it. The
  /// questions themselves stay hidden until then.
  Future<String> quizInfo(String courseId, String quizId) async {
    final q = await getObject('/courses/$courseId/quizzes/$quizId');
    return [
      'Quiz: ${q['title'] ?? ''}',
      if (q['question_count'] != null) 'Questions: ${q['question_count']}',
      if (q['points_possible'] != null) 'Points: ${q['points_possible']}',
      if (q['time_limit'] != null) 'Time limit: ${q['time_limit']} minutes',
      if (q['quiz_type'] != null) 'Type: ${q['quiz_type']}',
      htmlToText(q['description'] as String? ?? ''),
    ].where((l) => l.trim().isNotEmpty).join('\n');
  }

  /// An assignment's instructions (New Quizzes also appear as assignments).
  Future<String> assignmentInfo(String courseId, String assignmentId) async {
    final a = await getObject('/courses/$courseId/assignments/$assignmentId');
    final types = (a['submission_types'] as List? ?? const []).join(', ');
    return [
      '${types.contains('quiz') || types.contains('external_tool') ? 'Quiz' : 'Assignment'}: ${a['name'] ?? ''}',
      if (a['points_possible'] != null) 'Points: ${a['points_possible']}',
      htmlToText(a['description'] as String? ?? ''),
    ].where((l) => l.trim().isNotEmpty).join('\n');
  }

  /// A discussion's opening post.
  Future<String> discussionInfo(String courseId, String topicId) async {
    final d = await getObject('/courses/$courseId/discussion_topics/$topicId');
    return ['Discussion: ${d['title'] ?? ''}', htmlToText(d['message'] as String? ?? '')].join('\n');
  }

  static CanvasFile _file(String courseId, Map f) => CanvasFile(
    id: '${f['id']}',
    courseId: courseId,
    name: (f['display_name'] ?? f['filename'] ?? 'file') as String,
    size: (f['size'] as num?)?.toInt() ?? 0,
    contentType: f['content-type'] as String? ?? 'application/octet-stream',
    downloadUrl: f['url'] as String? ?? '',
    updatedAt: DateTime.tryParse(f['updated_at'] as String? ?? '')?.toLocal(),
  );
}

/// Whether the first bytes of a download fit its name: PDFs start "%PDF",
/// Office files (pptx, docx...) are zip files ("PK"), and nothing but a web
/// page should be a web page. Catches sign-in pages saved as files.
bool looksLikeFile(List<int> head, String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  String start(int n) => String.fromCharCodes(head.take(n));
  if (ext == 'pdf') return start(1024).contains('%PDF');
  if (const {'pptx', 'ppsx', 'pptm', 'potx', 'docx', 'xlsx', 'odp', 'odt', 'ods', 'zip'}.contains(ext)) {
    return head.length >= 2 && head[0] == 0x50 && head[1] == 0x4B;
  }
  if (ext == 'html' || ext == 'htm') return true;
  final text = start(200).replaceFirst('\uFEFF', '').trimLeft().toLowerCase();
  return !(text.startsWith('<!doctype html') || text.startsWith('<html'));
}

/// IDs of this course's files linked from Canvas HTML
/// (`/courses/<id>/files/<file>`), in order, without repeats.
List<String> linkedFileIds(String html, String courseId) => [
  ...{for (final m in RegExp('/courses/${RegExp.escape(courseId)}/files/(\\d+)').allMatches(html)) m.group(1)!},
];

/// A link written into a Canvas page.
typedef PageLink = ({String title, String url});

/// Every link in Canvas HTML except to this course's own files (those are
/// downloaded instead): other sites, quizzes, other Canvas pages. Relative
/// Canvas addresses become full ones. In order, without repeats.
List<PageLink> pageLinks(String html, String courseId) {
  final seen = <String>{};
  final out = <PageLink>[];
  final anchor = RegExp(
    r'''<a\b[^>]*?href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  final ownFile = RegExp('/courses/${RegExp.escape(courseId)}/files/\\d+');
  for (final m in anchor.allMatches(html)) {
    var url = m.group(1)!.trim().replaceAll('&amp;', '&');
    if (url.startsWith('#') || url.startsWith('mailto:') || url.startsWith('javascript:')) continue;
    if (url.startsWith('/')) url = 'https://canvas.hw.ac.uk$url';
    if (!url.startsWith('http://') && !url.startsWith('https://')) continue;
    if (ownFile.hasMatch(url)) continue;
    if (!seen.add(url)) continue;
    final text = htmlToText(m.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
    out.add((title: text.isEmpty ? url : text, url: url));
  }
  return out;
}

/// Plain text from Canvas HTML, keeping paragraph and list breaks.
String htmlToText(String html) => html
    .replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', caseSensitive: false, dotAll: true), '')
    .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>|</h[1-6]>|</tr>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n• ')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll(RegExp(r'[ \t]+\n'), '\n')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// Keeps downloaded course files on this phone for offline use.
class MaterialStore {
  MaterialStore({http.Client? client, Future<Directory> Function()? root, Future<String> Function()? canvasCookies})
    : _client = client ?? http.Client(),
      _root = root ?? getApplicationSupportDirectory,
      _cookies = canvasCookies ?? PortalService.canvas.cookieHeader;

  final http.Client _client;
  final Future<Directory> Function() _root;
  final Future<String> Function() _cookies;

  static const _canvasHost = 'canvas.hw.ac.uk';

  Future<Directory> _dir(String courseId) async {
    final d = Directory('${(await _root()).path}/materials/$courseId');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static String _safe(String name) => name.replaceAll(RegExp(r'[^\w.\- ]'), '_');

  Future<File> _path(CanvasFile f) async => File('${(await _dir(f.courseId)).path}/${f.id}_${_safe(f.name)}');

  /// The saved copy, if it's there, not older than Canvas's and really the
  /// file (earlier versions could save a sign-in page under a file's name;
  /// those are removed so they're downloaded again).
  Future<File?> saved(CanvasFile f) async {
    final file = await _path(f);
    if (!file.existsSync()) return null;
    if (f.updatedAt != null && file.lastModifiedSync().isBefore(f.updatedAt!)) return null;
    final head = await _head(file);
    if (!looksLikeFile(head, f.name)) {
      await file.delete();
      return null;
    }
    return file;
  }

  static Future<List<int>> _head(File f) async {
    final raf = await f.open();
    try {
      return await raf.read(512);
    } finally {
      await raf.close();
    }
  }

  /// Downloads [f] (or returns the saved copy).
  ///
  /// Canvas only hands over most course files to a signed-in student, so the
  /// Canvas sign-in goes with the request to canvas.hw.ac.uk, as it does for
  /// every other Canvas request. Canvas then forwards to where the file is
  /// stored; those requests go without it, so the sign-in never leaves
  /// Canvas. A sign-in page instead of the file means the Canvas sign-in has
  /// run out, and is never saved as the file.
  Future<File> download(CanvasFile f) async {
    final existing = await saved(f);
    if (existing != null) return existing;
    if (f.downloadUrl.isEmpty) throw const CanvasNoAccess('Canvas didn\'t give a download link for this file.');
    var url = Uri.parse(f.downloadUrl);
    http.StreamedResponse? res;
    for (var hop = 0; hop < 8; hop++) {
      if (_isSignInPage(url)) throw CanvasSessionExpired();
      final req = http.Request('GET', url)..followRedirects = false;
      if (url.scheme == 'https' && url.host == _canvasHost) req.headers['Cookie'] = await _cookies();
      res = await _client.send(req).timeout(const Duration(minutes: 3));
      final location = res.headers['location'];
      if (res.statusCode >= 300 && res.statusCode < 400 && location != null) {
        await res.stream.drain<void>();
        url = url.resolve(location);
        continue;
      }
      break;
    }
    if (res == null || res.statusCode >= 300 && res.statusCode < 400) throw Exception('Too many redirects');
    if (res.statusCode == 401 || res.statusCode == 403) throw const CanvasNoAccess('You can\'t open this file.');
    if (res.statusCode != 200) throw Exception('Download failed (${res.statusCode})');
    final bytes = await res.stream.toBytes();
    if (!looksLikeFile(bytes.take(512).toList(), f.name)) {
      // A web page where the file should be: a sign-in or error page.
      throw CanvasSessionExpired();
    }
    final file = await _path(f);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static bool _isSignInPage(Uri u) =>
      u.host == PortalService.microsoftLoginHost ||
      u.host == 'eei.hw.ac.uk' ||
      (u.host == _canvasHost && u.path.startsWith('/login'));

  /// Every saved file for a course, with its size.
  Future<List<File>> savedFiles(String courseId) async => (await _dir(courseId)).listSync().whereType<File>().toList();

  Future<int> usedBytes() async {
    final d = Directory('${(await _root()).path}/materials');
    if (!d.existsSync()) return 0;
    return d.listSync(recursive: true).whereType<File>().fold<int>(0, (s, f) => s + f.lengthSync());
  }

  Future<void> clear() async {
    final d = Directory('${(await _root()).path}/materials');
    if (d.existsSync()) d.deleteSync(recursive: true);
  }

  /// For saving study packs and exported text next to the files.
  Future<File> writeText(String courseId, String name, String text) async {
    final f = File('${(await _dir(courseId)).path}/${_safe(name)}');
    await f.writeAsString(text, encoding: utf8, flush: true);
    return f;
  }
}
