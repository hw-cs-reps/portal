import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../services/canvas_api.dart';
import '../services/portal_service.dart';
import '../widgets/common.dart';

/// Shown in place of Canvas data until the student signs in.
class CanvasSignInPrompt extends StatelessWidget {
  const CanvasSignInPrompt({super.key});

  @override
  Widget build(BuildContext context) {
    final expired = AppScope.of(context).status(PortalService.canvas) == ConnectionStatus.expired;
    return EmptyState(
      icon: Icons.school_outlined,
      title: expired ? 'Your Canvas sign-in expired' : 'Sign in to Canvas',
      message: 'Sign in on the real Heriot-Watt page to see your courses, deadlines and marks here.',
      action: 'Sign in',
      onAction: () => context.push('/signin/canvas'),
    );
  }
}

bool _canvasReady(AppState s) => s.status(PortalService.canvas) == ConnectionStatus.connected;

class CanvasScreen extends StatelessWidget {
  const CanvasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Canvas'),
        actions: [IconButton(tooltip: 'Refresh', onPressed: state.refreshCanvas, icon: const Icon(Icons.refresh))],
      ),
      body: PageList(
        onRefresh: state.refreshCanvas,
        children: [
          if (!_canvasReady(state)) const CanvasSignInPrompt(),
          if (_canvasReady(state)) ...[
            if (state.canvasError != null) Note(state.canvasError!),
            const SectionHeader('My courses'),
            if (state.canvasLoading && state.courses.isEmpty) const LinearProgressIndicator(),
            for (final c in state.courses)
              RowTile(
                title: c.name,
                subtitle: _dueLabel(state.upcoming.where((a) => a.courseId == c.id && !a.submitted).length),
                badge: c.initials,
                onTap: () => context.go('/canvas/course/${c.id}'),
              ),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.2,
              children: [
                _Tile('Assignments', Icons.assignment_outlined, () => context.go('/canvas/assignments')),
                _Tile('Grades', Icons.insights_outlined, () => context.go('/canvas/grades')),
                _Tile('Announcements', Icons.campaign_outlined, () => context.go('/more/announcements')),
                _Tile('Open Canvas', Icons.open_in_new, () => context.push('/browse/canvas')),
              ],
            ),
            if (state.canvasUpdated != null) Note('Updated ${timeAgo(state.canvasUpdated!)}. Pull down to refresh.'),
          ],
        ],
      ),
    );
  }

  static String _dueLabel(int n) => switch (n) {
    0 => 'No upcoming work',
    1 => '1 item due',
    _ => '$n items due',
  };
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.icon, this.onTap);

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    ),
  );
}

class CourseScreen extends StatelessWidget {
  const CourseScreen({super.key, required this.courseId});

  final String courseId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final course = state.courseById(courseId);
    final work = state.upcoming.where((a) => a.courseId == courseId).toList();
    final news = state.canvasAnnouncements.where((a) => a.source == course?.name).take(3).toList();
    return Scaffold(
      appBar: AppBar(title: Text(course?.code.isNotEmpty == true ? course!.code : 'Course')),
      body: PageList(
        children: [
          Text(
            course?.name ?? 'Course',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (course?.score != null && !state.hideGrades)
            StatusChip('Current score ${course!.score!.toStringAsFixed(0)}%', strong: true),
          const SectionHeader('Upcoming'),
          if (work.isEmpty) const Note('Nothing due in this course.'),
          for (final a in work)
            RowTile(
              title: a.name,
              subtitle: formatDue(a.dueAt),
              icon: Icons.assignment_outlined,
              onTap: () => openUrl(context, a.url),
            ),
          if (news.isNotEmpty) ...[
            const SectionHeader('Announcements'),
            for (final n in news) RowTile(title: n.title, subtitle: timeAgo(n.date), icon: Icons.campaign_outlined),
          ],
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: () => openUrl(context, 'https://canvas.hw.ac.uk/courses/$courseId'),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Modules & files in Canvas'),
          ),
        ],
      ),
    );
  }
}

class AssignmentsScreen extends StatefulWidget {
  const AssignmentsScreen({super.key});

  @override
  State<AssignmentsScreen> createState() => _AssignmentsScreenState();
}

enum _Bucket { upcoming, past }

class _AssignmentsScreenState extends State<AssignmentsScreen> {
  _Bucket _bucket = _Bucket.upcoming;
  Future<List<CanvasAssignment>>? _past;

  Future<List<CanvasAssignment>> _loadPast(AppState state) async {
    final all = <CanvasAssignment>[];
    for (final c in state.courses) {
      all.addAll(await state.canvasApi.assignments(c.id, bucket: 'past'));
    }
    all.sort((a, b) => (b.dueAt ?? DateTime(0)).compareTo(a.dueAt ?? DateTime(0)));
    return all;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    Widget tile(CanvasAssignment a) => RowTile(
      title: a.name,
      subtitle: '${state.courseById(a.courseId)?.name ?? ''} · ${formatDue(a.dueAt)}',
      icon: a.submitted ? Icons.check_circle_outline : Icons.assignment_outlined,
      trailing: a.submitted
          ? const StatusChip('Submitted', strong: true)
          : a.isOverdue()
          ? const StatusChip('Overdue', warning: true)
          : null,
      onTap: () => openUrl(context, a.url),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Assignments')),
      body: !_canvasReady(state)
          ? const PageList(children: [CanvasSignInPrompt()])
          : PageList(
              onRefresh: state.refreshCanvas,
              children: [
                SegmentedButton<_Bucket>(
                  segments: const [
                    ButtonSegment(value: _Bucket.upcoming, label: Text('Upcoming')),
                    ButtonSegment(value: _Bucket.past, label: Text('Past')),
                  ],
                  selected: {_bucket},
                  onSelectionChanged: (v) => setState(() {
                    _bucket = v.first;
                    if (_bucket == _Bucket.past) _past ??= _loadPast(state);
                  }),
                ),
                if (_bucket == _Bucket.upcoming) ...[
                  if (state.upcoming.isEmpty) const Note('No upcoming assignments.'),
                  for (final a in state.upcoming) tile(a),
                ] else
                  FutureBuilder<List<CanvasAssignment>>(
                    future: _past,
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return snap.hasError
                            ? const Note('Couldn\'t load past assignments.')
                            : const LinearProgressIndicator();
                      }
                      return Column(
                        children: [
                          for (final a in snap.data!)
                            Padding(padding: const EdgeInsets.only(bottom: 10), child: tile(a)),
                        ],
                      );
                    },
                  ),
              ],
            ),
    );
  }
}

class GradesScreen extends StatelessWidget {
  const GradesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scored = state.courses.where((c) => c.score != null).toList();
    final average = scored.isEmpty ? null : scored.map((c) => c.score!).reduce((a, b) => a + b) / scored.length;
    final text = Theme.of(context).textTheme;
    String show(double v) => state.hideGrades ? '••' : '${v.toStringAsFixed(0)}%';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Grades'),
        actions: [
          IconButton(
            tooltip: state.hideGrades ? 'Show grades' : 'Hide grades',
            icon: Icon(state.hideGrades ? Icons.visibility : Icons.visibility_off),
            onPressed: () => state.update((s) => s.hideGrades = !s.hideGrades),
          ),
        ],
      ),
      body: !_canvasReady(state)
          ? const PageList(children: [CanvasSignInPrompt()])
          : PageList(
              onRefresh: state.refreshCanvas,
              children: [
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('CURRENT AVERAGE', style: text.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                              Text(
                                average == null ? '–' : show(average),
                                style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                        if (average != null && !state.hideGrades)
                          SizedBox(
                            width: 64,
                            height: 64,
                            child: CircularProgressIndicator(value: average / 100, strokeWidth: 8),
                          ),
                      ],
                    ),
                  ),
                ),
                for (final c in state.courses)
                  RowTile(
                    title: c.name,
                    trailing: Text(
                      c.score == null ? '–' : show(c.score!),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    onTap: () => context.go('/canvas/course/${c.id}'),
                  ),
                const Note(
                  'Coursework scores as Canvas calculates them, which may not include everything. '
                  'Official results are on Student Self Service.',
                ),
                OutlinedButton(
                  onPressed: () => context.push(
                    state.status(PortalService.selfService) == ConnectionStatus.connected
                        ? '/browse/selfService'
                        : '/signin/selfService',
                  ),
                  child: const Text('Official results (Self Service)'),
                ),
              ],
            ),
    );
  }
}
