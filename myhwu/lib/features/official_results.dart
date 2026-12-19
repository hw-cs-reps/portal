import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../services/portal_service.dart';
import '../services/self_service.dart';
import '../widgets/common.dart';

/// Official results from Student Self Service, in the app: no need to go
/// into the portal. Each table is shown as Self Service lists it.
class OfficialResultsScreen extends StatefulWidget {
  const OfficialResultsScreen({super.key});

  @override
  State<OfficialResultsScreen> createState() => _OfficialResultsScreenState();
}

class _OfficialResultsScreenState extends State<OfficialResultsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).syncSelfService(maxAge: const Duration(hours: 6));
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final data = state.selfService;
    final status = state.status(PortalService.selfService);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Official results'),
        actions: [
          if (status == ConnectionStatus.connected)
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: state.selfServiceLoading ? null : () => state.syncSelfService(force: true),
            ),
        ],
      ),
      body: PageList(
        onRefresh: () => state.syncSelfService(force: true),
        children: [
          if (status != ConnectionStatus.connected)
            HeroCard(
              eyebrow: status == ConnectionStatus.expired ? 'SIGN-IN EXPIRED' : 'STUDENT SELF SERVICE',
              title: 'Sign in to see your official results',
              subtitle: 'MyHWU reads them from Self Service, so you don\'t have to open the portal.',
              onTap: () => context.push('/signin/selfService'),
            ),
          if (state.selfServiceLoading) ...[
            const Text('Reading your results from Self Service…'),
            const LinearProgressIndicator(),
          ],
          if (state.selfServiceError != null) Note(state.selfServiceError!),
          if (data != null && data.hasResults) ...[
            for (final t in data.results.where((t) => t.rows.isNotEmpty)) _ResultCard(t, hide: state.hideGrades),
            Note(
              'From Student Self Service, updated ${timeAgo(data.fetched)}. These are the university\'s '
              'official results; Canvas marks can differ until they\'re confirmed.',
            ),
          ] else if (data != null && !state.selfServiceLoading)
            Note(
              'MyHWU read ${data.pages} Self Service page${data.pages == 1 ? '' : 's'} but found no results '
              'tables. You may not have official results yet, or Self Service shows them in a way MyHWU '
              'doesn\'t recognise yet.',
            ),
          if (status == ConnectionStatus.connected)
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open Self Service'),
              onPressed: () => context.push('/browse/selfService'),
            ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard(this.table, {required this.hide});

  final ResultTable table;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final t = table;
    String cell(List<String> r, int i) => i >= 0 && i < r.length ? r[i] : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (t.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(t.title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
            for (final r in t.rows)
              () {
                final main = [cell(r, t.codeCol), cell(r, t.titleCol)].where((x) => x.isNotEmpty).join(' · ');
                final result = [cell(r, t.markCol), cell(r, t.gradeCol)].where((x) => x.isNotEmpty).join(' · ');
                // Everything else in the row (credits, term, attempt...), labelled.
                final rest = [
                  for (var i = 0; i < r.length; i++)
                    if (i != t.codeCol && i != t.titleCol && !t.isResultCol(i) && r[i].isNotEmpty)
                      i < t.headers.length && t.headers[i].isNotEmpty ? '${t.headers[i]}: ${r[i]}' : r[i],
                ].join(' · ');
                return ListTile(
                  title: Text(main.isEmpty ? r.where((x) => x.isNotEmpty).take(2).join(' · ') : main),
                  subtitle: rest.isEmpty ? null : Text(rest),
                  trailing: result.isEmpty
                      ? null
                      : Text(hide ? '••' : result, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                );
              }(),
          ],
        ),
      ),
    );
  }
}
