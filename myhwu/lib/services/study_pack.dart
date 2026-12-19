import 'canvas_api.dart';
import 'materials.dart';

/// What one piece of a study pack is.
enum PartKind {
  slides('PowerPoint'),
  file('File'),
  text('Text'),
  link('Link');

  const PartKind(this.label);
  final String label;
}

/// PowerPoint and similar slide formats, readable or not.
bool isSlides(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return const {'ppt', 'pptx', 'pptm', 'pps', 'ppsx', 'pot', 'potx', 'odp', 'key'}.contains(ext);
}

/// One thing that goes into the study pack: a course file, some text from
/// Canvas (a page, quiz, assignment or discussion), or a link.
class PackPart {
  const PackPart._({
    required this.kind,
    required this.title,
    required this.from,
    required this.courseId,
    this.fileId,
    this.url,
    this.text,
    this.load,
  });

  factory PackPart.file({
    required String courseId,
    required String fileId,
    required String name,
    required String from,
  }) => PackPart._(
    kind: isSlides(name) ? PartKind.slides : PartKind.file,
    title: name,
    from: from,
    courseId: courseId,
    fileId: fileId,
  );

  factory PackPart.text({
    required String courseId,
    required String title,
    required String from,
    String? text,
    Future<String> Function()? load,
  }) => PackPart._(kind: PartKind.text, title: title, from: from, courseId: courseId, text: text, load: load);

  factory PackPart.link({required String courseId, required String title, required String url, required String from}) =>
      PackPart._(kind: PartKind.link, title: title, from: from, courseId: courseId, url: url);

  final PartKind kind;
  final String title;

  /// Where it was found, e.g. "Week 3" or "Week 3 › Extra reading".
  final String from;
  final String courseId;
  final String? fileId;
  final String? url;

  /// Text already fetched (pages), or how to fetch it (quizzes...).
  final String? text;
  final Future<String> Function()? load;

  String get key => switch (kind) {
    PartKind.slides || PartKind.file => 'file:$courseId/$fileId',
    PartKind.link => 'link:$url',
    PartKind.text => 'text:$courseId/$from/$title',
  };
}

/// A module item the student picked, with where it sits.
typedef PickedItem = ({String courseId, String module, ModuleItem item});

/// Works out everything that goes in the pack, before downloading anything,
/// so the student can see every PowerPoint and link first. Pages are opened
/// to find the slides and links written into them. Nothing is dropped: a
/// page that can't be opened is still listed, by its Canvas address.
Future<List<PackPart>> scanPack(CanvasApi api, List<PickedItem> items, {void Function(String)? progress}) async {
  final parts = <PackPart>[];
  final seen = <String>{};
  void add(PackPart p) {
    if (seen.add(p.key)) parts.add(p);
  }

  for (var n = 0; n < items.length; n++) {
    final (:courseId, :module, :item) = items[n];
    progress?.call('Looking through ${item.title} (${n + 1} of ${items.length})…');
    switch (item.studyKind) {
      case StudyKind.file:
        add(PackPart.file(courseId: courseId, fileId: item.contentId!, name: item.title, from: module));
      case StudyKind.page:
        try {
          final p = await api.page(courseId, item.pageUrl!);
          final from = '$module › ${p.title}';
          if (p.text.trim().isNotEmpty) {
            add(PackPart.text(courseId: courseId, title: p.title, from: module, text: p.text));
          }
          for (final id in p.fileIds) {
            String name;
            try {
              name = (await api.file(courseId, id)).name;
            } on CanvasSessionExpired {
              rethrow;
            } catch (_) {
              name = 'File $id';
            }
            add(PackPart.file(courseId: courseId, fileId: id, name: name, from: from));
          }
          for (final l in p.links) {
            add(PackPart.link(courseId: courseId, title: l.title, url: l.url, from: from));
          }
        } on CanvasSessionExpired {
          rethrow;
        } catch (_) {
          // Keep it in the pack as a link rather than leave it out.
          add(PackPart.link(courseId: courseId, title: item.title, url: item.openUrl ?? '', from: module));
        }
      case StudyKind.quiz:
        add(
          PackPart.text(
            courseId: courseId,
            title: 'Quiz - ${item.title}',
            from: module,
            load: () => api.quizInfo(courseId, item.contentId!),
          ),
        );
        if (item.openUrl != null) {
          add(PackPart.link(courseId: courseId, title: 'Quiz: ${item.title}', url: item.openUrl!, from: module));
        }
      case StudyKind.assignment:
        add(
          PackPart.text(
            courseId: courseId,
            title: item.title,
            from: module,
            load: () => api.assignmentInfo(courseId, item.contentId!),
          ),
        );
      case StudyKind.discussion:
        add(
          PackPart.text(
            courseId: courseId,
            title: item.title,
            from: module,
            load: () => api.discussionInfo(courseId, item.contentId!),
          ),
        );
      case StudyKind.link:
        add(PackPart.link(courseId: courseId, title: item.title, url: item.openUrl ?? '', from: module));
      case null:
        break;
    }
  }
  return parts;
}

/// The name of the links file in every study pack.
const revisionLinksName = 'Revision links.txt';

/// Revision links.txt: every link in the pack, grouped by where it was found.
String revisionLinks(List<PackPart> parts, {Map<String, String> courseNames = const {}}) {
  final links = parts.where((p) => p.kind == PartKind.link).toList();
  final b = StringBuffer()
    ..writeln('Revision links')
    ..writeln()
    ..writeln(
      'Links from the course materials: quizzes, videos, forms and other sites. '
      'MyHWU can\'t open these for the AI, so they\'re listed here. Open them yourself, '
      'and use their titles as a guide to the topics. If any are practice quizzes, the AI '
      'can write practice questions on the same topics.',
    );
  String? lastGroup;
  for (final l in links) {
    final course = courseNames[l.courseId];
    final group = [if (course != null && course.isNotEmpty) course, l.from].join(' › ');
    if (group != lastGroup) {
      b
        ..writeln()
        ..writeln(group);
      lastGroup = group;
    }
    b.writeln('- ${l.title}${l.url == null || l.url!.isEmpty ? '' : '\n  ${l.url}'}');
  }
  return b.toString();
}
