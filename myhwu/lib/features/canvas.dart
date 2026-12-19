import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../core/theme.dart';
import '../data/paper_exams.dart';
import 'paper_exam.dart';
import '../data/grade_calc.dart';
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

String _pct(double v) => v == v.roundToDouble() ? '${v.toStringAsFixed(0)}%' : '${v.toStringAsFixed(1)}%';

class CourseScreen extends StatelessWidget {
  const CourseScreen({super.key, required this.courseId});

  final String courseId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final course = state.courseById(courseId);
    final work = state.upcoming.where((a) => a.courseId == courseId).toList();
    final allNews = state.canvasAnnouncements.where((a) => a.courseId == courseId).toList();
    final news = allNews.take(3).toList();
    final groups = state.canvasGradeGroups[courseId] == null ? null : state.gradeGroups[courseId];
    if (groups == null) WidgetsBinding.instance.addPostFrameCallback((_) => state.refreshGrades());
    return Scaffold(
      appBar: AppBar(title: Text(course?.code.isNotEmpty == true ? course!.code : 'Course')),
      body: PageList(
        children: [
          Text(
            course?.name ?? 'Course',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (course != null && state.courseScore(course) != null && !state.hideGrades)
            StatusChip(
              '${state.hasCorrections(courseId) ? 'Corrected score' : 'Current score'} '
              '${state.courseScore(course)!.toStringAsFixed(0)}%',
              strong: true,
            ),
          const SectionHeader('Upcoming'),
          if (work.isEmpty) const Note('Nothing due in this course.'),
          for (final a in work)
            RowTile(
              title: a.name,
              subtitle: formatDue(a.dueAt),
              icon: Icons.assignment_outlined,
              onTap: () => openUrl(context, a.url),
            ),
          if (groups == null && state.gradesLoading) ...[
            const SectionHeader('Grades'),
            const LinearProgressIndicator(),
          ],
          if (groups != null && groups.any((g) => g.items.isNotEmpty)) ...[
            OutlookCard(groups: groups, courseId: courseId),
            CourseGrades(groups: groups),
          ],
          if (groups != null && !state.hideGrades)
            TextButton.icon(
              onPressed: () => showPaperExamDialog(context, courseId),
              icon: const Icon(Icons.history_edu_outlined),
              label: const Text('Add a paper exam result'),
            ),
          if (news.isNotEmpty) ...[
            const SectionHeader('Announcements'),
            for (final n in news)
              RowTile(
                title: n.title,
                subtitle: timeAgo(n.date),
                icon: Icons.campaign_outlined,
                onTap: n.url == null ? null : () => openUrl(context, n.url!),
              ),
            if (allNews.length > news.length)
              TextButton(
                onPressed: () => context.push('/more/announcements?course=$courseId'),
                child: Text('All ${allNews.length} announcements'),
              ),
          ],
          const SizedBox(height: 6),
          FilledButton.icon(
            onPressed: () => context.go('/canvas/course/$courseId/materials'),
            icon: const Icon(Icons.folder_open_outlined),
            label: const Text('Modules & files'),
          ),
          OutlinedButton.icon(
            onPressed: () => context.go('/more/study?course=$courseId'),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Revise this course with AI'),
          ),
          OutlinedButton.icon(
            onPressed: () => openUrl(context, 'https://canvas.hw.ac.uk/courses/$courseId'),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open course in Canvas'),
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

class GradesScreen extends StatefulWidget {
  const GradesScreen({super.key});

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).refreshGrades();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scored = state.courses.where((c) => state.courseScore(c) != null).toList();
    final average = scored.isEmpty
        ? null
        : scored.map((c) => state.courseScore(c)!).reduce((a, b) => a + b) / scored.length;
    final text = Theme.of(context).textTheme;
    String show(double v) => state.hideGrades ? '••' : '${v.toStringAsFixed(0)}%';
    final recent = state.recentMarks.take(8).toList();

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
              onRefresh: () async {
                await state.refreshCanvas();
                await state.refreshGrades(force: true);
              },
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
                if (state.gradesLoading && state.gradeGroups.isEmpty) const LinearProgressIndicator(),
                if (state.gradesError != null) Note(state.gradesError!),
                if (recent.isNotEmpty) ...[
                  const SectionHeader('Recent marks'),
                  for (final g in recent) GradeTile(g, showCourse: true),
                ],
                const SectionHeader('By course'),
                for (final c in state.courses)
                  RowTile(
                    title: c.name,
                    subtitle: _courseSummary(state.gradeGroups[c.id]),
                    trailing: Text(
                      state.courseScore(c) == null
                          ? '–'
                          : '${show(state.courseScore(c)!)}${state.hasCorrections(c.id) && !state.hideGrades ? '*' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    onTap: () => context.go('/canvas/course/${c.id}'),
                  ),
                if (state.markFixes.isNotEmpty && !state.hideGrades)
                  const Note('* Includes marks you corrected. Tap a mark to change or undo a correction.'),
                const Note(
                  'Marks are shown once your lecturer releases them in Canvas. Course scores are '
                  'Canvas\'s own calculation and may not include everything. Exam results that '
                  'aren\'t entered in Canvas, and all official results, are on Student Self Service.',
                ),
                OutlinedButton(onPressed: () => context.go('/more/results'), child: const Text('Official results')),
              ],
            ),
    );
  }
}

String? _courseSummary(List<CanvasGradeGroup>? groups) {
  if (groups == null) return null;
  final items = [for (final g in groups) ...g.items];
  final marked = items.where((i) => i.isGraded).length;
  final waiting = items.where((i) => i.isAwaiting).length;
  return ['$marked of ${items.length} marked', if (waiting > 0) '$waiting awaiting'].join(' · ');
}

/// One assignment, exam or quiz and its mark.
class GradeTile extends StatelessWidget {
  const GradeTile(this.grade, {super.key, this.showCourse = false});

  final CanvasGrade grade;
  final bool showCourse;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final g = grade;
    final hidden = state.hideGrades && g.isGraded;
    final pct = g.percent;
    final paper = isPaperExam(g);
    final sub = [
      if (showCourse) state.courseById(g.courseId)?.name ?? '',
      if (paper)
        g.isGraded ? 'Paper exam · logged by you' : 'Paper exam · no result yet'
      else if (g.corrected)
        'Corrected by you${hidden ? '' : ' · Canvas shows ${g.canvasDisplay}'}'
      else if (g.gradedAt != null)
        'Marked ${timeAgo(g.gradedAt!)}'
      else if (g.dueAt != null)
        formatDue(g.dueAt),
      if (g.late) 'Late',
    ].where((x) => x.isNotEmpty).join(' · ');
    return RowTile(
      title: g.name,
      subtitle: sub.isEmpty ? null : sub,
      icon: paper
          ? Icons.history_edu_outlined
          : g.corrected
          ? Icons.edit_note
          : (g.isGraded ? Icons.grading : (g.isAwaiting ? Icons.hourglass_top : Icons.assignment_outlined)),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(hidden ? '••' : g.display, style: TextStyle(fontWeight: g.isGraded ? FontWeight.w700 : FontWeight.w400)),
          if (!hidden && pct != null && g.gradingType == 'points')
            Text('${pct.toStringAsFixed(0)}%', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      onTap: () {
        if (!paper) {
          showMarkSheet(context, g);
          return;
        }
        final exam = state.paperExams.where((e) => '${PaperExam.idPrefix}${e.id}' == g.id).firstOrNull;
        if (exam != null) showPaperExamDialog(context, g.courseId, exam: exam);
      },
    );
  }
}

/// A mark's details: open it in Canvas, or correct it when Canvas shows it
/// wrong. Corrections stay on this device and count in every total.
Future<void> showMarkSheet(BuildContext context, CanvasGrade g) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheet) {
    final state = AppScope.read(context);
    final hidden = state.hideGrades;
    final text = Theme.of(sheet).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(g.name, style: text.titleLarge),
            const SizedBox(height: 4),
            Text(state.courseById(g.courseId)?.name ?? ''),
            const SizedBox(height: 12),
            if (g.corrected) ...[
              Text('Your corrected mark: ${hidden ? '••' : g.display}', style: text.titleMedium),
              Text('Canvas shows: ${hidden ? '••' : g.canvasDisplay}'),
            ] else
              Text('Canvas shows: ${hidden && g.isGraded ? '••' : g.display}', style: text.titleMedium),
            const SizedBox(height: 14),
            if (g.correctable)
              FilledButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: Text(g.corrected ? 'Change my correction' : 'Correct this mark'),
                onPressed: () async {
                  final score = await showDialog<double>(context: sheet, builder: (_) => _CorrectMarkDialog(g));
                  if (score == null) return;
                  state.setMarkFix(g, score);
                  if (sheet.mounted) Navigator.pop(sheet);
                },
              ),
            if (g.corrected) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.undo),
                label: const Text('Use Canvas\'s mark again'),
                onPressed: () {
                  state.setMarkFix(g, null);
                  Navigator.pop(sheet);
                },
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open in Canvas'),
              onPressed: () => openUrl(sheet, g.url),
            ),
            const SizedBox(height: 8),
            Note(
              g.correctable
                  ? 'If Canvas shows a mark wrong, correct it here and MyHWU uses yours in totals and '
                        '"What do I need?". It stays on this device, and goes once Canvas shows the same mark.'
                  : 'Only marks out of points can be corrected.',
            ),
          ],
        ),
      ),
    );
  },
);

class _CorrectMarkDialog extends StatefulWidget {
  const _CorrectMarkDialog(this.grade);

  final CanvasGrade grade;

  @override
  State<_CorrectMarkDialog> createState() => _CorrectMarkDialogState();
}

class _CorrectMarkDialogState extends State<_CorrectMarkDialog> {
  late final _text = TextEditingController(
    text: widget.grade.score == null ? '' : CanvasGrade.formatNumber(widget.grade.score!),
  );
  bool _percent = false;
  String? _error;

  double get _possible => widget.grade.pointsPossible!;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final v = double.tryParse(_text.text.trim().replaceAll('%', '').replaceAll(',', '.'));
    final max = _percent ? 100.0 : _possible;
    if (v == null || v < 0) {
      setState(() => _error = 'Enter a number, like ${CanvasGrade.formatNumber(_possible * 0.65)}');
      return;
    }
    // Extra credit can go a little over, but not wildly.
    if (v > max * 1.5) {
      setState(() => _error = 'That\'s more than this is out of (${CanvasGrade.formatNumber(max)})');
      return;
    }
    Navigator.pop(context, _percent ? v / 100 * _possible : v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Correct this mark'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _text,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: _percent ? 'Your mark (%)' : 'Your mark',
            suffixText: _percent ? '%' : 'out of ${CanvasGrade.formatNumber(_possible)}',
            errorText: _error,
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Points')),
            ButtonSegment(value: true, label: Text('Percent')),
          ],
          selected: {_percent},
          onSelectionChanged: (v) => setState(() {
            _percent = v.first;
            _error = null;
          }),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(style: compactButton, onPressed: _save, child: const Text('Save')),
    ],
  );
}

enum _Arrange { group, dueDate, title }

/// A course's marks with the same controls as Canvas's grades page: show one
/// assignment group or all, and arrange by group, due date or title.
class CourseGrades extends StatefulWidget {
  const CourseGrades({super.key, required this.groups});

  final List<CanvasGradeGroup> groups;

  @override
  State<CourseGrades> createState() => _CourseGradesState();
}

class _CourseGradesState extends State<CourseGrades> {
  String? _group; // null = all groups
  _Arrange _arrange = _Arrange.group;

  @override
  Widget build(BuildContext context) {
    final hide = AppScope.of(context).hideGrades;
    final groups = widget.groups.where((g) => g.items.isNotEmpty).toList();
    if (_group != null && !groups.any((g) => g.id == _group)) _group = null;
    final shown = _group == null ? groups : groups.where((g) => g.id == _group).toList();

    String heading(CanvasGradeGroup g) {
      final pct = g.percent;
      return [
        g.name,
        if (pct != null && !hide) _pct(pct),
        if (g.weight != null && g.weight! > 0) '${_pct(g.weight!)} of course',
      ].join(' · ');
    }

    final children = <Widget>[];
    if (_arrange == _Arrange.group) {
      for (final g in shown) {
        children
          ..add(SectionHeader(heading(g)))
          ..addAll([for (final i in g.items) GradeTile(i)]);
      }
    } else {
      final items = [for (final g in shown) ...g.items];
      if (_arrange == _Arrange.title) {
        items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      } else {
        items.sort((a, b) => (a.dueAt ?? DateTime(9999)).compareTo(b.dueAt ?? DateTime(9999)));
      }
      if (_group != null) children.add(SectionHeader(heading(shown.single)));
      children.addAll([for (final i in items) GradeTile(i)]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader('Grades')),
            PopupMenuButton<_Arrange>(
              tooltip: 'Arrange by',
              initialValue: _arrange,
              onSelected: (v) => setState(() => _arrange = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: _Arrange.group, child: Text('Arrange by assignment group')),
                PopupMenuItem(value: _Arrange.dueDate, child: Text('Arrange by due date')),
                PopupMenuItem(value: _Arrange.title, child: Text('Arrange by title')),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(switch (_arrange) {
                      _Arrange.group => 'By group',
                      _Arrange.dueDate => 'By due date',
                      _Arrange.title => 'By title',
                    }),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (groups.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All groups'),
                    selected: _group == null,
                    onSelected: (_) => setState(() => _group = null),
                  ),
                ),
                for (final g in groups)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(g.name),
                      selected: _group == g.id,
                      onSelected: (_) => setState(() => _group = g.id),
                    ),
                  ),
              ],
            ),
          ),
        ...children,
      ],
    );
  }
}

/// "What do I need?": the average needed on unmarked work for each target.
/// "What do I need?": the average needed on unmarked work for a final
/// mark, for the usual targets and for any target the student types (kept
/// for each course).
class OutlookCard extends StatefulWidget {
  const OutlookCard({super.key, required this.groups, this.courseId});

  final List<CanvasGradeGroup> groups;
  final String? courseId;

  @override
  State<OutlookCard> createState() => _OutlookCardState();
}

class _OutlookCardState extends State<OutlookCard> {
  late final _target = TextEditingController(text: _saved());

  String get _key => 'outlookTarget.${widget.courseId ?? _courseOf(widget.groups) ?? ''}';

  static String? _courseOf(List<CanvasGradeGroup> groups) {
    for (final g in groups) {
      if (g.items.isNotEmpty) return g.items.first.courseId;
    }
    return null;
  }

  String _saved() {
    final v = AppScope.read(context).prefs.getDouble(_key);
    return v == null ? '' : CanvasGrade.formatNumber(v);
  }

  double? get _typed {
    final v = double.tryParse(_target.text.trim().replaceAll('%', '').replaceAll(',', '.'));
    return v == null || v <= 0 || v > 100 ? null : v;
  }

  void _changed(String _) {
    final prefs = AppScope.read(context).prefs;
    final v = _typed;
    v == null ? prefs.remove(_key) : prefs.setDouble(_key, v);
    setState(() {});
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  static String need(double v) {
    if (v <= 0) return 'Secured';
    if (v > 100) return 'Out of reach';
    return '${v.ceil()}% avg';
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).hideGrades) return const SizedBox.shrink();
    final o = outlook(widget.groups);
    final text = Theme.of(context).textTheme;
    final typed = _typed;
    final mine = typed == null ? null : o.needFor(typed);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What do I need?', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            if (o.reason != null)
              Note(o.reason!)
            else ...[
              if (o.current != null) Text('So far: ${o.current!.toStringAsFixed(1)}% on marked work'),
              if (o.needed.isEmpty)
                const Note('Everything with points is marked.')
              else ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 130,
                      child: TextField(
                        controller: _target,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'My target',
                          suffixText: '%',
                          isDense: true,
                          border: const OutlineInputBorder(),
                          errorText: _target.text.trim().isNotEmpty && typed == null ? '1 to 100' : null,
                        ),
                        onChanged: _changed,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          mine == null
                              ? 'Type the final mark you\'re aiming for.'
                              : switch (mine) {
                                  <= 0 => 'You\'ve already secured ${CanvasGrade.formatNumber(typed!)}%.',
                                  > 100 => '${CanvasGrade.formatNumber(typed!)}% is out of reach on what\'s left.',
                                  _ => 'You need ${mine.ceil()}% on average on what\'s left.',
                                },
                          style: mine == null
                              ? text.bodyMedium
                              : text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in o.needed.entries)
                      ActionChip(
                        label: Text('${e.key}%: ${need(e.value)}'),
                        tooltip: 'Use ${e.key}% as my target',
                        onPressed: () {
                          _target.text = '${e.key}';
                          _changed(_target.text);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const Note(
                  'The average you need on everything not marked yet in Canvas. '
                  'Paper exams count only once you add them on the course page.',
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
