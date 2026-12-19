// Plain data classes for the community content files in assets/content/.

class LinkItem {
  const LinkItem({required this.title, required this.url, this.note, this.campus, this.group = ''});

  final String title;
  final String url;
  final String? note;
  final String? campus;
  final String group;

  factory LinkItem.fromJson(Map<String, dynamic> j, String group) => LinkItem(
    title: j['title'] as String,
    url: j['url'] as String,
    note: j['note'] as String?,
    campus: j['campus'] as String?,
    group: group,
  );

  /// What to show under the title: the note, or the address without https://.
  String get subtitle => note ?? url.replaceFirst(RegExp(r'^https?://(www\.)?'), '').replaceFirst(RegExp(r'/$'), '');
}

class LinkGroup {
  const LinkGroup({required this.id, required this.title, required this.links});

  final String id;
  final String title;
  final List<LinkItem> links;

  factory LinkGroup.fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String;
    return LinkGroup(
      id: id,
      title: j['title'] as String,
      links: [for (final l in j['links'] as List) LinkItem.fromJson(l as Map<String, dynamic>, id)],
    );
  }
}

class Contact {
  const Contact({required this.name, required this.email});

  final String name;
  final String email;

  factory Contact.fromJson(Map<String, dynamic> j) => Contact(name: j['name'] as String, email: j['email'] as String);
}

class Semester {
  const Semester({required this.name, required this.start, this.weeks = 15});

  final String name;
  final DateTime start;
  final int weeks;

  factory Semester.fromJson(Map<String, dynamic> j) => Semester(
    name: j['name'] as String,
    start: DateTime.parse(j['start'] as String),
    weeks: (j['weeks'] as num?)?.toInt() ?? 15,
  );
}

class Campus {
  const Campus({required this.id, required this.name, this.semesters = const []});

  final String id;
  final String name;
  final List<Semester> semesters;

  factory Campus.fromJson(Map<String, dynamic> j) => Campus(
    id: j['id'] as String,
    name: j['name'] as String,
    semesters: [for (final s in (j['semesters'] as List? ?? const [])) Semester.fromJson(s as Map<String, dynamic>)],
  );
}

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.date,
    required this.source,
    this.campus,
    this.url,
    this.courseId,
  });

  final String id;
  final String title;
  final String body;
  final DateTime date;

  /// The Canvas course it was posted in; null for MyHWU posts.
  final String? courseId;

  /// 'MyHWU' for posts from the repo, or a Canvas course name.
  final String source;
  final String? campus;
  final String? url;

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
    id: j['id'] as String,
    title: j['title'] as String,
    body: j['body'] as String,
    date: DateTime.parse(j['date'] as String),
    source: 'MyHWU',
    campus: j['campus'] as String?,
    url: j['url'] as String?,
  );
}

class MacsHost {
  const MacsHost({required this.name, required this.internalOnly});

  final String name;
  final bool internalOnly;
}

class MacsInfo {
  const MacsInfo({
    required this.gatewayHost,
    required this.gatewayPort,
    required this.jumpTarget,
    required this.hosts,
    required this.notes,
  });

  final String gatewayHost;
  final int gatewayPort;
  final String jumpTarget;
  final List<MacsHost> hosts;
  final String notes;

  factory MacsInfo.fromJson(Map<String, dynamic> j) {
    final gw = j['gateway'] as Map<String, dynamic>;
    return MacsInfo(
      gatewayHost: gw['host'] as String,
      gatewayPort: (gw['port'] as num).toInt(),
      jumpTarget: j['jumpTarget'] as String,
      hosts: [
        for (final h in j['hosts'] as List)
          MacsHost(name: h['name'] as String, internalOnly: h['internalOnly'] as bool? ?? false),
      ],
      notes: j['notes'] as String? ?? '',
    );
  }

  String jumpCommand(String user) {
    final u = user.trim().isEmpty ? '<username>' : user.trim();
    return 'ssh -J $u@$gatewayHost:$gatewayPort $u@$jumpTarget';
  }
}

class GuideVariant {
  const GuideVariant({required this.label, required this.code});

  final String label;
  final String code;
}

class GuideStep {
  const GuideStep({required this.title, required this.body});

  final String title;
  final String body;
}

class Guide {
  const Guide({
    required this.id,
    required this.title,
    required this.summary,
    this.author,
    this.testedOn,
    this.variants = const [],
    this.steps = const [],
  });

  final String id;
  final String title;
  final String summary;
  final String? author;
  final String? testedOn;
  final List<GuideVariant> variants;
  final List<GuideStep> steps;

  factory Guide.fromJson(Map<String, dynamic> j) => Guide(
    id: j['id'] as String,
    title: j['title'] as String,
    summary: j['summary'] as String,
    author: j['author'] as String?,
    testedOn: j['testedOn'] as String?,
    variants: [
      for (final v in (j['variants'] as List? ?? const []))
        GuideVariant(label: v['label'] as String, code: v['code'] as String),
    ],
    steps: [
      for (final s in (j['steps'] as List? ?? const []))
        GuideStep(title: s['title'] as String, body: s['body'] as String),
    ],
  );
}
