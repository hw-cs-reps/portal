import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../data/timetable.dart';
import 'canvas_api.dart';
import 'materials.dart';

/// An exam (or test) the student is studying for.
class StudyTarget {
  const StudyTarget({required this.title, this.courseId, this.courseName = '', this.date, this.source = 'mine'});

  final String title;
  final String? courseId;
  final String courseName;
  final DateTime? date;

  /// 'canvas', 'timetable' or 'mine' (typed in by the student).
  final String source;

  String get label => [title, if (courseName.isNotEmpty && !title.contains(courseName)) courseName].join(' · ');
}

final _examWords = RegExp(
  r'\b(exam|examination|test|quiz|final|midterm|mid-term|class test|assessment)\b',
  caseSensitive: false,
);

/// Upcoming exams from Canvas and the timetable, soonest first.
List<StudyTarget> upcomingExams({
  required List<CanvasAssignment> work,
  required List<ClassSession> sessions,
  required Map<String, String> courseNames,
  required DateTime now,
}) {
  final list = <StudyTarget>[
    for (final a in work)
      if (a.dueAt != null && a.dueAt!.isAfter(now) && _examWords.hasMatch(a.name))
        StudyTarget(
          title: a.name,
          courseId: a.courseId,
          courseName: courseNames[a.courseId] ?? '',
          date: a.dueAt,
          source: 'canvas',
        ),
    for (final s in sessions)
      if (s.start.isAfter(now) && _examWords.hasMatch(s.type))
        StudyTarget(title: '${s.title} (${s.type})', courseName: s.courseCode, date: s.start, source: 'timetable'),
  ];
  list.sort((a, b) => a.date!.compareTo(b.date!));
  // The timetable lists each exam sitting; keep one per title.
  final seen = <String>{};
  return [
    for (final t in list)
      if (seen.add(t.title)) t,
  ];
}

/// One piece of course material, ready to give to an AI.
class StudyDoc {
  const StudyDoc.pdf(this.name, Uint8List this.bytes) : text = null, mime = 'application/pdf';
  const StudyDoc.text(this.name, String this.text) : bytes = null, mime = 'text/plain';

  final String name;
  final String mime;
  final Uint8List? bytes;
  final String? text;

  bool get isPdf => bytes != null;
  int get size => bytes?.length ?? utf8.encode(text!).length;
}

/// Turns a downloaded Canvas file into something every AI can read: PDFs
/// stay as they are; slides, Word documents and plain text become text.
/// Returns null for files that can't be read this way (images, videos,
/// spreadsheets, old .ppt/.doc).
StudyDoc? readStudyFile(String name, Uint8List bytes) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  switch (ext) {
    case 'pdf':
      return StudyDoc.pdf(name, bytes);
    // PowerPoint's other XML formats (slide shows, macro decks, templates)
    // store slides the same way as .pptx.
    case 'pptx' || 'ppsx' || 'pptm' || 'potx':
      final t = pptxText(bytes);
      return t == null || t.trim().isEmpty ? null : StudyDoc.text(name, t);
    case 'docx':
      final t = docxText(bytes);
      return t == null || t.trim().isEmpty ? null : StudyDoc.text(name, t);
    case 'txt' ||
        'md' ||
        'csv' ||
        'tex' ||
        'py' ||
        'java' ||
        'c' ||
        'cpp' ||
        'h' ||
        'js' ||
        'ts' ||
        'sql' ||
        'r' ||
        'm':
      return StudyDoc.text(name, utf8.decode(bytes, allowMalformed: true));
    case 'html' || 'htm':
      return StudyDoc.text(name, htmlToText(utf8.decode(bytes, allowMalformed: true)));
    default:
      return null;
  }
}

String _xmlText(String xml, String tag) {
  final out = StringBuffer();
  // Paragraph ends become new lines, so the text keeps its shape.
  for (final m in RegExp('<$tag(?:\\s[^>]*)?>([^<]*)</$tag>|</a:p>|</w:p>').allMatches(xml)) {
    final t = m.group(1);
    if (t == null) {
      out.write('\n');
    } else {
      out.write(_unescape(t));
    }
  }
  return out.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// Text of each slide, in order, with slide numbers.
String? pptxText(Uint8List bytes) {
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    final slides = <int, String>{};
    final notes = <int, String>{};
    for (final f in zip.files) {
      final s = RegExp(r'^ppt/slides/slide(\d+)\.xml$').firstMatch(f.name);
      final n = RegExp(r'^ppt/notesSlides/notesSlide(\d+)\.xml$').firstMatch(f.name);
      if (s != null) slides[int.parse(s.group(1)!)] = _xmlText(utf8.decode(f.content, allowMalformed: true), 'a:t');
      if (n != null) notes[int.parse(n.group(1)!)] = _xmlText(utf8.decode(f.content, allowMalformed: true), 'a:t');
    }
    if (slides.isEmpty) return null;
    final keys = slides.keys.toList()..sort();
    return [
      for (final k in keys)
        [
          '--- Slide $k ---',
          slides[k]!,
          if ((notes[k] ?? '').replaceAll(RegExp(r'\d'), '').trim().isNotEmpty) 'Speaker notes: ${notes[k]}',
        ].join('\n'),
    ].join('\n\n');
  } catch (_) {
    return null;
  }
}

String? docxText(Uint8List bytes) {
  try {
    final doc = ZipDecoder().decodeBytes(bytes).find('word/document.xml');
    if (doc == null) return null;
    return _xmlText(utf8.decode(doc.content, allowMalformed: true), 'w:t');
  } catch (_) {
    return null;
  }
}

/// Keeps what fits under [maxBytes], in the student's chosen order, and
/// says what was left out.
({List<StudyDoc> kept, List<String> skipped}) fitDocs(List<StudyDoc> docs, int maxBytes) {
  final kept = <StudyDoc>[];
  final skipped = <String>[];
  var total = 0;
  for (final d in docs) {
    if (total + d.size > maxBytes) {
      skipped.add(d.name);
    } else {
      kept.add(d);
      total += d.size;
    }
  }
  return (kept: kept, skipped: skipped);
}

/// The study instructions given to whichever AI the student picked.
String studyPrompt(StudyTarget target, {required List<String> materialNames, DateTime? now}) {
  final when = target.date == null
      ? ''
      : () {
          final days = target.date!.difference(now ?? DateTime.now()).inDays;
          return ' It is on ${target.date!.day}/${target.date!.month}/${target.date!.year}'
              '${days >= 0 ? ' (in $days day${days == 1 ? '' : 's'})' : ''}.';
        }();
  return '''
I'm a Heriot-Watt University student preparing for: ${target.label}.$when

I've attached my course materials${materialNames.isEmpty ? '' : ': ${materialNames.join(', ')}'}. Please be my study partner for this exam, working only from these materials unless I ask otherwise.

Start by:
1. Giving me a short overview of the main topics these materials cover, roughly in order of how much weight they get.
2. Suggesting a study plan for the time I have left.
3. Asking me which topic I'd like to start with.

Then, as we go: explain things clearly with examples, quiz me with exam-style questions (one at a time, and wait for my answer before marking it), tell me what I got wrong and why, and point me to the slide, page or section of the materials each answer comes from. If something isn't covered in the materials, say so.'''
      .trim();
}
