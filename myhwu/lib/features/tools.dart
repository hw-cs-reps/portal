import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/open_link.dart';
import '../data/models.dart';
import '../widgets/common.dart';

/// Every link from the old portal, searchable and filterable.
class QuickLinksScreen extends StatefulWidget {
  const QuickLinksScreen({super.key});

  @override
  State<QuickLinksScreen> createState() => _QuickLinksScreenState();
}

class _QuickLinksScreenState extends State<QuickLinksScreen> {
  String _query = '';
  String? _group;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Quick links')),
      body: ContentBuilder<List<LinkGroup>>(
        load: state.content.linkGroups,
        builder: (context, groups) {
          final q = _query.toLowerCase();
          final links = [
            for (final g in groups)
              if (_group == null || g.id == _group)
                ...g.links.where(
                  (l) =>
                      (l.campus == null || l.campus == state.campusId) &&
                      (q.isEmpty || l.title.toLowerCase().contains(q) || l.url.toLowerCase().contains(q)),
                ),
          ];
          return PageList(
            children: [
              SearchBar(
                hintText: 'Search ${groups.fold<int>(0, (n, g) => n + g.links.length)} services',
                leading: const Icon(Icons.search),
                onChanged: (v) => setState(() => _query = v),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _group == null,
                      onSelected: (_) => setState(() => _group = null),
                    ),
                    for (final g in groups)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(g.title),
                          selected: _group == g.id,
                          onSelected: (_) => setState(() => _group = g.id),
                        ),
                      ),
                  ],
                ),
              ),
              if (links.isEmpty) const Note('No links match.'),
              for (final l in links)
                LinkTile(
                  l,
                  pinned: state.pinnedLinks.contains(l.url),
                  onLongPress: () {
                    state.togglePin(l.url);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(state.pinnedLinks.contains(l.url) ? 'Pinned to Home' : 'Unpinned')),
                    );
                  },
                ),
              const Note('Long-press to pin a link to Home. Broken link? Fix it in links.json on GitHub.'),
            ],
          );
        },
      ),
    );
  }
}

class ExamsScreen extends StatelessWidget {
  const ExamsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Exams')),
      body: ContentBuilder<List<LinkGroup>>(
        load: state.content.linkGroups,
        builder: (context, groups) => PageList(
          children: [
            for (final l in groups.where((g) => g.id == 'exams').expand((g) => g.links)) LinkTile(l),
            RowTile(
              title: 'Past exam papers (MACS)',
              icon: Icons.history_edu_outlined,
              onTap: () => openUrl(context, 'https://www.macs.hw.ac.uk/cs/localinfo/pastpapers/index.htm'),
            ),
            RowTile(
              title: 'Revise with AI',
              subtitle: 'Pick an exam and your course files',
              icon: Icons.auto_awesome_outlined,
              onTap: () => context.go('/more/study'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The old portal's SSH section as a tool: type your username, copy a command.
class MacsScreen extends StatefulWidget {
  const MacsScreen({super.key});

  @override
  State<MacsScreen> createState() => _MacsScreenState();
}

class _MacsScreenState extends State<MacsScreen> {
  late final _user = TextEditingController(text: AppScope.read(context).macsUsername);

  @override
  void dispose() {
    _user.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('MACS toolkit')),
      body: ContentBuilder<(MacsInfo, List<LinkGroup>)>(
        load: () async => (await state.content.macs(), await state.content.linkGroups()),
        builder: (context, data) {
          final (macs, groups) = data;
          return PageList(
            children: [
              const SectionHeader('Connect to MACS servers'),
              TextField(
                controller: _user,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Your username',
                  hintText: 'e.g. aa123',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) {
                  setState(() {});
                  state.update((s) => s.macsUsername = v.trim());
                },
              ),
              CodeBlock(macs.jumpCommand(_user.text)),
              const Note('Then connect to a host with: ssh <host>'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final h in macs.hosts)
                    StatusChip(h.internalOnly ? '${h.name} · internal' : h.name, strong: !h.internalOnly),
                ],
              ),
              Note(macs.notes),
              const SectionHeader('Resources'),
              for (final l in groups.where((g) => g.id == 'macs').expand((g) => g.links)) LinkTile(l),
              RowTile(
                title: 'MACS Help',
                subtitle: 'help@macs.hw.ac.uk',
                icon: Icons.support_agent,
                onTap: () => emailTo(context, 'help@macs.hw.ac.uk'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Contacts')),
      body: ContentBuilder<List<Contact>>(
        load: state.content.contacts,
        builder: (context, contacts) {
          final q = _query.toLowerCase();
          final shown = contacts.where((c) => c.name.toLowerCase().contains(q) || c.email.toLowerCase().contains(q));
          return PageList(
            children: [
              SearchBar(
                hintText: 'Search contacts',
                leading: const Icon(Icons.search),
                onChanged: (v) => setState(() => _query = v),
              ),
              for (final c in shown)
                RowTile(
                  title: c.name,
                  subtitle: c.email,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Copy address',
                        icon: const Icon(Icons.copy),
                        onPressed: () => copyText(context, c.email),
                      ),
                      IconButton(
                        tooltip: 'Email',
                        icon: const Icon(Icons.mail_outline),
                        onPressed: () => emailTo(context, c.email),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key, required this.guideId});

  final String guideId;

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  int _variant = 0;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Guide')),
      body: ContentBuilder<List<Guide>>(
        load: state.content.guides,
        builder: (context, guides) {
          final g = guides.where((g) => g.id == widget.guideId).firstOrNull;
          if (g == null) {
            return PageList(
              children: [
                EmptyState(
                  icon: Icons.menu_book_outlined,
                  title: 'Guide not found',
                  message: 'It may have been moved.',
                  action: 'Back',
                  onAction: () => context.pop(),
                ),
              ],
            );
          }
          return PageList(
            children: [
              Text(g.title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Wrap(
                spacing: 6,
                children: [
                  if (g.testedOn != null) StatusChip('Tested on ${g.testedOn}'),
                  if (g.author != null) StatusChip('By ${g.author}'),
                ],
              ),
              Text(g.summary),
              if (g.variants.isNotEmpty) ...[
                const SectionHeader('1 · Install'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < g.variants.length; i++)
                      ChoiceChip(
                        label: Text(g.variants[i].label),
                        selected: _variant == i,
                        onSelected: (_) => setState(() => _variant = i),
                      ),
                  ],
                ),
                CodeBlock(g.variants[_variant].code),
              ],
              for (var i = 0; i < g.steps.length; i++)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + (g.variants.isEmpty ? 1 : 2)} · ${g.steps[i].title}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(g.steps[i].body),
                      ],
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
