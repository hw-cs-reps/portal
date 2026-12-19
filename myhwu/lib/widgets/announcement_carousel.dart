import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';

import '../data/models.dart';
import 'announcement_sheet.dart';
import 'common.dart';

/// The latest announcements, one card at a time, sliding on by themselves.
///
/// Auto-sliding carousels are easy to get wrong (people miss slides, or the
/// card moves while they read it), so this one:
/// - waits [interval] between slides, long enough to read a title and preview;
/// - stops for good once the student swipes or taps, so it never fights them;
/// - pauses while the screen is hidden, the app is in the background or the
///   phone asks for reduced motion;
/// - shows part of the next card and page dots, so it's clear it can be swiped;
/// - tells screen readers which slide is which.
class AnnouncementCarousel extends StatefulWidget {
  const AnnouncementCarousel({super.key, required this.items, this.interval = const Duration(seconds: 6)});

  final List<Announcement> items;
  final Duration interval;

  @override
  State<AnnouncementCarousel> createState() => _AnnouncementCarouselState();
}

class _AnnouncementCarouselState extends State<AnnouncementCarousel> with WidgetsBindingObserver {
  final _pages = PageController(viewportFraction: 0.92);
  Timer? _timer;
  int _page = 0;
  bool _userTookOver = false;
  bool _appVisible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(widget.interval, (_) => _advance());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => _appVisible = s == AppLifecycleState.resumed;

  bool get _mayMove {
    if (_userTookOver || !_appVisible || widget.items.length < 2 || !_pages.hasClients) return false;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return false;
    // Another tab is showing, or a screen is open on top of Home.
    if (!TickerMode.valuesOf(context).enabled) return false;
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  void _advance() {
    if (!mounted || !_mayMove) return;
    final next = (_page + 1) % widget.items.length;
    _pages.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut);
  }

  void _step(int by) {
    _stop();
    final next = (_page + by).clamp(0, widget.items.length - 1);
    _pages.animateToPage(next, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _stop() {
    _userTookOver = true;
    _timer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final scheme = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Column(
      children: [
        SizedBox(
          // Room for a two-line title and a two-line preview at any text size.
          height: (140 * scale).clamp(140, 260),
          child: NotificationListener<ScrollStartNotification>(
            onNotification: (n) {
              if (n.dragDetails != null) _stop(); // a swipe, not an auto-slide
              return false;
            },
            // Let a mouse drag the cards too (Flutter only lets touch by default).
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad}),
              child: PageView.builder(
                controller: _pages,
                padEnds: false,
                itemCount: items.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) => Padding(
                  padding: EdgeInsets.only(right: i == items.length - 1 ? 0 : 8),
                  child: Semantics(
                    label: 'Announcement ${i + 1} of ${items.length}',
                    child: _Slide(
                      items[i],
                      onTap: () {
                        _stop();
                        showAnnouncement(context, items[i]);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (items.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Previous/next for mouse and keyboard users.
                if (Device.isDesktop)
                  IconButton(
                    tooltip: 'Previous announcement',
                    visualDensity: VisualDensity.compact,
                    onPressed: _page == 0 ? null : () => _step(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                ExcludeSemantics(
                  child: Row(
                    children: [
                      for (var i = 0; i < items.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == _page ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: i == _page ? scheme.primary : scheme.outlineVariant,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                ),
                if (Device.isDesktop)
                  IconButton(
                    tooltip: 'Next announcement',
                    visualDensity: VisualDensity.compact,
                    onPressed: _page == items.length - 1 ? null : () => _step(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide(this.a, {required this.onTap});

  final Announcement a;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fresh = DateTime.now().difference(a.date).inDays < 2;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: scheme.secondaryContainer,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.campaign_outlined, size: 18, color: scheme.onSecondaryContainer),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${a.source} · ${timeAgo(a.date)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium?.copyWith(color: scheme.onSecondaryContainer),
                    ),
                  ),
                  if (fresh) const StatusChip('New', strong: true),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                a.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(height: 4),
              Flexible(
                child: Text(
                  a.body.replaceAll(RegExp(r'\s+'), ' ').trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(color: scheme.onSecondaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
