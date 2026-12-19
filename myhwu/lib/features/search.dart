import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../data/models.dart';
import '../data/timetable.dart';
import '../services/canvas_api.dart';
import '../widgets/announcement_sheet.dart';
import '../widgets/common.dart';
import 'schedule.dart' show showClassDetails;

enum SearchKind {
  page('Go to'),
  classSession('Classes'),
  assignment('Assignments'),
  course('Courses'),
  mark('Marks'),
  announcement('Announcements'),
  link('Links'),
  guide('Guides'),
  contact('Contacts');

  const SearchKind(this.heading);

  final String heading;
}

class SearchHit {
  const SearchHit({
    required this.kind,
    required this.title,
    required this.icon,
    this.subtitle = '',
    this.keywords = '',
    this.route,
    this.url,
    this.email,
    this.announcement,
    this.session,
  });

  final SearchKind kind;
  final String title;
  final String subtitle;
  final IconData icon;

  /// Extra words it should be found by, not shown.
  final String keywords;

  // What opening it does; exactly one is set.
  final String? route;
  final String? url;
  final String? email;
  final Announcement? announcement;
  final ClassSession? session;
}

/// The app's own screens and settings, so "reminders" or "chatgpt" finds
/// where to change them.
const appPages = [
  SearchHit(
    kind: SearchKind.page,
    title: 'Timetable',
    icon: Icons.calendar_month_outlined,
    route: '/schedule',
    keywords: 'schedule classes week lectures',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Group filters',
    subtitle: 'Timetable',
    icon: Icons.filter_list,
    route: '/schedule',
    keywords: 'lab tutorial group',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Assignments',
    subtitle: 'Canvas',
    icon: Icons.assignment_outlined,
    route: '/canvas/assignments',
    keywords: 'deadlines due coursework homework',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Grades',
    subtitle: 'Canvas',
    icon: Icons.grade_outlined,
    route: '/canvas/grades',
    keywords: 'marks results scores feedback what do i need',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Announcements',
    icon: Icons.campaign_outlined,
    route: '/more/announcements',
    keywords: 'news notices',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Exams',
    icon: Icons.event_note_outlined,
    route: '/more/exams',
    keywords: 'exam timetable diet resit',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Study helper',
    subtitle: 'Revise with AI',
    icon: Icons.auto_awesome_outlined,
    route: '/more/study',
    keywords: 'ai claude chatgpt gemini copilot revise revision exam study',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Quick links',
    icon: Icons.link,
    route: '/more/links',
    keywords: 'websites portals',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Microsoft 365',
    icon: Icons.mail_outline,
    route: '/more/m365',
    keywords: 'outlook email teams onedrive office',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'MACS',
    icon: Icons.computer_outlined,
    route: '/more/macs',
    keywords: 'linux lab computers ssh',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Contacts',
    icon: Icons.contact_mail_outlined,
    route: '/more/contacts',
    keywords: 'help support email',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Campus life',
    icon: Icons.location_city_outlined,
    route: '/more/campus',
    keywords: 'clubs societies food',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Resources',
    icon: Icons.menu_book_outlined,
    route: '/more/resources',
    keywords: 'library guides',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Reminders',
    subtitle: 'Settings',
    icon: Icons.notifications_active_outlined,
    route: '/more/profile',
    keywords: 'notifications class deadline alerts marks',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Add timetable to my calendar',
    subtitle: 'Settings',
    icon: Icons.event_available_outlined,
    route: '/more/profile',
    keywords: 'google calendar apple calendar export sync',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'Settings',
    icon: Icons.settings_outlined,
    route: '/more/profile',
    keywords: 'profile theme dark mode accounts sign out erase privacy',
  ),
  SearchHit(
    kind: SearchKind.page,
    title: 'About & contribute',
    icon: Icons.info_outline,
    route: '/more/about',
    keywords: 'github licence version',
  ),
];

/// Everything to search, gathered from what's already on the phone.
List<SearchHit> searchIndex(
  AppState state, {
  List<LinkGroup> links = const [],
  List<Guide> guides = const [],
  List<Contact> contacts = const [],
  List<Announcement> news = const [],
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  String course(String id) => state.courseById(id)?.name ?? 'Canvas';

  // One result per class (the next time it's on), not one per week.
  final classes = <String, ClassSession>{};
  for (final s in state.mySessions) {
    if (s.nonTeaching || !s.end.isAfter(at)) continue;
    final key = '${s.courseCode}|${s.type}|${s.group}';
    final seen = classes[key];
    if (seen == null || s.start.isBefore(seen.start)) classes[key] = s;
  }

  return [
    ...appPages,
    for (final s in classes.values)
      SearchHit(
        kind: SearchKind.classSession,
        title: s.title,
        subtitle: [
          if (s.type.isNotEmpty) s.type,
          if (s.group.isNotEmpty) s.group,
          'Next ${formatDue(s.start, now: at)}',
        ].join(' · '),
        keywords: '${s.courseCode} ${s.courseName} ${s.where} ${s.staff}',
        icon: Icons.class_outlined,
        session: s,
      ),
    for (final a in state.upcoming)
      SearchHit(
        kind: SearchKind.assignment,
        title: a.name,
        subtitle: '${course(a.courseId)} · ${a.submitted ? 'Submitted' : formatDue(a.dueAt, now: at)}',
        keywords: state.courseById(a.courseId)?.code ?? '',
        icon: Icons.assignment_outlined,
        url: a.url,
      ),
    for (final c in state.courses)
      SearchHit(
        kind: SearchKind.course,
        title: c.name,
        subtitle: c.code,
        icon: Icons.school_outlined,
        route: '/canvas/course/${c.id}',
        keywords: 'materials files modules slides',
      ),
    for (final e in state.gradeGroups.entries)
      for (final g in e.value)
        for (final CanvasGrade i in g.items)
          if (i.isGraded)
            SearchHit(
              kind: SearchKind.mark,
              title: i.name,
              subtitle: [course(e.key), g.name, if (!state.hideGrades) i.display].join(' · '),
              icon: Icons.grade_outlined,
              route: '/canvas/course/${e.key}',
            ),
    for (final a in [...news, ...state.canvasAnnouncements])
      SearchHit(
        kind: SearchKind.announcement,
        title: a.title,
        subtitle: '${a.source} · ${timeAgo(a.date)}',
        keywords: a.body,
        icon: Icons.campaign_outlined,
        announcement: a,
      ),
    for (final g in links)
      for (final l in g.links)
        SearchHit(
          kind: SearchKind.link,
          title: l.title,
          subtitle: l.note ?? g.title,
          keywords: '${g.title} ${l.url}',
          icon: Icons.link,
          url: l.url,
        ),
    for (final g in guides)
      SearchHit(
        kind: SearchKind.guide,
        title: g.title,
        subtitle: g.summary,
        icon: Icons.menu_book_outlined,
        route: '/more/guide/${g.id}',
      ),
    for (final c in contacts)
      SearchHit(
        kind: SearchKind.contact,
        title: c.name,
        subtitle: c.email,
        icon: Icons.contact_mail_outlined,
        email: c.email,
      ),
  ];
}

/// Hits matching every word of [query], best first: titles that start with
/// it, then titles with a word starting with it, then matches anywhere.
List<SearchHit> runSearch(List<SearchHit> index, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final q = words.join(' ');
  final scored = <(int, int, SearchHit)>[];
  for (var n = 0; n < index.length; n++) {
    final h = index[n];
    final title = h.title.toLowerCase();
    final all = '$title ${h.subtitle} ${h.keywords}'.toLowerCase();
    if (!words.every(all.contains)) continue;
    final titleWords = title.split(RegExp(r'[^a-z0-9]+'));
    final score = title.startsWith(q)
        ? 3
        : words.every((w) => titleWords.any((t) => t.startsWith(w)))
        ? 2
        : words.every(title.contains)
        ? 1
        : 0;
    scored.add((score, n, h));
  }
  scored.sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : a.$2 - b.$2);
  return [for (final s in scored) s.$3];
}

/// Opens the search screen (also Ctrl+K or / on a keyboard).
Future<void> openSearch(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen()));

/// The search field on Home. A button that looks like a search box: typing
/// happens on [SearchScreen], full screen, so the keyboard never covers the
/// results on a small phone.
class HomeSearchBar extends StatelessWidget {
  const HomeSearchBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Search MyHWU',
      excludeSemantics: true,
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openSearch(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.search, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Search classes, deadlines, marks, links…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  List<SearchHit>? _index;
  static const _recentKey = 'recentSearches';

  @override
  void initState() {
    super.initState();
    _build();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _build() async {
    final state = AppScope.read(context);
    final c = state.content;
    Future<List<T>> safe<T>(Future<List<T>> f) => f.catchError((_) => <T>[]);
    final (links, guides, contacts, news) = await (
      safe(c.linkGroups()),
      safe(c.guides()),
      safe(c.contacts()),
      safe(c.announcements()),
    ).wait;
    if (!mounted) return;
    setState(() => _index = searchIndex(state, links: links, guides: guides, contacts: contacts, news: news));
  }

  List<String> get _recent => AppScope.read(context).prefs.getStringList(_recentKey) ?? const [];

  void _remember(String q) {
    final t = q.trim();
    if (t.length < 2) return;
    AppScope.read(context).prefs.setStringList(_recentKey, [t, ..._recent.where((r) => r != t)].take(6).toList());
  }

  Future<void> _open(SearchHit h) async {
    _remember(_q.text);
    final router = GoRouter.of(context);
    if (h.session != null) {
      showClassDetails(context, h.session!);
    } else if (h.announcement != null) {
      await showAnnouncement(context, h.announcement!);
    } else if (h.url != null) {
      await openUrl(context, h.url!);
    } else if (h.email != null) {
      await emailTo(context, h.email!);
    } else if (h.route != null) {
      Navigator.of(context).pop();
      router.go(h.route!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim();
    final hits = _index == null ? const <SearchHit>[] : runSearch(_index!, q);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _q,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (v) {
            _remember(v);
            if (hits.isNotEmpty) _open(hits.first);
          },
          decoration: const InputDecoration(hintText: 'Search MyHWU', border: InputBorder.none, filled: false),
        ),
        actions: [if (q.isNotEmpty) IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: _q.clear)],
      ),
      body: _index == null
          ? const Center(child: CircularProgressIndicator())
          : q.isEmpty
          ? _suggestions()
          : hits.isEmpty
          ? EmptyState(
              icon: Icons.search_off,
              title: 'Nothing found for "$q"',
              message: 'Try a course code, a class, an assignment, or a setting like "reminders".',
            )
          : _results(hits),
    );
  }

  Widget _suggestions() {
    final recent = _recent;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (recent.isNotEmpty) ...[
          SectionHeader(
            'Recent',
            action: 'Clear',
            onAction: () {
              AppScope.read(context).prefs.remove(_recentKey);
              setState(() {});
            },
          ),
          for (final r in recent)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: Text(r),
              onTap: () => _q.text = r,
            ),
          const SizedBox(height: 8),
        ],
        const SectionHeader('Try'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in ['Grades', 'Due this week', 'Study helper', 'Library', 'Reminders', 'Outlook'])
              ActionChip(label: Text(s), onPressed: () => _q.text = s == 'Due this week' ? 'due' : s),
          ],
        ),
      ],
    );
  }

  Widget _results(List<SearchHit> hits) {
    // Group by kind, keeping the best match's group first.
    final groups = <SearchKind, List<SearchHit>>{};
    for (final h in hits) {
      groups.putIfAbsent(h.kind, () => []).add(h);
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        for (final e in groups.entries) ...[
          SectionHeader(e.key.heading),
          for (final h in e.value.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: RowTile(
                title: h.title,
                subtitle: h.subtitle.isEmpty ? null : h.subtitle,
                icon: h.icon,
                onTap: () => _open(h),
              ),
            ),
          if (e.value.length > 8) Note('${e.value.length - 8} more. Type more to narrow it down.'),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
