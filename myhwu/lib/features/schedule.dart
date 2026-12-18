import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../services/portal_service.dart';
import '../widgets/common.dart';

/// Timetable tab.
///
/// Reading classes out of Timetable Explorer isn't built yet: first someone
/// needs to sign in on a laptop and look at what data the page loads. Until
/// then this tab opens the official timetable inside the app, already signed in.
class TimetableScreen extends StatelessWidget {
  const TimetableScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final status = state.status(PortalService.timetable);
    final signedIn = status == ConnectionStatus.connected;
    return Scaffold(
      appBar: AppBar(title: const Text('Timetable')),
      body: PageList(
        children: [
          EmptyState(
            icon: Icons.calendar_month_outlined,
            title: signedIn ? 'Your timetable' : 'Sign in to see your timetable',
            message: signedIn
                ? 'Classes will show here soon. For now, open Timetable Explorer inside the app.'
                : 'Sign in to Timetable Explorer with your university account. MyHWU never sees your password.',
            action: signedIn ? 'Open my timetable' : 'Sign in',
            onAction: () => context.push(signedIn ? '/browse/timetable' : '/signin/timetable'),
          ),
          if (state.upcoming.isNotEmpty) ...[
            const SectionHeader('Deadlines this week'),
            for (final a in state.upcoming.where((a) {
              final d = a.dueAt;
              return d != null && d.difference(DateTime.now()).inDays < 7 && !d.isBefore(DateTime.now());
            }))
              RowTile(
                title: a.name,
                subtitle: formatDue(a.dueAt),
                icon: Icons.assignment_outlined,
                onTap: () => context.go('/canvas/assignments'),
              ),
          ],
        ],
      ),
    );
  }
}
