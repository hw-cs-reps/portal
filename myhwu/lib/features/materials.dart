import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../core/platform.dart';
import '../services/canvas_api.dart';
import '../services/materials.dart';
import '../widgets/common.dart';
import 'desktop_files.dart';

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

IconData fileIcon(String ext) => switch (ext) {
  'pdf' => Icons.picture_as_pdf_outlined,
  'ppt' || 'pptx' || 'key' => Icons.slideshow_outlined,
  'doc' || 'docx' || 'txt' || 'md' || 'rtf' => Icons.description_outlined,
  'xls' || 'xlsx' || 'csv' => Icons.table_chart_outlined,
  'zip' => Icons.folder_zip_outlined,
  'png' || 'jpg' || 'jpeg' || 'gif' => Icons.image_outlined,
  'mp4' || 'mov' => Icons.movie_outlined,
  _ => Icons.insert_drive_file_outlined,
};

/// Downloads (or reuses the saved copy of) a Canvas file and opens it in
/// the phone's viewer.
Future<void> openCanvasFile(BuildContext context, CanvasFile f) async {
  final store = AppScope.read(context).materials;
  final messenger = ScaffoldMessenger.of(context);
  final cached = await store.saved(f);
  if (cached == null) messenger.showSnackBar(SnackBar(content: Text('Downloading ${f.name}…')));
  try {
    final file = await store.download(f);
    if (Device.openFilesDirectly) {
      if (!await openWithSystem(file.path)) {
        messenger.showSnackBar(SnackBar(content: Text('No app on this computer opens .${f.extension} files.')));
      }
      return;
    }
    final r = await OpenFilex.open(file.path, type: f.contentType);
    if (r.type == ResultType.noAppToOpen) {
      messenger.showSnackBar(SnackBar(content: Text('No app on this device opens .${f.extension} files.')));
    } else if (r.type != ResultType.done) {
      messenger.showSnackBar(SnackBar(content: Text('Couldn\'t open ${f.name}: ${r.message}')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Couldn\'t download ${f.name}. $e')));
  }
}

/// A course's modules and files, like the Modules and Files pages in Canvas.
class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({super.key, required this.courseId});

  final String courseId;

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  late Future<List<CanvasModule>> _modules;
  // Loaded when the Files tab is first opened, so a course that hides its
  // Files area doesn't raise an error nobody is looking at.
  Future<List<CanvasFile>>? _files;
  bool _showFiles = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final api = AppScope.read(context).canvasApi;
    _modules = api.modules(widget.courseId);
    _files = _showFiles ? api.files(widget.courseId) : null;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final course = state.courseById(widget.courseId);
    return Scaffold(
      appBar: AppBar(title: Text(course?.code.isNotEmpty == true ? '${course!.code} materials' : 'Materials')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Modules'), icon: Icon(Icons.view_list_outlined)),
                ButtonSegment(value: true, label: Text('Files'), icon: Icon(Icons.folder_outlined)),
              ],
              selected: {_showFiles},
              onSelectionChanged: (v) => setState(() => _showFiles = v.first),
            ),
          ),
          Expanded(child: _showFiles ? _filesView() : _modulesView()),
        ],
      ),
    );
  }

  Future<void> _refresh() async {
    setState(_load);
    await Future.wait([_modules.catchError((_) => <CanvasModule>[]), ?_files?.catchError((_) => <CanvasFile>[])]);
  }

  Widget _error(Object? e) {
    if (e is CanvasSessionExpired) {
      return PageList(
        children: [
          EmptyState(
            icon: Icons.lock_clock_outlined,
            title: 'Canvas sign-in expired',
            message: 'Sign in again to see course materials.',
            action: 'Sign in',
            onAction: () => context.push('/signin/canvas'),
          ),
        ],
      );
    }
    return PageList(
      onRefresh: _refresh,
      children: [Note(e is CanvasNoAccess ? e.message : 'Couldn\'t load from Canvas. Pull down to try again.')],
    );
  }

  Widget _modulesView() => FutureBuilder<List<CanvasModule>>(
    future: _modules,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return _error(snap.error);
      final modules = snap.data!.where((m) => m.items.isNotEmpty).toList();
      return PageList(
        onRefresh: _refresh,
        children: [
          if (modules.isEmpty) const Note('This course has no modules. Try Files.'),
          for (final m in modules) ...[
            SectionHeader(m.name),
            for (final i in m.items) _ModuleItemTile(courseId: widget.courseId, item: i),
          ],
        ],
      );
    },
  );

  Widget _filesView() => FutureBuilder<List<CanvasFile>>(
    future: _files ??= AppScope.read(context).canvasApi.files(widget.courseId),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) {
        final e = snap.error;
        if (e is CanvasNoAccess) {
          return PageList(
            onRefresh: _refresh,
            children: const [Note('This course keeps its Files area hidden. Its files are under Modules.')],
          );
        }
        return _error(e);
      }
      final files = snap.data!;
      return PageList(
        onRefresh: _refresh,
        children: [
          if (files.isEmpty) const Note('No files.'),
          for (final f in files) FileTile(file: f),
        ],
      );
    },
  );
}

class _ModuleItemTile extends StatelessWidget {
  const _ModuleItemTile({required this.courseId, required this.item});

  final String courseId;
  final ModuleItem item;

  @override
  Widget build(BuildContext context) {
    final i = item;
    if (i.type == 'SubHeader') {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(i.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      );
    }
    final icon = switch (i.type) {
      'File' => Icons.insert_drive_file_outlined,
      'Page' => Icons.article_outlined,
      'ExternalUrl' || 'ExternalTool' => Icons.link,
      'Assignment' => Icons.assignment_outlined,
      'Quiz' => Icons.quiz_outlined,
      'Discussion' => Icons.forum_outlined,
      _ => Icons.circle_outlined,
    };
    return Padding(
      padding: EdgeInsets.only(left: 12.0 * i.indent.clamp(0, 3)),
      child: RowTile(
        title: i.title,
        subtitle: i.type == 'ExternalUrl' ? i.externalUrl : null,
        icon: icon,
        onTap: () async {
          if (i.isFile) {
            try {
              final f = await AppScope.read(context).canvasApi.file(courseId, i.contentId!);
              if (context.mounted) await openCanvasFile(context, f);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Couldn\'t open this file. $e')));
              }
            }
          } else if (i.type == 'ExternalUrl' && i.externalUrl != null) {
            await openUrl(context, i.externalUrl!);
          } else if (i.htmlUrl != null) {
            // Pages, quizzes and the rest open in the signed-in Canvas browser.
            context.push('/browse/canvas?url=${Uri.encodeComponent(i.htmlUrl!)}');
          }
        },
      ),
    );
  }
}

class FileTile extends StatefulWidget {
  const FileTile({super.key, required this.file});

  final CanvasFile file;

  @override
  State<FileTile> createState() => _FileTileState();
}

class _FileTileState extends State<FileTile> {
  File? _saved;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final s = await AppScope.read(context).materials.saved(widget.file);
    if (mounted) setState(() => _saved = s);
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.file;
    return RowTile(
      title: f.name,
      subtitle: [fileSize(f.size), if (f.updatedAt != null) 'Updated ${timeAgo(f.updatedAt!)}'].join(' · '),
      icon: fileIcon(f.extension),
      trailing: _saved != null ? const Icon(Icons.offline_pin_outlined, semanticLabel: 'Saved on this device') : null,
      onTap: () async {
        await openCanvasFile(context, f);
        await _check();
      },
    );
  }
}
