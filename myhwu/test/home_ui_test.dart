import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/content_repository.dart';
import 'package:myhwu/data/models.dart';
import 'package:myhwu/features/home.dart';
import 'package:myhwu/features/search.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:myhwu/services/portal_service.dart';
import 'package:myhwu/widgets/announcement_carousel.dart';
import 'package:shared_preferences/shared_preferences.dart';

Announcement post(int i) => Announcement(
  id: 'a$i',
  title: 'Announcement number $i with a fairly long title that wraps',
  body: 'Details for announcement $i. ' * 8,
  date: DateTime.now().subtract(Duration(hours: i)),
  source: 'Data Structures',
);

/// Fixed content, so tests don't read the bundled files or the network.
class FakeContent extends ContentRepository {
  FakeContent() : super(client: MockClient((_) async => http.Response('', 404)));

  @override
  Future<List<LinkGroup>> linkGroups() async => [
    const LinkGroup(
      id: 'study',
      title: 'Study',
      links: [LinkItem(title: 'Library', url: 'https://www.hw.ac.uk/library', group: 'Study')],
    ),
  ];

  @override
  Future<List<Guide>> guides() async => const [];

  @override
  Future<List<Contact>> contacts() async => const [Contact(name: 'IT Help', email: 'help@example.ac.uk')];

  @override
  Future<List<Announcement>> announcements() async => const [];
}

Future<AppState> makeState() async {
  SharedPreferences.setMockInitialValues({});
  // Offline: content comes from the bundled files.
  final s = AppState(await SharedPreferences.getInstance(), content: FakeContent());
  s.setStatus(PortalService.canvas, ConnectionStatus.connected);
  s.courses = const [CanvasCourse(id: 'c1', name: 'Data Structures', code: 'F28DA')];
  s.upcoming = [
    CanvasAssignment(
      id: '1',
      name: 'Coursework 1: Trees',
      courseId: 'c1',
      url: 'https://canvas.hw.ac.uk/x',
      dueAt: DateTime.now().add(const Duration(days: 2)),
    ),
  ];
  s.canvasAnnouncements = [for (var i = 1; i <= 7; i++) post(i)];
  return s;
}

Widget app(AppState state, Widget home, {double text = 1.3, bool reduceMotion = false}) => AppScope(
  state: state,
  child: MaterialApp(
    theme: buildTheme(Brightness.light),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), disableAnimations: reduceMotion),
      child: child!,
    ),
    home: home,
  ),
);

void smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320 * 3, 568 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

int page(WidgetTester tester) => tester.widget<PageView>(find.byType(PageView)).controller!.page!.round();

void main() {
  testWidgets('home: search, then announcements, then shortcuts; fits a small phone', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    await tester.pumpWidget(app(state, const HomeScreen()));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);

    final searchY = tester.getTopLeft(find.byType(HomeSearchBar)).dy;
    final newsY = tester.getTopLeft(find.byType(AnnouncementCarousel)).dy;
    final shortcutsY = tester.getTopLeft(find.text('Shortcuts')).dy;
    expect(searchY, lessThan(newsY));
    expect(newsY, lessThan(shortcutsY));
    // Five newest only.
    expect(tester.widget<AnnouncementCarousel>(find.byType(AnnouncementCarousel)).items, hasLength(5));
    await tester.pumpWidget(const SizedBox()); // stop the carousel timer
  });

  testWidgets('carousel slides on its own and stops once swiped', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(
      app(await makeState(), Scaffold(body: AnnouncementCarousel(items: [post(1), post(2), post(3)]))),
    );
    expect(page(tester), 0);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(page(tester), 1);

    // The student swipes back: it shouldn't move again by itself.
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(page(tester), 0);
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    expect(page(tester), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('carousel stays still when the phone asks for reduced motion', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(
      app(await makeState(), Scaffold(body: AnnouncementCarousel(items: [post(1), post(2)])), reduceMotion: true),
    );
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    expect(page(tester), 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a slide opens the announcement in full', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(app(await makeState(), Scaffold(body: AnnouncementCarousel(items: [post(1), post(2)]))));
    await tester.tap(find.textContaining('Announcement number 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Details for announcement 1'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search finds assignments, settings and announcements', (tester) async {
    smallPhone(tester);
    final state = await makeState();
    await tester.pumpWidget(app(state, const SearchScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Try'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'trees');
    await tester.pumpAndSettle();
    expect(find.text('Coursework 1: Trees'), findsOneWidget);
    expect(find.text('Assignments'), findsOneWidget); // group heading

    await tester.enterText(find.byType(TextField), 'chatgpt');
    await tester.pumpAndSettle();
    expect(find.text('Study helper'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'library');
    await tester.pumpAndSettle();
    expect(find.text('Links'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzzz nothing');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing found'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('ranking: title starts > title word > anywhere; every word must match', () async {
    const index = [
      SearchHit(kind: SearchKind.page, title: 'About grades', icon: Icons.abc, keywords: ''),
      SearchHit(kind: SearchKind.page, title: 'Results', icon: Icons.abc, keywords: 'grades'),
      SearchHit(kind: SearchKind.page, title: 'Grades', icon: Icons.abc),
      SearchHit(kind: SearchKind.page, title: 'Upgrades', icon: Icons.abc),
    ];
    expect(runSearch(index, 'grades').map((h) => h.title), ['Grades', 'About grades', 'Upgrades', 'Results']);
    expect(runSearch(index, 'about grades').map((h) => h.title), ['About grades']);
    expect(runSearch(index, '   '), isEmpty);
  });
}
