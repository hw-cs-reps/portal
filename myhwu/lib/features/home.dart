import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../core/platform.dart';
import '../data/models.dart';
import '../data/timetable.dart';
import '../services/portal_service.dart';
import '../widgets/announcement_carousel.dart';
import '../widgets/common.dart';
import 'search.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _greeting(DateTime now) {
    if (now.hour < 12) return 'Good morning';
    if (now.hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final week = state.teachingWeek(now);
    final due = state.upcoming.where((a) => !a.submitted).take(3).toList();
    final expired = [
      for (final s in PortalService.values)
        if (state.status(s) == ConnectionStatus.expired) s,
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('MyHWU'),
        actions: [
          // Pull-to-refresh needs a touch screen; computers get a button.
          if (Device.isDesktop)
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                state.refreshCanvas();
                state.syncTimetable(force: true);
              },
            ),
          IconButton(
            tooltip: 'Announcements',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => context.go('/more/announcements'),
          ),
        ],
      ),
      body: PageList(
        onRefresh: state.refreshCanvas,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.greetingName.isEmpty ? _greeting(now) : '${_greeting(now)}, ${state.greetingName}',
                      style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(state.campusName, style: text.bodyMedium),
                  ],
                ),
              ),
              if (week != null) StatusChip(week, strong: true),
            ],
          ),
          const HomeSearchBar(),
          // Things that need the student to act come before anything to read.
          for (final s in expired)
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: ListTile(
                leading: const Icon(Icons.lock_clock_outlined),
                title: Text('${s.title} sign-in expired'),
                trailing: TextButton(onPressed: () => context.push('/signin/${s.name}'), child: const Text('Sign in')),
              ),
            ),
          if (state.status(PortalService.canvas) == ConnectionStatus.signedOut)
            HeroCard(
              eyebrow: 'GET MORE FROM MYHWU',
              title: 'Sign in to Canvas',
              subtitle: 'See deadlines, marks and course announcements here.',
              onTap: () => context.push('/signin/canvas'),
            ),
          const _Announcements(),
          const SectionHeader('Shortcuts'),
          _Shortcuts(),
          if (state.nextClass(now) case final next?) _NextClassCard(next, now: now),
          if (_todayLine(state, now) case final line?)
            Row(
              children: [
                const Icon(Icons.today_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(line)),
              ],
            ),
          if (state.status(PortalService.canvas) != ConnectionStatus.signedOut) ...[
            SectionHeader('Due soon', action: 'View all', onAction: () => context.go('/canvas/assignments')),
            if (state.canvasLoading && due.isEmpty) const LinearProgressIndicator(),
            if (!state.canvasLoading && due.isEmpty) const Note('Nothing due. Enjoy it.'),
            for (final a in due)
              RowTile(
                title: a.name,
                subtitle: '${state.courseById(a.courseId)?.name ?? 'Canvas'} · ${formatDue(a.dueAt)}',
                icon: Icons.assignment_outlined,
                trailing: a.isOverdue() ? const StatusChip('Overdue', warning: true) : null,
                onTap: () => openUrl(context, a.url),
              ),
          ],
        ],
      ),
    );
  }
}

/// "2 more classes today · free 12:00–14:00", or null when nothing is left.
String? _todayLine(AppState state, DateTime now) {
  final today = state.sessionsOn(now).where((s) => !s.nonTeaching).toList();
  if (today.isEmpty) return null;
  final left = today.where((s) => s.start.isAfter(now)).length;
  final gaps = freeGaps(today).where((g) => g.end.isAfter(now)).toList();
  final parts = [
    left == 0 ? 'No more classes today' : '$left more ${left == 1 ? 'class' : 'classes'} today',
    if (gaps.isNotEmpty) 'free ${hm(gaps.first.start.isBefore(now) ? now : gaps.first.start)}–${hm(gaps.first.end)}',
  ];
  return parts.join(' · ');
}

class _NextClassCard extends StatelessWidget {
  const _NextClassCard(this.session, {required this.now});

  final ClassSession session;
  final DateTime now;

  String get _when {
    final s = session;
    if (!s.start.isAfter(now)) return 'NOW · UNTIL ${hm(s.end)}';
    final mins = s.start.difference(now).inMinutes;
    if (mins < 60) return 'NEXT CLASS · IN ${mins < 1 ? 1 : mins} MIN';
    final sameDay = s.start.year == now.year && s.start.month == now.month && s.start.day == now.day;
    if (sameDay) return 'NEXT CLASS · TODAY ${hm(s.start)}';
    return 'NEXT CLASS · ${formatDue(s.start, now: now).toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final s = session;
    return HeroCard(
      eyebrow: _when,
      title: s.title,
      subtitle: [s.timeRange, if (s.where.isNotEmpty) s.where].join(' · '),
      onTap: () => context.go('/schedule'),
    );
  }
}

class _Shortcuts extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final items = <(String, IconData, VoidCallback)>[
      ('Timetable', Icons.calendar_month_outlined, () => context.go('/schedule')),
      ('Canvas', Icons.school_outlined, () => context.go('/canvas')),
      (
        'Outlook',
        Icons.mail_outline,
        () => openAppOrWeb(context, app: 'ms-outlook://', web: 'https://outlook.office.com/mail/'),
      ),
      ('Quick links', Icons.link, () => context.go('/more/links')),
    ];
    return Column(
      children: [
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // Four across on most phones; fewer, wider tiles on small screens
          // or with large text, so labels never get cut off.
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 96 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
            mainAxisExtent: 76 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          children: [
            for (final (label, icon, onTap) in items)
              Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (state.pinnedLinks.isNotEmpty)
          ContentBuilder<List<LinkGroup>>(
            load: state.content.linkGroups,
            builder: (context, groups) {
              final all = [for (final g in groups) ...g.links];
              final pinned = [for (final url in state.pinnedLinks) ...all.where((l) => l.url == url).take(1)];
              return Column(
                children: [
                  for (final l in pinned)
                    Padding(padding: const EdgeInsets.only(top: 8), child: LinkTile(l, pinned: true)),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _Announcements extends StatelessWidget {
  const _Announcements();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ContentBuilder<List<Announcement>>(
      load: state.content.announcements,
      builder: (context, repo) {
        final all = [...repo, ...state.canvasAnnouncements]..sort((a, b) => b.date.compareTo(a.date));
        if (all.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader('Announcements', action: 'View all', onAction: () => context.go('/more/announcements')),
            // The five newest: enough to catch up, few enough to remember.
            AnnouncementCarousel(items: all.take(5).toList()),
          ],
        );
      },
    );
  }
}
