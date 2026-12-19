import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../data/paper_exams.dart';
import '../services/canvas_api.dart';

/// Log a paper exam's result (or edit or remove one), so it counts in the
/// course total and "What do I need?".
Future<void> showPaperExamDialog(BuildContext context, String courseId, {PaperExam? exam}) =>
    showDialog<void>(context: context, builder: (_) => _PaperExamDialog(courseId, exam));

class _PaperExamDialog extends StatefulWidget {
  const _PaperExamDialog(this.courseId, this.exam);

  final String courseId;
  final PaperExam? exam;

  @override
  State<_PaperExamDialog> createState() => _PaperExamDialogState();
}

class _PaperExamDialogState extends State<_PaperExamDialog> {
  late final AppState _state = AppScope.read(context);
  late final PaperExam? _e = widget.exam;
  late final _name = TextEditingController(text: _e?.name ?? 'Final exam');
  late final _score = TextEditingController(text: _e?.score == null ? '' : CanvasGrade.formatNumber(_e!.score!));
  late final _outOf = TextEditingController(text: CanvasGrade.formatNumber(_e?.outOf ?? 100));
  late final _weight = TextEditingController(text: _e?.weight == null ? '' : CanvasGrade.formatNumber(_e!.weight!));

  /// Canvas's own groups for the course (not other paper exams).
  late final List<CanvasGradeGroup> _groups = _state.canvasGradeGroups[widget.courseId] ?? const [];
  late final bool _weighted = _groups.any((g) => (g.weight ?? 0) > 0);
  late String? _groupId = _e?.groupId ?? _suggestedGroup();
  String? _error;

  /// An exam group Canvas already has, e.g. "Exam (70%)" with nothing in it.
  String? _suggestedGroup() {
    for (final g in _groups) {
      if (RegExp(r'exam', caseSensitive: false).hasMatch(g.name)) return g.id;
    }
    return null;
  }

  @override
  void dispose() {
    for (final c in [_name, _score, _outOf, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  static double? _num(String s) => double.tryParse(s.trim().replaceAll('%', '').replaceAll(',', '.'));

  void _save() {
    final outOf = _num(_outOf.text);
    final scoreText = _score.text.trim();
    final score = scoreText.isEmpty ? null : _num(scoreText);
    final weightText = _weight.text.trim();
    final weight = weightText.isEmpty ? null : _num(weightText);
    String? error;
    if (_name.text.trim().isEmpty) {
      error = 'Give the exam a name.';
    } else if (outOf == null || outOf <= 0) {
      error = '"Out of" needs a number above 0.';
    } else if (scoreText.isNotEmpty && (score == null || score < 0 || score > outOf)) {
      error = 'The score needs to be between 0 and ${CanvasGrade.formatNumber(outOf)}.';
    } else if (_groupId == null && weightText.isNotEmpty && (weight == null || weight <= 0 || weight > 100)) {
      error = 'The share needs to be between 1 and 100%.';
    } else if (_groupId == null && _weighted && weight == null) {
      error = 'This course is split into parts in Canvas: say how much of it the exam is worth.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _state.savePaperExam(
      PaperExam(
        id: _e?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        courseId: widget.courseId,
        name: _name.text.trim(),
        outOf: outOf!,
        score: score,
        groupId: _groupId,
        weight: _groupId == null ? weight : null,
        loggedAt: score == null ? null : (_e?.score == score ? _e?.loggedAt : null) ?? DateTime.now(),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String groupLabel(CanvasGradeGroup g) =>
        (g.weight ?? 0) > 0 ? '${g.name} (${CanvasGrade.formatNumber(g.weight!)}%)' : g.name;
    return AlertDialog(
      title: Text(_e == null ? 'Add a paper exam' : 'Paper exam'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Exam', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _score,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'My score', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _outOf,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Out of', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('No result yet? Leave "My score" empty: it counts as still to come.', style: text.bodySmall),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _groupId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Counts as part of', border: OutlineInputBorder()),
            items: [
              for (final g in _groups)
                DropdownMenuItem(
                  value: g.id,
                  child: Text(groupLabel(g), overflow: TextOverflow.ellipsis),
                ),
              const DropdownMenuItem(value: null, child: Text('Its own share of the course')),
            ],
            onChanged: (v) => setState(() => _groupId = v),
          ),
          if (_groupId == null) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _weight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Worth',
                suffixText: '% of the course',
                helperText: _weighted ? null : 'Leave empty to count it by its points, like the rest',
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
      actions: [
        if (_e != null)
          TextButton(
            style: compactButton,
            onPressed: () {
              _state.removePaperExam(_e.id);
              Navigator.pop(context);
            },
            child: const Text('Remove'),
          ),
        TextButton(style: compactButton, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(style: compactButton, onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
