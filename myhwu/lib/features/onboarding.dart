import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../services/portal_service.dart';
import '../widgets/common.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              SvgPicture.asset(
                'assets/images/hwu-crest.svg',
                width: 128,
                height: 128,
                semanticsLabel: 'Heriot-Watt University crest',
              ),
              const SizedBox(height: 16),
              Text('MyHWU', style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('Your university, in your pocket.', style: text.titleMedium?.copyWith(color: muted)),
              const SizedBox(height: 6),
              Text('Community-built · not affiliated with Heriot-Watt', style: text.bodySmall?.copyWith(color: muted)),
              const Spacer(),
              FilledButton(onPressed: () => context.go('/setup'), child: const Text('Get started')),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  AppScope.read(context).update((s) => s.onboarded = true);
                  context.go('/home');
                },
                child: const Text('Skip, just show me the links'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Your details, read from Student Self Service: nothing to type. Until
/// Self Service is signed in, only the campus can be picked (it decides
/// which links you see).
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final p = state.selfService?.profile ?? const <String, String>{};
    final signedIn = state.status(PortalService.selfService) == ConnectionStatus.connected;
    final onboarding = !state.onboarded;
    return Scaffold(
      appBar: AppBar(title: Text(onboarding ? 'Setup' : 'Your details')),
      body: PageList(
        children: [
          if (onboarding) Text('STEP 1 OF 2', style: text.labelMedium),
          Text('Your details', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          if (p.isNotEmpty) ...[
            Card(
              child: Column(
                children: [
                  for (final (key, label) in const [
                    ('name', 'Name'),
                    ('studentId', 'Student ID'),
                    ('programme', 'Programme'),
                    ('campus', 'Campus'),
                    ('year', 'Year of study'),
                    ('email', 'University email'),
                  ])
                    if (p[key] case final v?) ListTile(dense: true, title: Text(label), subtitle: Text(v)),
                ],
              ),
            ),
            Note(
              'From Student Self Service, updated ${timeAgo(state.selfService!.fetched)}. '
              'If something is wrong, it needs changing in Self Service itself.',
            ),
          ] else
            const Note(
              'MyHWU reads your name, programme and campus from Student Self Service, '
              'so there\'s nothing to type. Your password stays with the university.',
            ),
          if (state.selfServiceLoading) ...[
            const Text('Reading your details from Self Service…'),
            const LinearProgressIndicator(),
          ] else if (!signedIn)
            FilledButton.icon(
              icon: const Icon(Icons.badge_outlined),
              label: const Text('Fill in from Self Service'),
              onPressed: () => context.push('/signin/selfService'),
            )
          else
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh),
              label: Text(p.isEmpty ? 'Read my details again' : 'Update from Self Service'),
              onPressed: () => state.syncSelfService(force: true),
            ),
          if (state.selfServiceError != null) Note(state.selfServiceError!),
          if (p['campus'] == null || AppState.matchCampus(p['campus']!) == null) ...[
            const SectionHeader('Campus'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in state.campuses)
                  ChoiceChip(
                    label: Text(c.name),
                    selected: state.campusId == c.id,
                    onSelected: (_) => state.update((s) => s.campusId = c.id),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          if (onboarding) FilledButton(onPressed: () => context.go('/connect'), child: const Text('Continue')),
        ],
      ),
    );
  }
}

class ConnectScreen extends StatelessWidget {
  const ConnectScreen({super.key, this.fromSettings = false});

  final bool fromSettings;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    void finish() {
      state.update((s) => s.onboarded = true);
      state.refreshCanvas();
      context.go(fromSettings ? '/more/profile' : '/home');
    }

    return Scaffold(
      appBar: AppBar(title: Text(fromSettings ? 'Connected accounts' : 'Connect')),
      body: PageList(
        children: [
          if (!fromSettings) Text('STEP 2 OF 2 · ALL OPTIONAL', style: text.labelMedium),
          Text('Sign in to your services', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const Note(
            'You sign in on the real Heriot-Watt and Microsoft pages, inside the app. '
            'Your login stays on this device. MyHWU never sees your password.',
          ),
          for (final s in PortalService.values) ServiceTile(service: s),
          const RowTile(
            title: 'Outlook & Teams',
            subtitle: 'Opens the official apps',
            icon: Icons.mail_outline,
            trailing: StatusChip('No sign-in'),
          ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('How it works', style: TextStyle(fontWeight: FontWeight.w700)),
                  SizedBox(height: 4),
                  Note(
                    'One Microsoft login usually covers all three. If a login runs out, MyHWU asks you to '
                    'sign in again. Sign out any time in Settings.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          FilledButton(onPressed: finish, child: Text(fromSettings ? 'Done' : 'Finish')),
          if (!fromSettings) TextButton(onPressed: finish, child: const Text('Do this later')),
        ],
      ),
    );
  }
}

class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.service});

  final PortalService service;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final status = state.status(service);
    final chip = switch (status) {
      ConnectionStatus.connected => const StatusChip('Connected', strong: true),
      ConnectionStatus.expired => const StatusChip('Expired', warning: true),
      ConnectionStatus.signedOut => const StatusChip('Sign in'),
    };
    return RowTile(
      title: service.title,
      subtitle: service.description,
      badge: service.title[0],
      trailing: chip,
      onTap: () async {
        if (status == ConnectionStatus.connected) {
          final out = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text('Sign out of ${service.title}?'),
              content: Text(
                'This removes its login from this device. Your Microsoft sign-in stays, so signing back in is '
                'quick. To remove every sign-in, use Erase everything in Settings.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                FilledButton(
                  style: compactButton,
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          );
          if (out == true) await state.signOut(service);
        } else {
          context.push('/signin/${service.name}');
        }
      },
    );
  }
}
