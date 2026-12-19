import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../core/theme.dart';
import '../data/timetable.dart';
import '../services/portal_service.dart';
import '../services/reminders.dart';
import '../widgets/common.dart';

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

DateTime mondayOf(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));
String shortDate(DateTime d) => '${d.day} ${_months[d.month - 1]}';

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  DateTime _week = mondayOf(DateTime.now());

  @override
  void initState() {
    super.initState();
    // Picks up timetable changes when the tab is opened (at most twice a day).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).syncTimetable();
    });
  }

  void _shiftWeek(int weeks) => setState(() => _week = DateTime(_week.year, _week.month, _week.day + 7 * weeks));

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final status = state.status(PortalService.timetable);
    final hasData = state.sessions.isNotEmpty;
    final thisWeek = mondayOf(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Timetable'),
        actions: [
          if (_week != thisWeek)
            TextButton(
              onPressed: () => setState(() => _week = thisWeek),
              style: TextButton.styleFrom(foregroundColor: Theme.of(context).appBarTheme.foregroundColor),
              child: const Text('Today'),
            ),
          if (status != ConnectionStatus.signedOut)
            state.timetableSyncing
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : IconButton(
                    tooltip: 'Sync timetable',
                    icon: const Icon(Icons.sync),
                    onPressed: () => state.syncTimetable(force: true),
                  ),
        ],
      ),
      body: PageList(
        onRefresh: status == ConnectionStatus.signedOut ? null : () => state.syncTimetable(force: true),
        children: [
          if (status == ConnectionStatus.signedOut && !hasData)
            EmptyState(
              icon: Icons.calendar_month_outlined,
              title: 'Sign in to see your timetable',
              message:
                  'Sign in to Timetable Explorer with your university account. '
                  'MyHWU never sees your password.',
              action: 'Sign in',
              onAction: () => context.push('/signin/timetable'),
            ),
          if (status == ConnectionStatus.expired)
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: ListTile(
                leading: const Icon(Icons.lock_clock_outlined),
                title: const Text('Timetable sign-in expired'),
                subtitle: const Text('Showing your saved timetable. Sign in to update it.'),
                trailing: TextButton(onPressed: () => context.push('/signin/timetable'), child: const Text('Sign in')),
              ),
            ),
          if (state.timetableError != null) Note(state.timetableError!),
          if (hasData) ...[
            const ReminderPrompt(),
            if (state.courseGroups.isNotEmpty && state.groupsChosen == 0)
              Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: const Text('Choose your groups'),
                  subtitle: const Text(
                    'Some courses run classes for several groups. Pick yours so your '
                    'timetable has no clashes and you only get reminders for your own classes.',
                  ),
                  onTap: () => showGroupFilters(context),
                ),
              ),
            if (state.courseGroups.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => showGroupFilters(context),
                  icon: const Icon(Icons.filter_list),
                  label: Text(state.groupsChosen == 0 ? 'Group filters' : 'Group filters (${state.groupsChosen})'),
                ),
              ),
            _WeekBar(week: _week, onPrev: () => _shiftWeek(-1), onNext: () => _shiftWeek(1)),
            ..._weekDays(state),
            if (state.timetableSynced != null)
              Note(
                'Synced ${timeAgo(state.timetableSynced!)} from Timetable Explorer. '
                'Times are campus times.',
              ),
            OutlinedButton.icon(
              onPressed: () => context.push('/browse/timetable'),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open Timetable Explorer'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _weekDays(AppState state) {
    final out = <Widget>[];
    var any = false;
    for (var i = 0; i < 7; i++) {
      final day = DateTime(_week.year, _week.month, _week.day + i);
      final classes = state.sessionsOn(day);
      if (i >= 5 && classes.isEmpty) continue; // Hide empty weekends.
      any = any || classes.isNotEmpty;
      out.add(_DaySection(day: day, classes: classes));
    }
    if (!any) {
      out
        ..clear()
        ..add(const Note('No classes this week.'));
    }
    return out;
  }
}

class _WeekBar extends StatelessWidget {
  const _WeekBar({required this.week, required this.onPrev, required this.onNext});

  final DateTime week;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final sunday = DateTime(week.year, week.month, week.day + 6);
    return Row(
      children: [
        IconButton(tooltip: 'Previous week', onPressed: onPrev, icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: Text(
            '${shortDate(week)} – ${shortDate(sunday)}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(tooltip: 'Next week', onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      ],
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({required this.day, required this.classes});

  final DateTime day;
  final List<ClassSession> classes;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isToday = day.year == now.year && day.month == now.month && day.day == now.day;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: Row(
            children: [
              Text(
                '${_days[day.weekday - 1]} ${shortDate(day)}',
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (isToday) ...[const SizedBox(width: 8), const StatusChip('Today', strong: true)],
            ],
          ),
        ),
        if (classes.isEmpty) const Note('No classes'),
        ..._withGaps(classes),
      ],
    );
  }
}

/// The day's classes with their free gaps in between.
List<Widget> _withGaps(List<ClassSession> classes) {
  final gaps = {for (final g in freeGaps(classes)) g.end: g};
  return [
    for (final c in classes) ...[
      if (gaps[c.start] case final g?) _GapRow(g),
      Padding(padding: const EdgeInsets.only(bottom: 8), child: ClassTile(c)),
    ],
  ];
}

class _GapRow extends StatelessWidget {
  const _GapRow(this.gap);

  final FreeGap gap;

  @override
  Widget build(BuildContext context) {
    final colour = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(
        children: [
          Icon(Icons.free_breakfast_outlined, size: 16, color: colour),
          const SizedBox(width: 8),
          Expanded(child: Note('Free ${hm(gap.start)}–${hm(gap.end)} · ${durationLabel(gap.length)}')),
        ],
      ),
    );
  }
}

/// Directions to a class's building in the phone's maps app.
Future<void> openDirections(BuildContext context, ClassSession s) {
  final campus = AppScope.read(context).campus?.name ?? '';
  final place = [
    if (s.building.isNotEmpty) s.building else s.room,
    'Heriot-Watt University',
    campus,
  ].where((x) => x.isNotEmpty).join(', ');
  return openUrl(context, 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(place)}');
}

void showClassDetails(BuildContext context, ClassSession s) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                if (s.courseCode.isNotEmpty) s.courseCode,
                if (s.type.isNotEmpty) s.type,
                if (s.group.isNotEmpty) s.group,
              ].join(' · '),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text('${_days[s.start.weekday - 1]} ${shortDate(s.start)}, ${s.timeRange}'),
              subtitle: s.weekLabel.isEmpty ? null : Text(s.weekLabel),
            ),
            if (s.where.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined),
                title: Text(s.where),
              ),
            if (s.staff.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(s.staff),
              ),
            if (s.where.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => openDirections(context, s),
                icon: const Icon(Icons.directions),
                label: const Text('Directions'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class ClassTile extends StatelessWidget {
  const ClassTile(this.session, {super.key});

  final ClassSession session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final now = DateTime.now();
    final happening = !s.start.isAfter(now) && s.end.isAfter(now);
    final details = [if (s.type.isNotEmpty) s.type, if (s.where.isNotEmpty) s.where].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      color: happening ? Theme.of(context).colorScheme.primaryContainer : null,
      child: InkWell(
        onTap: () => showClassDetails(context, s),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 52,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hm(s.start), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(hm(s.end), style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.title,
                      style: TextStyle(fontWeight: FontWeight.w600, fontStyle: s.nonTeaching ? FontStyle.italic : null),
                    ),
                    if (details.isNotEmpty) Text(details),
                    if (s.group.isNotEmpty) Note(s.group),
                    if (s.staff.isNotEmpty) Note(s.staff),
                  ],
                ),
              ),
              if (happening) const StatusChip('Now', strong: true),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks to allow notifications when reminders are on but not permitted yet.
class ReminderPrompt extends StatefulWidget {
  const ReminderPrompt({super.key});

  @override
  State<ReminderPrompt> createState() => _ReminderPromptState();
}

class _ReminderPromptState extends State<ReminderPrompt> {
  ReminderAccess? _access;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _check();
  }

  Future<void> _check() async {
    final r = AppScope.read(context).reminders;
    if (r == null) return;
    final a = await r.access();
    if (mounted && a != _access) setState(() => _access = a);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.classReminders || state.reminders == null || _access == null || _access == ReminderAccess.allowed) {
      return const SizedBox.shrink();
    }
    return Card(
      child: ListTile(
        leading: const Icon(Icons.notifications_active_outlined),
        title: const Text('Get class reminders'),
        subtitle: Text('A notification ${state.reminderMinutes} min before each class.'),
        trailing: FilledButton(
          style: compactButton,
          onPressed: () async {
            final ok = await state.reminders!.requestPermission();
            await state.rescheduleReminders();
            await _check();
            if (!ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Notifications are off for MyHWU. Turn them on in your device\'s settings.'),
                ),
              );
            }
          },
          child: const Text('Turn on'),
        ),
      ),
    );
  }
}

/// Timetable Explorer's "Group Filters": tick your group in each course.
Future<void> showGroupFilters(BuildContext context) {
  final state = AppScope.read(context);
  final chosen = {for (final e in state.groupSelection.entries) e.key: e.value.toSet()};
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (context, scroll) => Column(
          children: [
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Text('Group filters', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  const Note('Choose your group in each course. A course with nothing ticked shows every group.'),
                  for (final c in state.courseGroups) ...[
                    SectionHeader(c.courseName.isNotEmpty ? '${c.courseCode} · ${c.courseName}' : c.courseCode),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in c.groups)
                          FilterChip(
                            label: Text(g),
                            selected: chosen[c.courseCode]?.contains(g) ?? false,
                            onSelected: (on) => setSheet(() {
                              final set = chosen.putIfAbsent(c.courseCode, () => <String>{});
                              on ? set.add(g) : set.remove(g);
                            }),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    // Each button gets half the row, so they fit on any phone
                    // and text size (a full-width themed button can't sit in a Row).
                    Expanded(
                      child: OutlinedButton(onPressed: () => setSheet(chosen.clear), child: const Text('Clear all')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          state.setGroups({for (final e in chosen.entries) e.key: e.value.toList()});
                          Navigator.pop(context);
                        },
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
