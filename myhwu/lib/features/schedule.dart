import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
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
        for (final c in classes) Padding(padding: const EdgeInsets.only(bottom: 8), child: ClassTile(c)),
      ],
    );
  }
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
      color: happening ? Theme.of(context).colorScheme.primaryContainer : null,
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
                  if (s.staff.isNotEmpty) Note(s.staff),
                ],
              ),
            ),
            if (happening) const StatusChip('Now', strong: true),
          ],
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
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: () async {
            final ok = await state.reminders!.requestPermission();
            await state.rescheduleReminders();
            await _check();
            if (!ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Notifications are off for MyHWU. Turn them on in your phone\'s Settings.'),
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
