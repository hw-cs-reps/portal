import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/theme.dart';
import 'features/canvas.dart';
import 'features/materials.dart';
import 'features/search.dart';
import 'features/study.dart';
import 'features/home.dart';
import 'features/hubs.dart';
import 'features/official_results.dart';
import 'features/onboarding.dart';
import 'features/profile.dart';
import 'features/schedule.dart';
import 'features/sign_in.dart';
import 'features/tools.dart';
import 'services/portal_service.dart';

class MyHwuApp extends StatefulWidget {
  const MyHwuApp({super.key, required this.state});

  final AppState state;

  @override
  State<MyHwuApp> createState() => _MyHwuAppState();
}

class _MyHwuAppState extends State<MyHwuApp> with WidgetsBindingObserver {
  late final GoRouter _router = buildRouter(widget.state);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Each time the app comes back: top up reminders (iOS keeps only 64, so the
  /// list rolls forward) and pick up timetable changes (at most twice a day).
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    widget.state.rescheduleReminders();
    widget.state.syncTimetable();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) => MaterialApp.router(
          title: 'MyHWU',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: widget.state.themeMode,
          routerConfig: _router,
        ),
      ),
    );
  }
}

const _onboardingPaths = ['/welcome', '/setup', '/connect', '/signin', '/browse'];

GoRouter buildRouter(AppState state) {
  GoRoute sub(String path, Widget Function(GoRouterState s) page) =>
      GoRoute(path: path, builder: (context, s) => page(s));

  return GoRouter(
    // Developers can open a screen directly, e.g.
    // `flutter run --dart-define=MYHWU_START=/signin/canvas`. Release builds
    // always start on Home.
    initialLocation: kReleaseMode ? '/home' : const String.fromEnvironment('MYHWU_START', defaultValue: '/home'),
    refreshListenable: state,
    redirect: (context, s) {
      final loc = s.matchedLocation;
      if (!state.onboarded && !_onboardingPaths.any(loc.startsWith)) return '/welcome';
      return null;
    },
    routes: [
      sub('/welcome', (_) => const WelcomeScreen()),
      sub('/setup', (_) => const SetupScreen()),
      sub('/connect', (_) => const ConnectScreen()),
      sub('/signin/:service', (s) {
        final service = PortalService.values.firstWhere(
          (e) => e.name == s.pathParameters['service'],
          orElse: () => PortalService.canvas,
        );
        return SignInScreen(service: service);
      }),
      sub(
        '/browse/:service',
        (s) => SignInScreen(
          service: PortalService.values.firstWhere((e) => e.name == s.pathParameters['service']),
          browseOnly: true,
          startUrl: s.uri.queryParameters['url'],
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, s, shell) => MainShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [sub('/home', (_) => const HomeScreen())]),
          StatefulShellBranch(routes: [sub('/schedule', (_) => const TimetableScreen())]),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/canvas',
                builder: (context, s) => const CanvasScreen(),
                routes: [
                  sub('assignments', (_) => const AssignmentsScreen()),
                  sub('grades', (_) => const GradesScreen()),
                  sub('course/:id', (s) => CourseScreen(courseId: s.pathParameters['id']!)),
                  sub('course/:id/materials', (s) => MaterialsScreen(courseId: s.pathParameters['id']!)),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/more',
                builder: (context, s) => const MoreScreen(),
                routes: [
                  sub('m365', (_) => const M365Screen()),
                  sub('resources', (_) => const ResourcesScreen()),
                  sub('announcements', (s) => AnnouncementsScreen(courseId: s.uri.queryParameters['course'])),
                  sub('campus', (_) => const CampusLifeScreen()),
                  sub('links', (_) => const QuickLinksScreen()),
                  sub('exams', (_) => const ExamsScreen()),
                  sub('results', (_) => const OfficialResultsScreen()),
                  sub('macs', (_) => const MacsScreen()),
                  sub('contacts', (_) => const ContactsScreen()),
                  sub('guide/:id', (s) => GuideScreen(guideId: s.pathParameters['id']!)),
                  sub('profile', (_) => const ProfileScreen()),
                  sub('about', (_) => const AboutScreen()),
                  sub(
                    'study',
                    (s) => StudyHelperScreen(
                      exam: s.uri.queryParameters['exam'],
                      courseId: s.uri.queryParameters['course'],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// The main tabs: Home, Schedule, Canvas, More. A bottom bar on phones and
/// narrow windows; a side rail on wider windows (Material's "expanded" size,
/// 840 px and up), which keeps them in reach of the mouse and out of the way
/// of content.
class MainShell extends StatelessWidget {
  const MainShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _tabs = [
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.calendar_month_outlined, Icons.calendar_month, 'Schedule'),
    (Icons.school_outlined, Icons.school, 'Canvas'),
    (Icons.more_horiz, Icons.more_horiz, 'More'),
  ];

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 840;
    final body = CallbackShortcuts(
      // Keyboard shortcuts, mostly for computers: Ctrl+K to search,
      // Ctrl+1 to 4 for the tabs.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => openSearch(context),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => openSearch(context),
        for (var i = 0; i < _tabs.length; i++)
          SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () => _go(i),
      },
      child: Focus(autofocus: true, child: shell),
    );
    if (!wide) {
      return Scaffold(
        body: body,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: _go,
          destinations: [
            for (final (icon, selected, label) in _tabs)
              NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
          ],
        ),
      );
    }
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: width >= 1200,
            selectedIndex: shell.currentIndex,
            onDestinationSelected: _go,
            labelType: width >= 1200 ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Tooltip(
                message: 'Search (Ctrl+K)',
                child: FloatingActionButton.small(
                  heroTag: null,
                  elevation: 0,
                  onPressed: () => openSearch(context),
                  child: const Icon(Icons.search),
                ),
              ),
            ),
            destinations: [
              for (final (icon, selected, label) in _tabs)
                NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ],
      ),
    );
  }
}
