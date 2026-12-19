import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/platform.dart';
import '../core/theme.dart';
import '../core/open_link.dart';
import '../services/portal_service.dart';
import '../services/reminders.dart';
import '../widgets/common.dart';
import 'desktop_files.dart';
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
                      state.selfService?.profile['name'] ?? (state.name.isEmpty ? 'Student' : state.name),
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        ?state.selfService?.profile['studentId'],
                        if (state.programme.isNotEmpty) state.programme,
                        state.campusName,
                      ].join(' · '),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Your details',
                icon: const Icon(Icons.badge_outlined),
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
                if (Device.deviceCalendar)
                  SwitchListTile(
                    title: const Text('Add timetable to my calendar'),
                    subtitle: const Text('A "MyHWU timetable" calendar, updated on every sync'),
                    value: state.calendarSync,
                    onChanged: (v) async {
                      final err = await state.setCalendarSync(v);
                      if (err != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                      }
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: const Text('Export timetable (.ics)'),
                  subtitle: Text(
                    Device.isDesktop
                        ? 'Saves to Downloads for Outlook, Google Calendar or Thunderbird. Import again after changes.'
                        : 'For Outlook or another calendar app',
                  ),
                  onTap: () => exportTimetable(context),
                ),
                if (Device.isDesktop && !Device.scheduledNotifications)
                  const ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('On Linux, reminders show while MyHWU is open'),
                    subtitle: Text(
                      'Linux can\'t deliver them while the app is closed. Leave MyHWU running in the background.',
                    ),
                  ),
                SwitchListTile(
                  title: const Text('Class reminders'),
                  subtitle: Text(
                    state.classReminders
                        ? '${state.reminderMinutes} min before each class'
                              '${state.reminders != null ? ' · ${state.remindersScheduled} set' : ''}'
                        : 'Off',
                  ),
                  value: state.classReminders,
                  onChanged: (v) async {
                    if (v && state.reminders != null) await state.reminders!.requestPermission();
                    await state.setReminders(enabled: v);
                  },
                ),
                if (state.classReminders) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in reminderChoices)
                          ChoiceChip(
                            label: Text(m == 60 ? '1 hour' : '$m min'),
                            selected: state.reminderMinutes == m,
                            onSelected: (_) => state.setReminders(minutes: m),
                          ),
                      ],
                    ),
                  ),
                  const _ExactAlarmRow(),
                ],
                SwitchListTile(
                  title: const Text('New mark alerts'),
                  subtitle: const Text('When a lecturer releases a mark in Canvas. Checked a few times a day.'),
                  value: state.markAlerts,
                  onChanged: state.setMarkAlerts,
                ),
                SwitchListTile(
                  title: const Text('Deadline reminders'),
                  subtitle: Text(
                    state.deadlineReminders
                        ? 'Before Canvas work is due: ${state.deadlineLeads.map(deadlineLeadLabel).join(', ')}'
                        : 'Off',
                  ),
                  value: state.deadlineReminders,
                  onChanged: (v) async {
                    if (v && state.reminders != null) await state.reminders!.requestPermission();
                    await state.setReminders(deadlines: v);
                  },
                ),
                if (state.deadlineReminders)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in deadlineChoices)
                          FilterChip(
                            label: Text(deadlineLeadLabel(m)),
                            selected: state.deadlineLeads.contains(m),
                            onSelected: (on) {
                              final next = on ? [...state.deadlineLeads, m] : (state.deadlineLeads.toList()..remove(m));
                              if (next.isNotEmpty) state.setReminders(deadlineLeads: next);
                            },
                          ),
                      ],
                    ),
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
                  title: const Text('Erase MyHWU from this device?'),
                  content: const Text(
                    'This signs you out of every service and deletes your settings. It can\'t be undone.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(
                      style: compactButton,
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Erase'),
                    ),
                  ],
                ),
              );
              if (ok == true) await state.eraseEverything();
            },
            child: const Text('Sign out & erase data on this device'),
          ),
        ],
      ),
    );
  }
}

/// Android 12+ may delay reminders by a few minutes unless exact alarms are
/// allowed. Shows a fix when they aren't.
class _ExactAlarmRow extends StatefulWidget {
  const _ExactAlarmRow();

  @override
  State<_ExactAlarmRow> createState() => _ExactAlarmRowState();
}

class _ExactAlarmRowState extends State<_ExactAlarmRow> with WidgetsBindingObserver {
  bool? _exact;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the system settings page.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final state = AppScope.read(context);
    final r = state.reminders;
    if (r == null) return;
    final exact = await r.canBeExact();
    if (!mounted) return;
    if (exact != _exact && _exact == false) await state.rescheduleReminders();
    if (mounted) setState(() => _exact = exact);
  }

  @override
  Widget build(BuildContext context) {
    if (_exact != false) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.alarm),
      title: const Text('Reminders may be a few minutes late'),
      subtitle: const Text('Allow alarms & reminders so they arrive on time.'),
      trailing: TextButton(
        onPressed: () => AppScope.read(context).reminders?.requestExact(),
        child: const Text('Allow'),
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
            subtitle: 'Everything stays on your device. No accounts, no tracking.',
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
