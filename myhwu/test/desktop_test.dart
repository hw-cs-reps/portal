import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/app.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/platform.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/data/content_repository.dart';
import 'package:myhwu/data/models.dart';
import 'package:myhwu/data/timetable.dart';
import 'package:myhwu/features/profile.dart';
import 'package:myhwu/features/search.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:myhwu/services/ics.dart';
import 'package:myhwu/widgets/announcement_carousel.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeContent extends ContentRepository {
  FakeContent() : super(client: MockClient((_) async => http.Response('', 404)));

  @override
  Future<List<LinkGroup>> linkGroups() async => const [];

  @override
  Future<List<Guide>> guides() async => const [];

  @override
  Future<List<Contact>> contacts() async => const [];

  @override
  Future<List<Announcement>> announcements() async => const [];

  @override
  Future<List<Campus>> campuses() async => const [];
}

Announcement post(int i) => Announcement(
  id: 'a$i',
  title: 'Announcement $i',
  body: 'Body $i',
  date: DateTime.now().subtract(Duration(hours: i)),
  source: 'Canvas',
);

void wideWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => Device.debugDesktop = true);
  tearDown(() {
    Device.debugDesktop = null;
    Device.debugLinux = null;
  });

  test('.ics: UTC times, escaped text, folded long lines, stable IDs', () {
    final start = DateTime.utc(2027, 1, 12, 9);
    final ics = buildIcs([
      ClassSession(
        id: 'F28DA|Lab|Mon 09:00',
        courseCode: 'F28DA',
        courseName: 'Data Structures; Algorithms, and a very long course name that goes on and on',
        type: 'Lab',
        start: start,
        end: start.add(const Duration(hours: 2)),
        room: 'EM 2.50',
        building: 'Earl Mountbatten',
      ),
    ], now: DateTime.utc(2027, 1, 1));
    expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(ics, endsWith('END:VCALENDAR\r\n'));
    expect(ics, contains('DTSTART:20270112T090000Z'));
    expect(ics, contains('DTEND:20270112T110000Z'));
    expect(ics, contains('UID:F28DA-Lab-Mon-09-00@myhwu'));
    expect(ics, contains(r'Data Structures\; Algorithms\, and'));
    for (final line in ics.split('\r\n')) {
      expect(line.length, lessThanOrEqualTo(75));
    }
  });

  testWidgets('wide window: side rail, Ctrl+K search, no phone-only settings', (tester) async {
    wideWindow(tester);
    SharedPreferences.setMockInitialValues({'onboarded': true});
    final state = AppState(await SharedPreferences.getInstance(), content: FakeContent());
    await tester.pumpWidget(MyHwuApp(state: state));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byTooltip('Refresh'), findsOneWidget); // no pull-to-refresh with a mouse

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow window keeps the bottom bar', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'onboarded': true});
    final state = AppState(await SharedPreferences.getInstance(), content: FakeContent());
    await tester.pumpWidget(MyHwuApp(state: state));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('settings: export instead of calendar sync; Linux reminder note', (tester) async {
    wideWindow(tester);
    Device.debugLinux = true;
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance(), content: FakeContent());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add timetable to my calendar'), findsNothing);
    await tester.scrollUntilVisible(find.text('Export timetable (.ics)').hitTestable(), 100);
    expect(find.text('On Linux, reminders show while MyHWU is open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('carousel has previous/next buttons for the mouse', (tester) async {
    wideWindow(tester);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance(), content: FakeContent());
    state.courses = const [CanvasCourse(id: 'c1', name: 'Data', code: 'F28DA')];
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: AnnouncementCarousel(items: [post(1), post(2), post(3)])),
        ),
      ),
    );
    int page() => tester.widget<PageView>(find.byType(PageView)).controller!.page!.round();
    await tester.tap(find.byTooltip('Next announcement'));
    await tester.pumpAndSettle();
    expect(page(), 1);
    await tester.tap(find.byTooltip('Previous announcement'));
    await tester.pumpAndSettle();
    expect(page(), 0);
    await tester.pumpWidget(const SizedBox());
  });
}
