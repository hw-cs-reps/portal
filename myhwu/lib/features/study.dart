import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../core/platform.dart';
import '../core/theme.dart';
import '../services/ai.dart';
import '../services/canvas_api.dart';
import '../services/materials.dart';
import '../services/study.dart';
import '../services/study_pack.dart';
import '../widgets/common.dart';
import 'desktop_files.dart';
import 'materials.dart' show fileIcon;

/// Something the student can pick to study from.
class StudyItem {
  const StudyItem({required this.courseId, required this.module, required this.item});

  final String courseId;
  final String module;
  final ModuleItem item;

  String get key => '$courseId/${item.id}';
}

/// Revise for an exam with an AI. Reached from More → Study, and from the
/// places a student is already thinking about an exam: the Exams screen,
/// a course page and an upcoming exam on Home. It's never opened by itself.
class StudyHelperScreen extends StatefulWidget {
  const StudyHelperScreen({super.key, this.exam, this.courseId});

  /// Title of an upcoming exam to start with selected.
  final String? exam;

  /// A course to start with: its materials open first.
  final String? courseId;

  @override
  State<StudyHelperScreen> createState() => _StudyHelperScreenState();
}

class _StudyHelperScreenState extends State<StudyHelperScreen> {
  StudyTarget? _target;
  final List<StudyItem> _chosen = [];
  bool _busy = false;
  String? _progress;

  /// Everything that goes in the pack, worked out as soon as materials are
  /// chosen (pages are opened to find their slides and links).
  List<PackPart>? _pack;
  String? _scanning;
  String? _scanError;
  bool _pickedFromLink = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final now = DateTime.now();
    final names = {for (final c in state.courses) c.id: c.name};
    final exams = upcomingExams(work: state.upcoming, sessions: state.mySessions, courseNames: names, now: now);
    final text = Theme.of(context).textTheme;
    // Arrived from an exam elsewhere in the app: start with it selected.
    if (!_pickedFromLink && widget.exam != null) {
      _pickedFromLink = true;
      _target = exams.where((e) => e.title == widget.exam).firstOrNull;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Study helper')),
      body: PageList(
        children: [
          const Note(
            'Pick an exam and the course materials to revise from, and your chosen AI helps you study: '
            'summaries, a study plan and practice questions. It uses your own AI account; MyHWU has none of its own.',
          ),
          SectionHeader('1. Exam'),
          if (exams.isEmpty) const Note('No upcoming exams found in Canvas or your timetable. Add one below.'),
          RadioGroup<String>(
            groupValue: _target?.label,
            onChanged: (v) => setState(() => _target = [...exams, ?_target].firstWhere((t) => t.label == v)),
            child: Column(
              children: [
                for (final e in exams)
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: e.label,
                    title: Text(e.title),
                    subtitle: Text(
                      [
                        if (e.courseName.isNotEmpty) e.courseName,
                        if (e.date != null) formatDue(e.date, now: now),
                        e.source == 'timetable' ? 'Timetable' : 'Canvas',
                      ].join(' · '),
                    ),
                  ),
                if (_target != null && _target!.source == 'mine')
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: _target!.label,
                    title: Text(_target!.title),
                    subtitle: Text(
                      [
                        if (_target!.courseName.isNotEmpty) _target!.courseName,
                        if (_target!.date != null) formatDue(_target!.date, now: now),
                        'Added by you',
                      ].join(' · '),
                    ),
                  ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: _addExam, icon: const Icon(Icons.add), label: const Text('Another exam')),
          ),
          SectionHeader('2. Materials'),
          if (_chosen.isEmpty)
            const Note(
              'Choose what to revise from: lecture slides and files, pages, quizzes and links. '
              'Each course sets up its modules differently, so everything in them is listed.',
            )
          else
            _PackView(pack: _pack, scanning: _scanning, error: _scanError, courseNames: names, onRetry: _scan),
          OutlinedButton.icon(
            onPressed: _pickMaterials,
            icon: const Icon(Icons.library_add_outlined),
            label: Text(_chosen.isEmpty ? 'Choose materials' : 'Change materials (${_chosen.length})'),
          ),
          SectionHeader('3. Study with'),
          const _AiSection(),
          const SizedBox(height: 16),
          if (_progress != null) ...[
            Text(_progress!, style: text.bodySmall),
            const SizedBox(height: 6),
            const LinearProgressIndicator(),
            const SizedBox(height: 10),
          ],
          FilledButton.icon(
            onPressed: _busy || _target == null || _chosen.isEmpty || _pack == null ? null : _start,
            icon: const Icon(Icons.school_outlined),
            label: Text('Study with ${state.aiProvider.label}'),
          ),
          const SizedBox(height: 8),
          Note(
            state.aiUseKey
                ? 'Your materials and questions go from this device straight to ${state.aiProvider.maker}, '
                      'billed to your API key.'
                : 'Your materials are handed to the ${state.aiProvider.label} app (or website) on this device, '
                      'signed in with your own account.',
          ),
        ],
      ),
    );
  }

  Future<void> _addExam() async {
    final state = AppScope.read(context);
    String? courseId = _target?.courseId ?? widget.courseId;
    DateTime? date;
    final t = await showDialog<StudyTarget>(
      context: context,
      builder: (context) => _WithText(
        builder: (title) => StatefulBuilder(
          builder: (context, set) => AlertDialog(
            title: const Text('Add an exam'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Exam', hintText: 'e.g. F27SA final exam'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: courseId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Course (optional)'),
                    items: [
                      for (final c in state.courses)
                        DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => set(() => courseId = v),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: compactButton,
                    onPressed: () async {
                      final now = DateTime.now();
                      final d = await showDatePicker(
                        context: context,
                        firstDate: now.subtract(const Duration(days: 1)),
                        lastDate: now.add(const Duration(days: 400)),
                        initialDate: date ?? now.add(const Duration(days: 14)),
                      );
                      if (d != null) set(() => date = DateTime(d.year, d.month, d.day, 9));
                    },
                    icon: const Icon(Icons.event_outlined),
                    label: Text(date == null ? 'Date (optional)' : '${date!.day}/${date!.month}/${date!.year}'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(
                style: compactButton,
                onPressed: () {
                  if (title.text.trim().isEmpty) return;
                  Navigator.pop(
                    context,
                    StudyTarget(
                      title: title.text.trim(),
                      courseId: courseId,
                      courseName: state.courseById(courseId ?? '')?.name ?? '',
                      date: date,
                    ),
                  );
                },
                child: const Text('Add'),
              ),
            ],
          ),
        ),
      ),
    );
    if (t != null) setState(() => _target = t);
  }

  Future<void> _pickMaterials() async {
    final picked = await Navigator.of(context).push<List<StudyItem>>(
      MaterialPageRoute(
        builder: (_) => MaterialPicker(initial: _chosen, courseId: _target?.courseId ?? widget.courseId),
      ),
    );
    if (picked != null) {
      setState(
        () => _chosen
          ..clear()
          ..addAll(picked),
      );
      await _scan();
    }
  }

  /// Works out the pack's contents so the student sees every PowerPoint
  /// and link before starting.
  Future<void> _scan() async {
    final api = AppScope.read(context).canvasApi;
    final chosen = [for (final c in _chosen) (courseId: c.courseId, module: c.module, item: c.item)];
    setState(() {
      _pack = null;
      _scanError = null;
      _scanning = chosen.isEmpty ? null : 'Looking through your materials…';
    });
    if (chosen.isEmpty) return;
    try {
      final pack = await scanPack(api, chosen, progress: (m) => mounted ? setState(() => _scanning = m) : null);
      if (!mounted || chosen.length != _chosen.length) return; // changed meanwhile
      setState(() {
        _pack = pack;
        _scanning = null;
      });
    } on CanvasSessionExpired {
      if (mounted) {
        setState(() {
          _scanning = null;
          _scanError = 'Canvas sign-in expired. Sign in again under Canvas.';
        });
      }
    }
  }

  /// Downloads the pack and turns it into documents for the AI.
  ///
  /// Nothing the student chose is left out. Every link goes into
  /// Revision links.txt (first, so it's never cut for size). PowerPoints go
  /// to the AI app as the original file plus their slide text. Files MyHWU
  /// can't read still go in as they are, with a note saying so.
  Future<({List<StudyDoc> docs, List<File> files, List<String> notes})> _gather(List<PackPart> pack) async {
    final state = AppScope.read(context);
    final api = state.canvasApi;
    final store = state.materials;
    final names = {for (final c in state.courses) c.id: c.name};
    final docs = <StudyDoc>[];
    final files = <File>[];
    final notes = <String>[];
    String safe(String n) => n.replaceAll(RegExp(r'[^\w\- .]'), '_');

    if (pack.any((p) => p.kind == PartKind.link)) {
      final text = revisionLinks(pack, courseNames: names);
      docs.add(StudyDoc.text(revisionLinksName, text));
      files.add(await store.writeText(pack.first.courseId, revisionLinksName, text));
    }
    final work = pack.where((p) => p.kind != PartKind.link).toList();
    for (var i = 0; i < work.length; i++) {
      final p = work[i];
      setState(() => _progress = 'Getting ${p.title} (${i + 1} of ${work.length})…');
      try {
        if (p.kind == PartKind.text) {
          final text = p.text ?? await p.load!();
          docs.add(StudyDoc.text('${p.title}.txt', text));
          files.add(await store.writeText(p.courseId, '${safe(p.title)}.txt', text));
          continue;
        }
        final f = await api.file(p.courseId, p.fileId!);
        final saved = await store.download(f);
        final doc = readStudyFile(f.name, await saved.readAsBytes());
        if (doc == null) {
          files.add(saved);
          notes.add(
            '${f.name}: added as it is. MyHWU can\'t read this format, so the in-app chat won\'t see it; '
            'the ${state.aiProvider.label} app might.',
          );
          continue;
        }
        docs.add(doc);
        if (doc.isPdf) {
          files.add(saved);
        } else {
          // The original keeps pictures and layout; the text helps AI apps
          // that can't open PowerPoint.
          if (p.kind == PartKind.slides) files.add(saved);
          files.add(await store.writeText(p.courseId, '${safe(f.name)} (text).txt', doc.text!));
        }
      } on CanvasSessionExpired {
        rethrow;
      } catch (e) {
        notes.add('${p.title}: couldn\'t be downloaded ($e)');
      }
    }
    return (docs: docs, files: files, notes: notes);
  }

  Future<void> _start() async {
    final state = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    state.prefs.setBool(aiChosenKey, true);
    setState(() => _busy = true);
    try {
      final g = await _gather(_pack!);
      if (!mounted) return;
      if (g.docs.isEmpty && (state.aiUseKey || g.files.isEmpty)) {
        messenger.showSnackBar(SnackBar(content: Text('None of those materials could be read. ${g.notes.join('; ')}')));
        return;
      }
      // Only the in-app chat has a size limit; the AI app gets every file.
      final fit = fitDocs(g.docs, maxStudyBytes);
      final skipped = [
        ...g.notes,
        if (state.aiUseKey)
          for (final s in fit.skipped) '$s: too much for one chat, so it was left out of this one',
      ];
      final prompt = studyPrompt(_target!, materialNames: [for (final d in state.aiUseKey ? fit.kept : g.docs) d.name]);
      if (state.aiUseKey) {
        final key = await state.aiKeys.read(state.aiProvider);
        if (!mounted) return;
        if (key == null || key.isEmpty) {
          messenger.showSnackBar(
            SnackBar(content: Text('Add your ${state.aiProvider.maker} API key under "Your AI" first.')),
          );
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => StudyChatScreen(
              provider: state.aiProvider,
              apiKey: key,
              model: state.aiModels[state.aiProvider.name],
              target: _target!,
              docs: fit.kept,
              firstMessage: prompt,
              skipped: skipped,
            ),
          ),
        );
      } else {
        await _handOff(state.aiProvider, prompt, g.files, skipped);
      }
    } on CanvasSessionExpired {
      messenger.showSnackBar(const SnackBar(content: Text('Canvas sign-in expired. Sign in again under Canvas.')));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  /// On a computer: the files go in a folder in Downloads, ready to drag into
  /// the AI's website, and the prompt is on the clipboard.
  Future<void> _handOffDesktop(AiProvider p, String prompt, List<File> files, List<String> skipped) async {
    final safe = _target!.title.replaceAll(RegExp(r'[^\w\- ]'), '_').trim();
    final dir = await userFolder('MyHWU study pack - $safe');
    for (final f in dir.listSync().whereType<File>()) {
      f.deleteSync(); // a fresh pack each time
    }
    for (final f in files) {
      await f.copy('${dir.path}${Platform.pathSeparator}${f.uri.pathSegments.last.replaceFirst(RegExp(r'^\d+_'), '')}');
    }
    await File('${dir.path}${Platform.pathSeparator}Study prompt.txt').writeAsString(prompt);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Study pack ready'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${files.length} file${files.length == 1 ? '' : 's'} saved to:'),
              const SizedBox(height: 4),
              SelectableText(dir.path, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Text(
                '1. Open ${p.label}${p == AiProvider.copilot ? ' and sign in with your Heriot-Watt account' : ''}.\n'
                '2. Drag the files from the folder into the chat.\n'
                '3. Paste the prompt (it\'s already copied) and send.',
              ),
              if (skipped.isNotEmpty) ...[const SizedBox(height: 10), Note('Good to know: ${skipped.join('; ')}')],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => showFolder(dir.path), child: const Text('Show files')),
          FilledButton(
            style: compactButton,
            onPressed: () => openUrl(context, p.website),
            child: Text('Open ${p.label}'),
          ),
        ],
      ),
    );
  }

  /// "Use my account": the student's own AI app gets the files and prompt.
  Future<void> _handOff(AiProvider p, String prompt, List<File> files, List<String> skipped) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    if (Device.isDesktop) return _handOffDesktop(p, prompt, files, skipped);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Study pack ready', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                '${files.length} file${files.length == 1 ? '' : 's'} and a study prompt. The prompt is copied, '
                'so you can paste it into ${p.label} if the app doesn\'t pick it up.',
              ),
              if (skipped.isNotEmpty) ...[const SizedBox(height: 8), Note('Good to know: ${skipped.join('; ')}')],
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.ios_share),
                label: Text('Share to the ${p.label} app'),
                onPressed: () async {
                  final box = context.findRenderObject() as RenderBox?;
                  await SharePlus.instance.share(
                    ShareParams(
                      text: prompt,
                      subject: 'Study pack',
                      files: [for (final f in files) XFile(f.path)],
                      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: Text('Open ${p.label} instead'),
                onPressed: () => openUrl(context, p.website),
              ),
              const SizedBox(height: 6),
              Note(
                p == AiProvider.copilot
                    ? 'Sign in with your Heriot-Watt account. On the website, attach the files from your phone\'s '
                          'Files app (MyHWU saved them), then paste the prompt.'
                    : 'On the website, attach the files from your phone\'s Files app, then paste the prompt.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Set once the student has picked an AI or studied with one, after which
/// the AI choice shows as a single line. (The app saves a default AI on
/// first launch, so "a saved AI" doesn't mean the student chose one.)
const aiChosenKey = 'aiChosen';

/// Which AI, shown as one line once chosen ("Claude · your account") with
/// Change to open the full choice. Open the first time, so it gets chosen.
class _AiSection extends StatefulWidget {
  const _AiSection();

  @override
  State<_AiSection> createState() => _AiSectionState();
}

class _AiSectionState extends State<_AiSection> {
  late bool _open = !(AppScope.read(context).prefs.getBool(aiChosenKey) ?? false);

  @override
  Widget build(BuildContext context) {
    if (_open) return _AiCard();
    final state = AppScope.of(context);
    final p = state.aiProvider;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.auto_awesome_outlined),
        title: Text(p.label),
        subtitle: Text(state.aiUseKey ? 'Your API key, chat in MyHWU' : 'Your own ${p.label} account'),
        trailing: TextButton(onPressed: () => setState(() => _open = true), child: const Text('Change')),
      ),
    );
  }
}

/// Picks the provider, how it's used, the key and the model.
class _AiCard extends StatefulWidget {
  @override
  State<_AiCard> createState() => _AiCardState();
}

class _AiCardState extends State<_AiCard> {
  bool? _hasKey;
  AiProvider? _checked;

  Future<void> _checkKey(AppState state) async {
    final p = state.aiProvider;
    _checked = p;
    final k = await state.aiKeys.read(p);
    if (mounted && _checked == p) setState(() => _hasKey = k != null && k.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = state.aiProvider;
    if (_checked != p) {
      _hasKey = null;
      _checkKey(state);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RadioGroup<AiProvider>(
              groupValue: p,
              onChanged: (v) {
                state.prefs.setBool(aiChosenKey, true);
                state.update((s) {
                  s.aiProvider = v!;
                  if (!v.apiKeys) s.aiUseKey = false;
                });
              },
              child: Column(
                children: [
                  for (final o in AiProvider.values)
                    RadioListTile<AiProvider>(value: o, title: Text(o.label), subtitle: Text(o.maker)),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SegmentedButton<bool>(
                segments: [
                  const ButtonSegment(value: false, label: Text('My account'), icon: Icon(Icons.person_outline)),
                  ButtonSegment(
                    value: true,
                    label: const Text('My API key'),
                    icon: const Icon(Icons.key_outlined),
                    enabled: p.apiKeys,
                  ),
                ],
                selected: {state.aiUseKey},
                onSelectionChanged: (v) => state.update((s) => s.aiUseKey = v.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Note(
                state.aiUseKey
                    ? 'Chat right here in MyHWU. Uses an API key from your ${p.maker} developer account, '
                          'which is billed separately from a ${p.label} subscription.'
                    : p == AiProvider.copilot
                    ? 'Opens Copilot with your Heriot-Watt Microsoft 365 account. No key needed.'
                    : 'Hands your materials to the ${p.label} app or website, signed in with your own account '
                          '(free or paid).',
              ),
            ),
            if (state.aiUseKey) ...[
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text(_hasKey == true ? '${p.maker} API key saved' : 'Add your ${p.maker} API key'),
                subtitle: const Text('Kept in this device\'s secure storage'),
                trailing: _hasKey == true
                    ? IconButton(
                        tooltip: 'Remove key',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await state.aiKeys.delete(p);
                          setState(() => _hasKey = false);
                        },
                      )
                    : null,
                onTap: () => _enterKey(state),
              ),
              if (_hasKey == true)
                ListTile(
                  leading: const Icon(Icons.memory_outlined),
                  title: const Text('Model'),
                  subtitle: Text(
                    state.aiModels[p.name] ?? (p == AiProvider.claude ? ClaudeClient.defaultModel : 'Choose'),
                  ),
                  onTap: () => _pickModel(state),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _enterKey(AppState state) async {
    final p = state.aiProvider;
    final key = await showDialog<String>(
      context: context,
      builder: (context) => _WithText(
        builder: (c) => AlertDialog(
          title: Text('${p.maker} API key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: c,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Paste your key'),
              ),
              const SizedBox(height: 8),
              const Text('Only ever sent to its own provider. Remove it here at any time.'),
              if (p.keyPage != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: () => openUrl(context, p.keyPage!), child: const Text('Get a key')),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              style: compactButton,
              onPressed: () => Navigator.pop(context, c.text),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (key == null || key.trim().isEmpty) return;
    try {
      await state.aiKeys.write(p, key);
    } on AiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    setState(() => _hasKey = true);
    if (state.aiModels[p.name] == null && p != AiProvider.claude) await _pickModel(state);
  }

  Future<void> _pickModel(AppState state) async {
    final p = state.aiProvider;
    final messenger = ScaffoldMessenger.of(context);
    final key = await state.aiKeys.read(p);
    if (key == null) return;
    List<String> models;
    try {
      models = await AiClient.of(p, key).models();
    } on AiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    if (models.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('This key can\'t use any chat models.')));
      return;
    }
    final m = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, scroll) => ListView(
          controller: scroll,
          children: [
            for (final id in models)
              ListTile(
                title: Text(id),
                trailing: id == (state.aiModels[p.name] ?? '') ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, id),
              ),
          ],
        ),
      ),
    );
    if (m != null) state.setAiModel(p, m);
  }
}

/// Lists every course's modules so the student can tick what to revise.
class MaterialPicker extends StatefulWidget {
  const MaterialPicker({super.key, required this.initial, this.courseId});

  final List<StudyItem> initial;
  final String? courseId;

  @override
  State<MaterialPicker> createState() => _MaterialPickerState();
}

class _MaterialPickerState extends State<MaterialPicker> {
  late final Map<String, StudyItem> _picked = {for (final i in widget.initial) i.key: i};
  final Map<String, Future<List<CanvasModule>>> _loads = {};

  Future<List<CanvasModule>> _modules(String courseId) =>
      _loads.putIfAbsent(courseId, () => AppScope.read(context).canvasApi.modules(courseId));

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final courses = [...state.courses]
      ..sort((a, b) => a.id == widget.courseId ? -1 : (b.id == widget.courseId ? 1 : a.name.compareTo(b.name)));
    return Scaffold(
      appBar: AppBar(
        title: Text(_picked.isEmpty ? 'Choose materials' : '${_picked.length} chosen'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, _picked.values.toList()), child: const Text('Done')),
        ],
      ),
      body: courses.isEmpty
          ? const Center(
              child: Padding(padding: EdgeInsets.all(24), child: Text('Sign in to Canvas to see courses.')),
            )
          : ListView(
              children: [
                for (final c in courses)
                  ExpansionTile(
                    key: PageStorageKey(c.id),
                    initiallyExpanded: c.id == widget.courseId || courses.length == 1,
                    title: Text(c.name),
                    subtitle: c.code.isEmpty ? null : Text(c.code),
                    children: [
                      FutureBuilder<List<CanvasModule>>(
                        future: _modules(c.id),
                        builder: (context, snap) {
                          if (snap.connectionState != ConnectionState.done) {
                            return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
                          }
                          if (snap.hasError) {
                            return const ListTile(title: Text('Couldn\'t load this course\'s modules.'));
                          }
                          final modules = [
                            for (final m in snap.data!)
                              (
                                name: m.name,
                                items: [
                                  for (final i in m.items)
                                    if (i.studyKind != null) StudyItem(courseId: c.id, module: m.name, item: i),
                                ],
                              ),
                          ].where((m) => m.items.isNotEmpty).toList();
                          if (modules.isEmpty) {
                            return _FilesFallback(courseId: c.id, picked: _picked, onChanged: () => setState(() {}));
                          }
                          final items = [for (final m in modules) ...m.items];
                          final allOn = items.every((i) => _picked.containsKey(i.key));
                          final onlyLinks = items.where((i) => !i.item.studyKind!.readable).length;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CheckboxListTile(
                                value: allOn,
                                title: const Text('Select all', style: TextStyle(fontWeight: FontWeight.w600)),
                                onChanged: (v) => setState(() {
                                  for (final i in items) {
                                    v == true ? _picked[i.key] = i : _picked.remove(i.key);
                                  }
                                }),
                              ),
                              if (onlyLinks > 0)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                                  child: Note(
                                    '$onlyLinks link${onlyLinks == 1 ? '' : 's'} to other sites: the AI gets '
                                    'the title and address, not what\'s on the site.',
                                  ),
                                ),
                              for (final m in modules) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                                  child: Text(m.name, style: Theme.of(context).textTheme.labelLarge),
                                ),
                                for (final i in m.items)
                                  _ItemTile(item: i, picked: _picked, onChanged: () => setState(() {})),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}

/// What goes in the study pack: every PowerPoint, file and link, listed
/// so the student can check nothing is missing.
class _PackView extends StatelessWidget {
  const _PackView({
    required this.pack,
    required this.scanning,
    required this.error,
    required this.courseNames,
    required this.onRetry,
  });

  final List<PackPart>? pack;
  final String? scanning;
  final String? error;
  final Map<String, String> courseNames;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (error != null) {
      return Card(
        child: ListTile(
          title: Text(error!),
          trailing: TextButton(onPressed: onRetry, child: const Text('Try again')),
        ),
      );
    }
    if (pack == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(scanning ?? 'Looking through your materials…', style: text.bodySmall),
          const SizedBox(height: 6),
          const LinearProgressIndicator(),
        ],
      );
    }
    final slides = pack!.where((p) => p.kind == PartKind.slides).toList();
    final files = pack!.where((p) => p.kind == PartKind.file).toList();
    final texts = pack!.where((p) => p.kind == PartKind.text).toList();
    final links = pack!.where((p) => p.kind == PartKind.link).toList();
    String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
    String where(PackPart p) => [?courseNames[p.courseId], p.from].join(' · ');

    Widget group(String title, String? note, List<Widget> rows) => Card(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
              child: Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(note, style: text.bodySmall),
              ),
            ...rows,
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            if (slides.isNotEmpty) count(slides.length, 'PowerPoint', 'PowerPoints'),
            if (files.isNotEmpty) count(files.length, 'other file', 'other files'),
            if (texts.isNotEmpty) count(texts.length, 'page or quiz', 'pages and quizzes'),
            if (links.isNotEmpty) count(links.length, 'link', 'links'),
          ].join(' · ').ifEmpty('Nothing to revise from in what you chose.'),
          style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (slides.isNotEmpty)
          group('PowerPoints', 'Each goes in as the original file, plus its slide text.', [
            for (final p in slides)
              ListTile(
                dense: true,
                leading: const Icon(Icons.slideshow_outlined),
                title: Text(p.title),
                subtitle: Text(where(p), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ]),
        if (files.isNotEmpty)
          group('Other files', null, [
            for (final p in files)
              ListTile(
                dense: true,
                leading: Icon(fileIcon(p.title.split('.').last.toLowerCase())),
                title: Text(p.title),
                subtitle: Text(where(p), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ]),
        if (links.isNotEmpty)
          group(
            'Links',
            'Saved in "$revisionLinksName" in the pack. MyHWU can\'t open other sites for the AI, '
                'so it gets the titles and addresses. Tap one to open it yourself.',
            [
              for (final p in links)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.link),
                  title: Text(p.title),
                  subtitle: Text(
                    [if (p.url != null && p.url!.isNotEmpty) p.url!, where(p)].join('\n'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: p.url == null || p.url!.isEmpty ? null : () => openUrl(context, p.url!),
                ),
            ],
          ),
        if (texts.isNotEmpty)
          group('Pages and quizzes', null, [
            for (final p in texts)
              ListTile(
                dense: true,
                leading: Icon(p.title.startsWith('Quiz') ? Icons.quiz_outlined : Icons.article_outlined),
                title: Text(p.title),
                subtitle: Text(where(p), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ]),
        if (texts.any((p) => p.title.startsWith('Quiz')))
          const Note(
            'Quizzes: Canvas keeps the questions hidden until you take a quiz, so the AI gets its title, '
            'instructions and size, and writes practice questions on the same topics.',
          ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// One module item in the picker, with what kind of material it is.
class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.picked, required this.onChanged});

  final StudyItem item;
  final Map<String, StudyItem> picked;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final kind = item.item.studyKind!;
    return CheckboxListTile(
      value: picked.containsKey(item.key),
      secondary: Icon(studyIcon(item.item), semanticLabel: kind.label),
      title: Text(item.item.title),
      subtitle: Text(
        switch (kind) {
          StudyKind.link => 'Link (title and address only)',
          StudyKind.quiz => 'Quiz (its topics, for practice questions)',
          _ => kind.label,
        },
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onChanged: (v) {
        v == true ? picked[item.key] = item : picked.remove(item.key);
        onChanged();
      },
    );
  }
}

/// For courses whose modules are empty: the course's Files area instead.
class _FilesFallback extends StatefulWidget {
  const _FilesFallback({required this.courseId, required this.picked, required this.onChanged});

  final String courseId;
  final Map<String, StudyItem> picked;
  final VoidCallback onChanged;

  @override
  State<_FilesFallback> createState() => _FilesFallbackState();
}

class _FilesFallbackState extends State<_FilesFallback> {
  late final Future<List<CanvasFile>> _files = AppScope.read(context).canvasApi.files(widget.courseId);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CanvasFile>>(
    future: _files,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
      }
      final files = snap.data ?? const <CanvasFile>[];
      if (files.isEmpty) {
        return const ListTile(title: Text('Nothing to revise from in this course\'s modules or files.'));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Note('This course\'s modules are empty, so here are its files.'),
          ),
          for (final f in files)
            _ItemTile(
              item: StudyItem(
                courseId: widget.courseId,
                module: 'Files',
                item: ModuleItem(id: 'file_${f.id}', title: f.name, type: 'File', contentId: f.id),
              ),
              picked: widget.picked,
              onChanged: widget.onChanged,
            ),
        ],
      );
    },
  );
}

/// The icon for a module item: by file type for files.
IconData studyIcon(ModuleItem i) => switch (i.studyKind) {
  StudyKind.file => fileIcon(i.title.split('.').last.toLowerCase()),
  StudyKind.page => Icons.article_outlined,
  StudyKind.quiz => Icons.quiz_outlined,
  StudyKind.assignment => Icons.assignment_outlined,
  StudyKind.discussion => Icons.forum_outlined,
  StudyKind.link => Icons.link,
  null => Icons.insert_drive_file_outlined,
};

/// In-app chat, with the student's own API key.
class StudyChatScreen extends StatefulWidget {
  const StudyChatScreen({
    super.key,
    required this.provider,
    required this.apiKey,
    required this.target,
    required this.docs,
    required this.firstMessage,
    this.model,
    this.skipped = const [],
    this.client,
  });

  final AiProvider provider;
  final String apiKey;
  final String? model;
  final StudyTarget target;
  final List<StudyDoc> docs;
  final String firstMessage;
  final List<String> skipped;
  final AiClient? client;

  @override
  State<StudyChatScreen> createState() => _StudyChatScreenState();
}

class _StudyChatScreenState extends State<StudyChatScreen> {
  late final AiClient _ai = widget.client ?? AiClient.of(widget.provider, widget.apiKey);
  final List<ChatTurn> _turns = [];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _waiting = false;
  String? _error;
  String? _model;

  @override
  void initState() {
    super.initState();
    _model = widget.model ?? (widget.provider == AiProvider.claude ? ClaudeClient.defaultModel : null);
    _send(widget.firstMessage);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty || _waiting) return;
    setState(() {
      _turns.add(ChatTurn(fromUser: true, text: text.trim()));
      _waiting = true;
      _error = null;
    });
    _input.clear();
    try {
      _model ??= (await _ai.models()).firstOrNull;
      if (_model == null) throw AiError('Your key can\'t use any chat models.');
      final r = await _ai.reply(model: _model!, system: studySystemPrompt, turns: _turns, docs: widget.docs);
      if (!mounted) return;
      setState(() => _turns.add(ChatTurn(fromUser: false, text: r)));
    } on AiError catch (e) {
      if (!mounted) return;
      // Take the unanswered message back out, so it can be sent again.
      setState(() {
        _error = e.message;
        final last = _turns.removeLast();
        if (_input.text.isEmpty && _turns.isNotEmpty) _input.text = last.text;
        if (_turns.isEmpty) _turns.add(last);
      });
    } finally {
      if (mounted) setState(() => _waiting = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final firstFailed = _turns.length == 1 && _error != null && !_waiting;
    return Scaffold(
      appBar: AppBar(title: Text(widget.target.title), bottom: _Subtitle('${widget.provider.label} · ${_model ?? ''}')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              children: [
                Note(
                  'Studying from ${widget.docs.length} item${widget.docs.length == 1 ? '' : 's'}: '
                  '${widget.docs.map((d) => d.name).join(', ')}.'
                  '${widget.skipped.isEmpty ? '' : ' Good to know: ${widget.skipped.join('; ')}.'}',
                ),
                const SizedBox(height: 8),
                // The opening instructions aren't shown as a chat bubble.
                for (final t in _turns.skip(1)) _Bubble(t),
                if (_waiting)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Row(
                      children: [
                        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 10),
                        Expanded(child: Text('Thinking… (reading your materials can take a minute)')),
                      ],
                    ),
                  ),
                if (_error != null)
                  Card(
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
                          if (firstFailed)
                            TextButton(
                              onPressed: () {
                                final first = _turns.removeLast();
                                _send(first.text);
                              },
                              child: const Text('Try again'),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      decoration: const InputDecoration(hintText: 'Ask, or answer the question…'),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _waiting || _turns.length < 2 ? null : () => _send(_input.text),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Subtitle extends StatelessWidget implements PreferredSizeWidget {
  const _Subtitle(this.text);

  final String text;

  @override
  Size get preferredSize => const Size.fromHeight(20);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.turn);

  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mine = turn.fromUser;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: SelectableText(turn.text),
      ),
    );
  }
}

/// Owns a dialog's text box, so it's disposed only once the dialog has
/// finished closing (disposing it as soon as the dialog returns crashes
/// the closing animation).
class _WithText extends StatefulWidget {
  const _WithText({required this.builder});

  final Widget Function(TextEditingController controller) builder;

  @override
  State<_WithText> createState() => _WithTextState();
}

class _WithTextState extends State<_WithText> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_c);
}
