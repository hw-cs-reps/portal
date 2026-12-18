import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../services/portal_service.dart';
import '../widgets/common.dart';
import 'onboarding.dart';

const repoUrl = 'https://github.com/AdamAlNajar/MYHWU-Unofficial';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final accounts = PortalService.values
        .map(
          (s) =>
              '${s.title}: ${switch (state.status(s)) {
                ConnectionStatus.connected => 'on',
                ConnectionStatus.expired => 'expired',
                ConnectionStatus.signedOut => 'off',
              }}',
        )
        .join(' · ');

    return Scaffold(
      appBar: AppBar(title: const Text('Profile & settings')),
      body: PageList(
        children: [
          Row(
            children: [
              CircleAvatar(radius: 30, child: Text(state.name.isEmpty ? '?' : state.name[0].toUpperCase())),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.name.isEmpty ? 'Student' : state.name,
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text([if (state.programme.isNotEmpty) state.programme, state.campusName].join(' · ')),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => context.push('/setup'),
              ),
            ],
          ),
          RowTile(
            title: 'Connected accounts',
            subtitle: accounts,
            icon: Icons.key_outlined,
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectScreen(fromSettings: true))),
          ),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Deadline reminders'),
                  subtitle: const Text('Coming soon'),
                  value: state.deadlineReminders,
                  onChanged: (v) => state.update((s) => s.deadlineReminders = v),
                ),
                SwitchListTile(
                  title: const Text('Hide grades'),
                  subtitle: const Text('Show •• until you tap'),
                  value: state.hideGrades,
                  onChanged: (v) => state.update((s) => s.hideGrades = v),
                ),
              ],
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Appearance', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.system, label: Text('System')),
                      ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                    ],
                    selected: {state.themeMode},
                    onSelectionChanged: (v) => state.update((s) => s.themeMode = v.first),
                  ),
                ],
              ),
            ),
          ),
          RowTile(title: 'About & contribute', icon: Icons.info_outline, onTap: () => context.go('/more/about')),
          const SizedBox(height: 6),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Erase MyHWU from this phone?'),
                  content: const Text(
                    'This signs you out of every service and deletes your settings. It can\'t be undone.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Erase')),
                  ],
                ),
              );
              if (ok == true) await state.eraseEverything();
            },
            child: const Text('Sign out & erase data on this phone'),
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: PageList(
        children: [
          const SizedBox(height: 8),
          Center(
            child: SvgPicture.asset(
              'assets/images/hwu-crest.svg',
              width: 72,
              height: 72,
              semanticsLabel: 'Heriot-Watt University crest',
            ),
          ),
          Center(
            child: Text('MyHWU', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const Center(child: Note('BSD 2-Clause licence')),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Community-built', style: TextStyle(fontWeight: FontWeight.w700)),
                  SizedBox(height: 4),
                  Text(
                    'Made by students, for students. Not affiliated with Heriot-Watt University or the Student Union. '
                    'Links, contacts and announcements live on GitHub, so anyone can fix them.',
                  ),
                ],
              ),
            ),
          ),
          FilledButton(onPressed: () => openUrl(context, repoUrl), child: const Text('Contribute on GitHub')),
          RowTile(
            title: 'Report a broken link',
            subtitle: 'Opens a GitHub issue',
            icon: Icons.link_off,
            onTap: () => openUrl(context, '$repoUrl/issues/new?title=Broken%20link'),
          ),
          const RowTile(
            title: 'Privacy',
            subtitle: 'Everything stays on your phone. No accounts, no tracking.',
            icon: Icons.privacy_tip_outlined,
          ),
          RowTile(
            title: 'Open-source licences',
            icon: Icons.description_outlined,
            onTap: () => showLicensePage(context: context, applicationName: 'MyHWU'),
          ),
        ],
      ),
    );
  }
}
