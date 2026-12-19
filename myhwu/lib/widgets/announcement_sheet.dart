import 'package:material_ui/material_ui.dart';

import '../core/open_link.dart';
import '../data/models.dart';
import 'common.dart';

/// Shows an announcement in full without leaving the app, with a link to
/// the original when there is one.
Future<void> showAnnouncement(BuildContext context, Announcement a) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.6,
    minChildSize: 0.3,
    maxChildSize: 0.95,
    builder: (context, scroll) => ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(a.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Note('${a.source} · ${timeAgo(a.date)}'),
        const SizedBox(height: 14),
        SelectableText(a.body.trim().isEmpty ? 'No details.' : a.body.trim()),
        if (a.url != null) ...[
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => openUrl(context, a.url!),
            icon: const Icon(Icons.open_in_new),
            label: Text(a.source == 'MyHWU' ? 'Open link' : 'Open in Canvas'),
          ),
        ],
      ],
    ),
  ),
);
