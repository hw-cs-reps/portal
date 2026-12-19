import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../data/models.dart';
import '../widgets/announcement_sheet.dart';
import '../widgets/common.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    RowTile item(String title, String sub, IconData icon, String path) =>
        RowTile(title: title, subtitle: sub, icon: icon, onTap: () => context.go(path));
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: PageList(
        children: [
          const SectionHeader('Study'),
          item('Grades', 'Coursework marks', Icons.insights_outlined, '/canvas/grades'),
          item('Official results', 'From Student Self Service', Icons.workspace_premium_outlined, '/more/results'),
          item('Exams', 'Timetables, resits', Icons.event_note_outlined, '/more/exams'),
          item('Revise with AI', 'Summaries, plans and practice questions', Icons.auto_awesome_outlined, '/more/study'),
          const SectionHeader('University'),
          item('Microsoft 365', 'Outlook, Teams, OneDrive', Icons.apps_outlined, '/more/m365'),
          item('Resources', 'Library, IT, printing, payments', Icons.inventory_2_outlined, '/more/resources'),
          item('Quick links', 'Every service in one list', Icons.link, '/more/links'),
          item('Contacts', 'Helpdesks & student services', Icons.alternate_email, '/more/contacts'),
          item('Announcements', 'University, Canvas, MyHWU', Icons.campaign_outlined, '/more/announcements'),
          item('Campus life', 'Union, sport, Wi-Fi', Icons.location_city_outlined, '/more/campus'),
          item('MACS toolkit', 'Servers, SSH, past papers', Icons.terminal, '/more/macs'),
          const SectionHeader('You'),
          item('Profile & settings', 'Accounts, reminders, appearance', Icons.settings_outlined, '/more/profile'),
          item('About & contribute', 'GitHub, licence', Icons.info_outline, '/more/about'),
        ],
      ),
    );
  }
}

class M365Screen extends StatelessWidget {
  const M365Screen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Microsoft 365')),
      body: PageList(
        children: [
          RowTile(
            title: 'Outlook',
            subtitle: 'Opens the Outlook app, or the web',
            icon: Icons.mail_outline,
            onTap: () => openAppOrWeb(context, app: 'ms-outlook://', web: 'https://outlook.office.com/mail/'),
          ),
          RowTile(
            title: 'Teams',
            subtitle: 'Meetings and chat',
            icon: Icons.groups_outlined,
            onTap: () => openAppOrWeb(context, app: 'msteams://', web: 'https://teams.microsoft.com/'),
          ),
          RowTile(
            title: 'OneDrive',
            subtitle: 'Your university files',
            icon: Icons.cloud_outlined,
            onTap: () => openAppOrWeb(context, app: 'ms-onedrive://', web: 'https://www.office.com/onedrive'),
          ),
          const SectionHeader('Quick actions'),
          RowTile(
            title: 'View calendar',
            icon: Icons.calendar_today_outlined,
            onTap: () => openUrl(context, 'https://outlook.office.com/calendar/'),
          ),
          RowTile(
            title: 'Set up MFA (Authenticator)',
            subtitle: 'aka.ms/mfasetup',
            icon: Icons.phonelink_lock_outlined,
            onTap: () => openUrl(context, 'https://aka.ms/mfasetup'),
          ),
          RowTile(
            title: 'Email on Linux',
            subtitle: 'Evolution + Exchange Web Services guide',
            icon: Icons.computer,
            onTap: () => context.go('/more/guide/outlook-linux'),
          ),
          const Note('These open Microsoft\'s own apps. MyHWU doesn\'t sign in to Microsoft for you.'),
        ],
      ),
    );
  }
}

/// All community links, grouped. Long-press pins a link to Home.
class ResourcesScreen extends StatelessWidget {
  const ResourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Resources')),
      body: ContentBuilder<List<LinkGroup>>(
        load: state.content.linkGroups,
        builder: (context, groups) => PageList(
          children: [
            for (final g in groups.where((g) => g.id != 'macs')) ...[
              SectionHeader(g.title),
              for (final l in g.links.where((l) => l.campus == null || l.campus == state.campusId))
                LinkTile(l, pinned: state.pinnedLinks.contains(l.url), onLongPress: () => state.togglePin(l.url)),
            ],
            const Note('Long-press a link to pin it to Home.'),
          ],
        ),
      ),
    );
  }
}

class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key, this.courseId});

  /// Opens filtered to one Canvas course.
  final String? courseId;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  /// 'All', 'MyHWU', 'Canvas', or a Canvas course id.
  late String _filter = widget.courseId ?? 'All';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Announcements')),
      body: ContentBuilder<List<Announcement>>(
        load: state.content.announcements,
        builder: (context, repo) {
          final mine = repo.where((a) => a.campus == null || a.campus == state.campusId);
          final all = [...mine, ...state.canvasAnnouncements]..sort((a, b) => b.date.compareTo(a.date));
          final shown = switch (_filter) {
            'All' => all,
            'MyHWU' => all.where((a) => a.courseId == null),
            'Canvas' => all.where((a) => a.courseId != null),
            final id => all.where((a) => a.courseId == id),
          }.toList();
          // Only courses that have posted something get a chip.
          final withNews = [
            for (final c in state.courses)
              if (state.canvasAnnouncements.any((a) => a.courseId == c.id)) c,
          ];
          return PageList(
            onRefresh: state.refreshCanvas,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (id, label) in [
                      ('All', 'All'),
                      ('Canvas', 'Canvas'),
                      ('MyHWU', 'MyHWU'),
                      for (final c in withNews) (c.id, c.code.isNotEmpty ? c.code : c.name),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: _filter == id,
                          onSelected: (_) => setState(() => _filter = id),
                        ),
                      ),
                  ],
                ),
              ),
              if (shown.isEmpty) const Note('Nothing here yet.'),
              for (final a in shown)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => showAnnouncement(context, a),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              ),
                              Note(timeAgo(a.date)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(a.body, maxLines: 4, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 8),
                          StatusChip(a.source),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class CampusLifeScreen extends StatelessWidget {
  const CampusLifeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('Campus life · ${state.campusName}')),
      body: ContentBuilder<List<LinkGroup>>(
        load: state.content.linkGroups,
        builder: (context, groups) {
          final campus = groups.where((g) => g.id == 'campus').expand((g) => g.links);
          return PageList(
            children: [
              for (final l in campus.where((l) => l.campus == null || l.campus == state.campusId)) LinkTile(l),
              RowTile(
                title: 'eduroam Wi-Fi',
                subtitle: 'Connect your devices',
                icon: Icons.wifi,
                onTap: () => openUrl(context, 'https://www.hw.ac.uk/uk/services/is/it-essentials/wifi.htm'),
              ),
              const Note('Campus map, sport and events links are next. Add them to links.json on GitHub.'),
            ],
          );
        },
      ),
    );
  }
}
