import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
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

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final AppState _state = AppScope.read(context);
  late final _name = TextEditingController(text: _state.name);
  late final _programme = TextEditingController(text: _state.programme);
  late String _campus = _state.campusId;

  @override
  void dispose() {
    _name.dispose();
    _programme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Setup')),
      body: PageList(
        children: [
          Text('STEP 1 OF 2', style: text.labelMedium),
          Text('Where do you study?', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const Note('Picks the right links for your campus. You can change it later in Settings.'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in state.campuses)
                ChoiceChip(
                  label: Text(c.name),
                  selected: _campus == c.id,
                  onSelected: (_) => setState(() => _campus = c.id),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Your first name',
              helperText: 'Only stored on this phone',
              border: OutlineInputBorder(),
            ),
          ),
          TextField(
            controller: _programme,
            decoration: const InputDecoration(
              labelText: 'School / programme',
              hintText: 'e.g. MACS · Computer Science',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () {
              state.update((s) {
                s.name = _name.text.trim();
                s.programme = _programme.text.trim();
                s.campusId = _campus;
              });
              context.go('/connect');
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }
}

/// Step 2 of setup, and the "Connected accounts" page in Settings.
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
            'Your login stays on this phone. MyHWU never sees your password.',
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
              content: const Text('This removes its login from this phone.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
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
