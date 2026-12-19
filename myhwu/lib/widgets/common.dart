import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../core/open_link.dart';

/// Standard page body: a padded, scrolling column.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.onRefresh});

  static const maxWidth = 760.0;

  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    // On wide windows, keep lines a comfortable length to read instead of
    // stretching cards across the whole screen.
    final side = ((MediaQuery.sizeOf(context).width - maxWidth) / 2).clamp(16.0, double.infinity);
    final list = ListView(
      padding: EdgeInsets.fromLTRB(side, 16, side, 24),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
      ],
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// A bordered row: icon or badge, title, subtitle, trailing widget.
class RowTile extends StatelessWidget {
  const RowTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.badge,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final String? badge;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget? leading;
    if (badge != null) {
      leading = CircleAvatar(
        radius: 18,
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        child: Text(badge!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      );
    } else if (icon != null) {
      leading = Icon(icon, color: scheme.primary);
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: leading,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: trailing ?? (onTap != null ? const Icon(Icons.chevron_right) : null),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

/// A web link row. Long-press calls [onLongPress], used to pin links to Home.
class LinkTile extends StatelessWidget {
  const LinkTile(this.link, {super.key, this.pinned = false, this.onLongPress});

  final LinkItem link;
  final bool pinned;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return RowTile(
      title: link.title,
      subtitle: link.subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pinned) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.push_pin, size: 18)),
          const Icon(Icons.open_in_new, size: 20),
        ],
      ),
      onTap: () => openUrl(context, link.url),
      onLongPress: onLongPress,
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.strong = false, this.warning = false});

  final String label;
  final bool strong;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = warning
        ? scheme.errorContainer
        : strong
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest;
    final fg = warning
        ? scheme.onErrorContainer
        : strong
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// Highlighted card for the most important thing on a screen.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.eyebrow, required this.title, this.subtitle, this.onTap});

  final String eyebrow;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      color: scheme.primaryContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: text.labelMedium?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: text.titleMedium?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: text.bodyMedium?.copyWith(color: scheme.onPrimaryContainer)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown where a screen has nothing yet, with one clear next step.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 10),
            Text(
              title,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(message, style: text.bodyMedium, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

class CodeBlock extends StatelessWidget {
  const CodeBlock(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SelectableText(
              code,
              style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: scheme.onInverseSurface, height: 1.45),
            ),
          ),
          IconButton(
            tooltip: 'Copy',
            onPressed: () => copyText(context, code),
            icon: Icon(Icons.copy, size: 18, color: scheme.onInverseSurface),
          ),
        ],
      ),
    );
  }
}

/// Builds from a content future with simple loading and error states.
class ContentBuilder<T> extends StatefulWidget {
  const ContentBuilder({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  @override
  State<ContentBuilder<T>> createState() => _ContentBuilderState<T>();
}

class _ContentBuilderState<T> extends State<ContentBuilder<T>> {
  late Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasData) return widget.builder(context, snap.data as T);
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => _future = widget.load()),
              child: const Text('Couldn\'t load this. Tap to retry.'),
            ),
          );
        }
        return const Center(child: CircularProgressIndicator());
      },
    );
  }
}

String formatDue(DateTime? d, {DateTime? now}) {
  if (d == null) return 'No due date';
  final today = now ?? DateTime.now();
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final time = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  final dayDiff = DateTime(d.year, d.month, d.day).difference(DateTime(today.year, today.month, today.day)).inDays;
  if (dayDiff == 0) return 'Today · $time';
  if (dayDiff == 1) return 'Tomorrow · $time';
  return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]} · $time';
}

String timeAgo(DateTime d, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(d);
  if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  return '${d.day}/${d.month}/${d.year}';
}
