import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/theme.dart';
import 'features/canvas.dart';
import 'features/home.dart';
import 'features/hubs.dart';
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
    initialLocation: '/home',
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
                  sub('announcements', (_) => const AnnouncementsScreen()),
                  sub('campus', (_) => const CampusLifeScreen()),
                  sub('links', (_) => const QuickLinksScreen()),
                  sub('exams', (_) => const ExamsScreen()),
                  sub('macs', (_) => const MacsScreen()),
                  sub('contacts', (_) => const ContactsScreen()),
                  sub('guide/:id', (s) => GuideScreen(guideId: s.pathParameters['id']!)),
                  sub('profile', (_) => const ProfileScreen()),
                  sub('about', (_) => const AboutScreen()),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// Bottom navigation: Home, Schedule, Canvas, More.
class MainShell extends StatelessWidget {
  const MainShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Schedule',
          ),
          NavigationDestination(icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school), label: 'Canvas'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}
