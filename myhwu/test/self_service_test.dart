import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/features/official_results.dart';
import 'package:myhwu/features/onboarding.dart';
import 'package:myhwu/services/portal_service.dart';
import 'package:myhwu/services/self_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

({String text, bool head}) th(String t) => (text: t, head: true);
({String text, bool head}) td(String t) => (text: t, head: false);

/// Older Banner: details in a two-column table of headings and values.
final personalPage = CapturedPage(
  url: 'https://banner.hw.ac.uk/pls/PROD/bwgkogad.P_SelectAtypView',
  title: 'Personal Information',
  text: 'Personal Information\nStudent ID: H00123456',
  tables: [
    (
      caption: 'Student details',
      rows: [
        [th('Name:'), td('BLOGGS, Jo')],
        [th('Programme:'), td('BSc Computer Science')],
        [th('Campus:'), td('Edinburgh Campus')],
        [th('Year of Study:'), td('3')],
      ],
    ),
  ],
);

/// Newer Banner: labelled fields, first name and surname apart.
final profilePage = CapturedPage(
  url: 'https://banner.hw.ac.uk/StudentSelfService/ssb/studentProfile',
  title: 'Student Profile',
  text: '',
  pairs: [('First Name', 'Jo'), ('Last Name', 'Bloggs'), ('Campus', 'Dubai'), ('University Email', 'jb1@hw.ac.uk')],
);

/// A results table, the way a UK university lists a year's courses.
final resultsPage = CapturedPage(
  url: 'https://banner.hw.ac.uk/pls/PROD/bwskogrd.P_ViewGrde',
  title: 'Final Grades',
  text: '',
  tables: [
    (
      caption: 'Navigation',
      rows: [
        [td('Home'), td('Help')],
      ],
    ),
    (
      caption: '2025/26 Semester 1',
      rows: [
        [th('Course Code'), th('Course Title'), th('Credits'), th('Mark'), th('Grade')],
        [td('F28DA'), td('Data Structures & Algorithms'), td('15'), td('68'), td('B')],
        [td('F28PL'), td('Programming Languages'), td('15'), td('72'), td('A')],
      ],
    ),
  ],
);

Future<AppState> makeState({Future<SelfServiceData> Function()? fetch, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return AppState(await SharedPreferences.getInstance(), selfServiceFetch: fetch);
}

void main() {
  test('details from older Banner tables, names turned round', () {
    final p = parseProfile([personalPage]);
    expect(p['name'], 'Jo Bloggs');
    expect(p['programme'], 'BSc Computer Science');
    expect(p['campus'], 'Edinburgh Campus');
    expect(p['year'], '3');
    expect(p['studentId'], 'H00123456'); // from a "Label: value" line
  });

  test('details from newer Banner labels, first name and surname joined', () {
    final p = parseProfile([profilePage]);
    expect(p['name'], 'Jo Bloggs');
    expect(p['campus'], 'Dubai');
    expect(p['email'], 'jb1@hw.ac.uk');
  });

  test('results: only tables with a grade or mark column, with each column found', () {
    final r = parseResults([resultsPage, resultsPage]); // the same page twice is kept once
    expect(r, hasLength(1));
    final t = r.single;
    expect(t.title, '2025/26 Semester 1');
    expect(t.rows, hasLength(2));
    expect(t.rows.first[t.codeCol], 'F28DA');
    expect(t.rows.first[t.titleCol], 'Data Structures & Algorithms');
    expect(t.rows.first[t.markCol], '68');
    expect(t.rows.first[t.gradeCol], 'B');
    expect(t.rows.first[t.creditCol], '15');
  });

  test('only reads: links that change things or sign out are never followed', () {
    const h = 'banner.hw.ac.uk';
    expect(isUsefulLink('Academic Transcript', 'https://$h/pls/PROD/bwskotrn.P_ViewTermTran', host: h), isTrue);
    expect(
      isUsefulLink('Personal Information', 'https://$h/pls/PROD/twbkwbis.P_GenMenu?name=bmenu.P_GenMnu', host: h),
      isTrue,
    );
    expect(isUsefulLink('View Grades', 'https://$h/StudentSelfService/ssb/studentGrades', host: h), isTrue);
    for (final bad in [
      'Sign Out',
      'Update Addresses',
      'Pay Fees',
      'Change PIN',
      'Register for classes',
      'Add or Drop',
    ]) {
      expect(isUsefulLink(bad, 'https://$h/x?records=1', host: h), isFalse, reason: bad);
    }
    expect(isUsefulLink('Grades', 'https://evil.example/grades', host: h), isFalse);
    expect(isUsefulLink('Grades', 'http://$h/grades', host: h), isFalse);
  });

  test('titles are never taken as a name', () {
    CapturedPage named(String v) => CapturedPage(url: '', title: '', text: '', pairs: [('Name', v)]);
    expect(parseProfile([named('Mr Jo Bloggs')])['name'], 'Jo Bloggs');
    expect(parseProfile([named('Mr Jo Bloggs')])['firstName'], 'Jo');
    expect(parseProfile([named('BLOGGS, Dr. Jo')])['name'], 'Jo Bloggs');
    expect(parseProfile([named('Mr')]).containsKey('name'), isFalse);
    final split = CapturedPage(
      url: '',
      title: '',
      text: '',
      pairs: [('Name', 'Mr Mohammed Bloggs'), ('Preferred First Name', 'Mo')],
    );
    expect(parseProfile([split])['firstName'], 'Mo');
    expect(AppState.firstNameFrom({'name': 'Mrs Ann Lee'}), 'Ann');
  });

  test('no name in the greeting while Self Service is read, and "Mr" saved before is repaired', () async {
    final done = Completer<SelfServiceData>();
    final s = await makeState(fetch: () => done.future);
    s.name = 'Jo';
    s.setStatus(PortalService.selfService, ConnectionStatus.connected);
    final sync = s.syncSelfService(force: true);
    expect(s.greetingName, '');
    done.complete(
      SelfServiceData(
        profile: parseProfile([
          CapturedPage(url: '', title: '', text: '', pairs: [('Name', 'Mr Jo Bloggs')]),
        ]),
        results: const [],
        fetched: DateTime.now(),
      ),
    );
    await sync;
    expect(s.greetingName, 'Jo');

    final old = await makeState(
      prefs: {
        'name': 'Mr',
        'selfService': jsonEncode(
          SelfServiceData(profile: const {'name': 'Mr Jo Bloggs'}, results: const [], fetched: DateTime.now()).toJson(),
        ),
      },
    );
    expect(old.name, 'Jo');
    expect(old.selfService!.profile['name'], 'Jo Bloggs');
  });

  test('campus names from Self Service match MyHWU\'s campuses', () {
    expect(AppState.matchCampus('Edinburgh Campus'), 'edinburgh');
    expect(AppState.matchCampus('Riccarton'), 'edinburgh');
    expect(AppState.matchCampus('Heriot-Watt Dubai'), 'dubai');
    expect(AppState.matchCampus('Putrajaya'), 'malaysia');
    expect(AppState.matchCampus('Scottish Borders Campus, Galashiels'), 'borders');
    expect(AppState.matchCampus('Somewhere'), isNull);
  });

  test('reading Self Service fills in the profile: nothing typed', () async {
    final data = SelfServiceData(
      profile: parseProfile([personalPage]),
      results: parseResults([resultsPage]),
      fetched: DateTime.now(),
      pages: 2,
    );
    final s = await makeState(fetch: () async => data);
    s.setStatus(PortalService.selfService, ConnectionStatus.connected);
    s.campusId = 'dubai';
    await s.syncSelfService(force: true);
    expect(s.name, 'Jo');
    expect(s.programme, 'BSc Computer Science');
    expect(s.campusId, 'edinburgh');
    expect(s.profileFromSelfService, isTrue);
    expect(s.selfService!.hasResults, isTrue);

    // Kept on the device for next time.
    final again = AppState(await SharedPreferences.getInstance());
    expect(again.selfService!.results.single.rows, hasLength(2));
  });

  test('a read that finds no results keeps the earlier ones', () async {
    var calls = 0;
    final s = await makeState(
      fetch: () async => SelfServiceData(
        profile: const {},
        results: calls++ == 0 ? parseResults([resultsPage]) : const [],
        fetched: DateTime.now(),
      ),
    );
    s.setStatus(PortalService.selfService, ConnectionStatus.connected);
    await s.syncSelfService(force: true);
    await s.syncSelfService(force: true);
    expect(s.selfService!.hasResults, isTrue);
  });

  test('signing out of Self Service removes the results', () async {
    final s = await makeState(
      fetch: () async =>
          SelfServiceData(profile: const {}, results: parseResults([resultsPage]), fetched: DateTime.now()),
    );
    s.setStatus(PortalService.selfService, ConnectionStatus.connected);
    await s.syncSelfService(force: true);
    await s.forgetData(PortalService.selfService);
    expect(s.selfService, isNull);
  });

  Widget wrap(AppState s, Widget home) => AppScope(
    state: s,
    child: MaterialApp(theme: buildTheme(Brightness.light), home: home),
  );

  testWidgets('official results show in the app, hidden when grades are hidden', (tester) async {
    final s = await makeState();
    s.applySelfService(
      SelfServiceData(profile: const {}, results: parseResults([resultsPage]), fetched: DateTime.now()),
    );
    s.setStatus(PortalService.selfService, ConnectionStatus.connected);
    await tester.pumpWidget(wrap(s, const OfficialResultsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('2025/26 Semester 1'), findsOneWidget);
    expect(find.text('F28DA · Data Structures & Algorithms'), findsOneWidget);
    expect(find.text('68 · B'), findsOneWidget);
    expect(find.text('Credits: 15'), findsNWidgets(2));

    s.update((x) => x.hideGrades = true);
    await tester.pumpAndSettle();
    expect(find.text('68 · B'), findsNothing);
    expect(find.text('••'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('setup has nothing to type: details come from Self Service', (tester) async {
    final s = await makeState();
    await tester.pumpWidget(wrap(s, const SetupScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Fill in from Self Service'), findsOneWidget);

    s.applySelfService(
      SelfServiceData(profile: parseProfile([personalPage]), results: const [], fetched: DateTime.now()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Jo Bloggs'), findsOneWidget);
    expect(find.text('BSc Computer Science'), findsOneWidget);
    expect(find.textContaining('From Student Self Service'), findsOneWidget);
    expect(find.text('Campus'), findsOneWidget); // the detail, not the campus picker heading twice
    expect(tester.takeException(), isNull);
  });
}
