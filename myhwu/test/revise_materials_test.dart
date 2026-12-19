import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/core/theme.dart';
import 'package:myhwu/features/study.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:myhwu/services/materials.dart';
import 'package:myhwu/services/study_pack.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A course laid out the way many lecturers do it: slides, a quiz, a link
/// to another site and a page that links to more slides.
final mixedCourse = CanvasApi(
  cookies: () async => 'x',
  client: MockClient((r) async {
    final path = r.url.path;
    if (path.endsWith('/modules')) {
      return http.Response(
        jsonEncode([
          {
            'id': 1,
            'name': 'Week 3',
            'items': [
              {'id': 30, 'title': 'Week 3 slides.pptx', 'type': 'File', 'content_id': 300},
              {'id': 31, 'title': 'Week 3 quiz', 'type': 'Quiz', 'content_id': 301},
              {
                'id': 32,
                'title': 'Practice on Forms',
                'type': 'ExternalUrl',
                'external_url': 'https://forms.office.com/x',
              },
              {'id': 33, 'title': 'Extra reading', 'type': 'Page', 'page_url': 'extra'},
              {'id': 34, 'title': 'Labs', 'type': 'SubHeader'},
            ],
          },
        ]),
        200,
      );
    }
    if (path.endsWith('/quizzes/301')) {
      return http.Response(
        jsonEncode({
          'title': 'Week 3 quiz',
          'question_count': 10,
          'points_possible': 20,
          'time_limit': 15,
          'description': '<p>Covers <b>hash tables</b>.</p>',
        }),
        200,
      );
    }
    if (path.endsWith('/pages/extra')) {
      return http.Response(
        jsonEncode({
          'title': 'Extra reading',
          'body':
              '<p>See <a href="/courses/c1/files/501/download">slides</a> and '
              '<a href="https://canvas.hw.ac.uk/courses/c1/files/502">notes</a>, '
              'and again <a href="/courses/c1/files/501">slides</a>. '
              'Watch <a href="https://youtu.be/abc">the lecture recording</a>.</p>',
        }),
        200,
      );
    }
    if (path.endsWith('/files/501')) {
      return http.Response(jsonEncode({'id': 501, 'display_name': 'Lecture 4.pptx', 'url': 'https://x/501'}), 200);
    }
    if (path.endsWith('/files/502')) {
      return http.Response(jsonEncode({'id': 502, 'display_name': 'Notes.pdf', 'url': 'https://x/502'}), 200);
    }
    return http.Response('[]', 200);
  }),
);

List<PickedItem> picked() => [
  for (final i in const [
    ModuleItem(id: '30', title: 'Week 3 slides.pptx', type: 'File', contentId: '300'),
    ModuleItem(id: '31', title: 'Week 3 quiz', type: 'Quiz', contentId: '301'),
    ModuleItem(id: '32', title: 'Practice on Forms', type: 'ExternalUrl', externalUrl: 'https://forms.office.com/x'),
    ModuleItem(id: '33', title: 'Extra reading', type: 'Page', pageUrl: 'extra'),
  ])
    (courseId: 'c1', module: 'Week 3', item: i),
];

void main() {
  test('module items know what kind of material they are', () {
    ModuleItem item(String type, {String? content, String? page}) =>
        ModuleItem(id: '1', title: 't', type: type, contentId: content, pageUrl: page);
    expect(item('File', content: '1').studyKind, StudyKind.file);
    expect(item('Quiz', content: '1').studyKind, StudyKind.quiz);
    expect(item('ExternalUrl').studyKind, StudyKind.link);
    expect(item('ExternalTool').studyKind, StudyKind.link);
    expect(item('Page', page: 'p').studyKind, StudyKind.page);
    expect(item('SubHeader').studyKind, isNull);
    expect(StudyKind.link.readable, isFalse);
  });

  test('pages: linked course files are found once each, other courses ignored', () {
    const html =
        '<a href="/courses/c1/files/501/download">a</a>'
        '<a href="https://canvas.hw.ac.uk/courses/c1/files/502?wrap=1">b</a>'
        '<a href="/courses/c1/files/501">again</a>'
        '<a href="/courses/c2/files/999">other course</a>';
    expect(linkedFileIds(html, 'c1'), ['501', '502']);
  });

  test('quizzes: what Canvas shows a student before taking it', () async {
    final info = await mixedCourse.quizInfo('c1', '301');
    expect(info, contains('Quiz: Week 3 quiz'));
    expect(info, contains('Questions: 10'));
    expect(info, contains('Time limit: 15 minutes'));
    expect(info, contains('hash tables'));
  });

  test('pages return the files they link to', () async {
    final p = await mixedCourse.page('c1', 'extra');
    expect(p.fileIds, ['501', '502']);
  });

  test('pack: slides and links inside pages are found; nothing left out', () async {
    final pack = await scanPack(mixedCourse, picked());
    List<String> titles(PartKind k) => [for (final p in pack.where((p) => p.kind == k)) p.title];
    expect(titles(PartKind.slides), ['Week 3 slides.pptx', 'Lecture 4.pptx']);
    expect(titles(PartKind.file), ['Notes.pdf']);
    expect(titles(PartKind.link), ['Practice on Forms', 'the lecture recording']);
    expect(titles(PartKind.text), ['Quiz - Week 3 quiz', 'Extra reading']);
    expect(pack.firstWhere((p) => p.title == 'Lecture 4.pptx').from, 'Week 3 › Extra reading');
    expect(isSlides('old deck.PPT'), isTrue); // old PowerPoint still counts as slides
  });

  test('Revision links.txt lists every link with its address, by where it was found', () async {
    final pack = await scanPack(mixedCourse, picked());
    final txt = revisionLinks(pack, courseNames: {'c1': 'Data Structures'});
    expect(revisionLinksName, 'Revision links.txt');
    expect(txt, startsWith('Revision links'));
    expect(txt, contains('Data Structures › Week 3\n- Practice on Forms\n  https://forms.office.com/x'));
    expect(txt, contains('Data Structures › Week 3 › Extra reading\n- the lecture recording\n  https://youtu.be/abc'));
  });

  testWidgets('revise: every kind of module item can be picked, with notes on quizzes and links', (tester) async {
    tester.view.physicalSize = const Size(400 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance(), canvas: mixedCourse);
    state.courses = const [CanvasCourse(id: 'c1', name: 'Data Structures', code: 'F28DA')];
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const StudyHelperScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Choose materials').hitTestable(), 100);
    await tester.tap(find.text('Choose materials'));
    await tester.pumpAndSettle();
    expect(find.text('Week 3 slides.pptx'), findsOneWidget);
    expect(find.text('Week 3 quiz'), findsOneWidget);
    expect(find.text('Practice on Forms'), findsOneWidget);
    expect(find.text('Link (title and address only)'), findsOneWidget);
    expect(find.textContaining('1 link to other sites'), findsOneWidget);
    expect(find.text('Labs'), findsNothing); // a heading, not material

    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('4 chosen'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Every PowerPoint and link is listed before starting, including the
    // ones written into the page.
    for (final f in [
      find.text('2 PowerPoints · 1 other file · 2 pages and quizzes · 2 links', skipOffstage: false),
      find.text('Lecture 4.pptx', skipOffstage: false),
      find.text('Notes.pdf', skipOffstage: false),
      find.text('the lecture recording', skipOffstage: false),
      find.textContaining('Saved in "Revision links.txt"', skipOffstage: false),
      find.textContaining('Canvas keeps the questions hidden', skipOffstage: false),
    ]) {
      expect(f, findsOneWidget);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      expect(find.text(tester.widget<Text>(f).data!).hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
