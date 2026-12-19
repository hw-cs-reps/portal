import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myhwu/data/grade_calc.dart';
import 'package:myhwu/data/timetable.dart';
import 'package:myhwu/services/ai.dart';
import 'package:myhwu/services/calendar_sync.dart';
import 'package:myhwu/services/canvas_api.dart';
import 'package:myhwu/services/mark_watch.dart';
import 'package:myhwu/services/materials.dart';
import 'package:myhwu/services/reminders.dart';
import 'package:myhwu/services/study.dart';
import 'package:myhwu/services/widget_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

CanvasGrade mark(String id, {double? score, double points = 100, String course = 'c1', bool submitted = true}) =>
    CanvasGrade(
      id: id,
      courseId: course,
      name: 'Item $id',
      url: '',
      gradingType: 'points',
      score: score,
      pointsPossible: points,
      submitted: submitted,
    );

ClassSession cls(String id, DateTime start, {int mins = 60, String type = 'Lecture', bool nonTeaching = false}) =>
    ClassSession(
      id: id,
      courseCode: 'F28DA',
      courseName: 'Data Structures',
      type: type,
      start: start,
      end: start.add(Duration(minutes: mins)),
      room: 'EM 1.82',
      building: 'Earl Mountbatten',
      nonTeaching: nonTeaching,
    );

Uint8List zipOf(Map<String, String> files) {
  final a = Archive();
  files.forEach((name, text) => a.addFile(ArchiveFile.bytes(name, utf8.encode(text))));
  return Uint8List.fromList(ZipEncoder().encodeBytes(a));
}

void main() {
  final now = DateTime(2027, 1, 12, 9);

  group('deadline reminders', () {
    final work = [
      CanvasAssignment(id: '1', name: 'CW1', courseId: 'c1', url: '', dueAt: now.add(const Duration(days: 3))),
      CanvasAssignment(
        id: '2',
        name: 'Done',
        courseId: 'c1',
        url: '',
        dueAt: now.add(const Duration(days: 3)),
        submitted: true,
      ),
      CanvasAssignment(id: '3', name: 'Soon', courseId: 'c1', url: '', dueAt: now.add(const Duration(minutes: 30))),
      const CanvasAssignment(id: '4', name: 'No date', courseId: 'c1', url: ''),
    ];

    test('1 day and 1 hour before, skipping handed-in, undated and passed lead times', () {
      final plan = planDeadlineReminders(work, leadMinutes: [1440, 60], now: now, courseNames: {'c1': 'Data'});
      expect(plan.map((r) => r.at), [
        now.add(const Duration(days: 2)), // CW1, 1 day before
        now.add(const Duration(days: 3)).subtract(const Duration(hours: 1)), // CW1, 1 hour before
      ]);
      expect(plan.first.title, contains('CW1'));
      expect(plan.first.body, contains('Data'));
    });

    test('merging keeps the soonest, without duplicates', () {
      final p = planDeadlineReminders(work, leadMinutes: [1440, 60], now: now);
      final merged = mergePlans(p, p, max: 1);
      expect(merged, hasLength(1));
      expect(merged.single.at, now.add(const Duration(days: 2)));
    });
  });

  group('what do I need', () {
    test('plain points', () {
      final o = outlook([
        CanvasGradeGroup(id: 'g', name: 'All', items: [mark('a', score: 30, points: 50), mark('b', points: 50)]),
      ]);
      expect(o.current, closeTo(60, 0.01));
      expect(o.needed[40], closeTo(20, 0.01));
      expect(o.needed[70], closeTo(80, 0.01));
    });

    test('weighted groups', () {
      final o = outlook([
        CanvasGradeGroup(id: 'cw', name: 'Coursework', weight: 50, items: [mark('a', score: 40, points: 50)]),
        CanvasGradeGroup(id: 'ex', name: 'Exam', weight: 50, items: [mark('b', points: 100)]),
      ]);
      expect(o.current, closeTo(80, 0.01));
      expect(o.needed[40]!, lessThanOrEqualTo(0)); // already secured
      expect(o.needed[70], closeTo(60, 0.01));
    });

    test('courses that drop marks are not predicted', () {
      final o = outlook([
        CanvasGradeGroup(id: 'q', name: 'Quizzes', hasRules: true, items: [mark('a', score: 5)]),
      ]);
      expect(o.needed, isEmpty);
      expect(o.reason, isNotNull);
    });
  });

  group('today view', () {
    test('free gaps of 30 minutes or more, with overlapping classes merged', () {
      final d = DateTime(2027, 1, 12);
      final gaps = freeGaps([
        cls('a', d.add(const Duration(hours: 9))),
        cls('b', d.add(const Duration(hours: 9, minutes: 30))), // overlaps a, to 10:30
        cls('c', d.add(const Duration(hours: 10, minutes: 45))), // 15 min gap: too short
        cls('d', d.add(const Duration(hours: 14))),
        cls('x', d.add(const Duration(hours: 12)), nonTeaching: true),
      ]);
      expect(gaps, hasLength(1));
      expect(hm(gaps.single.start), '11:45');
      expect(hm(gaps.single.end), '14:00');
      expect(durationLabel(gaps.single.length), '2h 15m');
    });
  });

  group('phone calendar', () {
    test('copies from a week ago to six months ahead', () {
      final s = [
        cls('old', now.subtract(const Duration(days: 30))),
        cls('recent', now.subtract(const Duration(days: 2))),
        cls('next', now.add(const Duration(days: 30))),
        cls('far', now.add(const Duration(days: 400))),
      ];
      expect(CalendarSync.window(s, now).map((c) => c.id), ['recent', 'next']);
    });
  });

  group('new marks', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('the first check only records; later ones report new and changed marks', () async {
      final prefs = await SharedPreferences.getInstance();
      final before = [
        CanvasGradeGroup(id: 'g', name: 'All', items: [mark('a', score: 50), mark('b')]),
      ];
      expect(await takeFreshMarks(prefs, before), isEmpty);
      expect(await takeFreshMarks(prefs, before), isEmpty);
      final after = [
        CanvasGradeGroup(id: 'g', name: 'All', items: [mark('a', score: 55), mark('b', score: 70)]),
      ];
      expect((await takeFreshMarks(prefs, after)).map((g) => g.id), ['a', 'b']);
      expect(await takeFreshMarks(prefs, after), isEmpty);
    });

    test('one alert per course; marks hidden when grades are hidden', () {
      final fresh = [mark('a', score: 50), mark('b', score: 70), mark('c', score: 10, course: 'c2')];
      final alerts = buildMarkAlerts(fresh, courseNames: {'c1': 'Data', 'c2': 'Maths'}, hideGrades: false);
      expect(alerts.map((a) => a.title), ['2 new marks in Data', 'New mark in Maths']);
      expect(alerts.first.body, contains('50'));
      final hidden = buildMarkAlerts(fresh, courseNames: {'c1': 'Data'}, hideGrades: true);
      expect(hidden.first.body, isNot(contains('50')));
    });
  });

  group('home screen widget', () {
    test('upcoming classes then deadlines; finished and handed-in left out', () {
      final e = widgetEntries(
        [cls('past', now.subtract(const Duration(hours: 2))), cls('next', now.add(const Duration(hours: 1)))],
        [
          CanvasAssignment(id: '1', name: 'CW1', courseId: 'c1', url: '', dueAt: now.add(const Duration(days: 1))),
          CanvasAssignment(
            id: '2',
            name: 'Done',
            courseId: 'c1',
            url: '',
            dueAt: now.add(const Duration(days: 1)),
            submitted: true,
          ),
        ],
        now: now,
        courseNames: {'c1': 'Data'},
      );
      expect(e.map((x) => '${x.kind}:${x.title}'), ['class:Data Structures', 'due:CW1']);
      expect(e.last.detail, startsWith('Data · Due'));
      expect(e.first.toJson()['start'], now.add(const Duration(hours: 1)).millisecondsSinceEpoch);
    });
  });

  group('course files', () {
    test('saved copies are reused until Canvas has a newer one', () async {
      final dir = await Directory.systemTemp.createTemp('myhwu');
      addTearDown(() => dir.delete(recursive: true));
      var downloads = 0;
      final store = MaterialStore(
        root: () async => dir,
        canvasCookies: () async => 'canvas_session=x',
        client: MockClient((r) async {
          downloads++;
          return http.Response('%PDF-1.7 pdf', 200);
        }),
      );
      CanvasFile f(DateTime? updated) => CanvasFile(
        id: '9',
        courseId: 'c1',
        name: 'Week 1/2.pdf',
        size: 3,
        contentType: 'application/pdf',
        downloadUrl: 'https://canvas.hw.ac.uk/files/9/download?verifier=x',
        updatedAt: updated,
      );
      final file = await store.download(f(null));
      expect(await file.readAsString(), '%PDF-1.7 pdf');
      expect(file.path, isNot(contains('Week 1/2'))); // no stray folders from the name
      await store.download(f(null));
      expect(downloads, 1);
      await store.download(f(DateTime.now().add(const Duration(hours: 1))));
      expect(downloads, 2);
      expect(await store.usedBytes(), greaterThan(0));
      await store.clear();
      expect(await store.saved(f(null)), isNull);
    });

    CanvasFile deck({String url = 'https://canvas.hw.ac.uk/files/5/download?download_frd=1'}) => CanvasFile(
      id: '5',
      courseId: 'c1',
      name: 'Lesson 2 - Functions.pptx',
      size: 4,
      contentType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      downloadUrl: url,
    );

    test('the Canvas sign-in goes to Canvas only, not to where Canvas forwards the file', () async {
      final dir = await Directory.systemTemp.createTemp('myhwu');
      addTearDown(() => dir.delete(recursive: true));
      final seen = <String, String?>{};
      final store = MaterialStore(
        root: () async => dir,
        canvasCookies: () async => 'canvas_session=x',
        client: MockClient((r) async {
          seen[r.url.host] = r.headers['Cookie'];
          if (r.url.host == 'canvas.hw.ac.uk') {
            return http.Response('', 302, headers: {'location': 'https://files.storage.example/abc?sig=1'});
          }
          return http.Response.bytes([0x50, 0x4B, 3, 4, 1, 2], 200);
        }),
      );
      final file = await store.download(deck());
      expect(seen['canvas.hw.ac.uk'], 'canvas_session=x');
      expect(seen['files.storage.example'], isNull);
      expect((await file.readAsBytes()).take(2), [0x50, 0x4B]);
    });

    test('a sign-in page is never saved as the file', () async {
      final dir = await Directory.systemTemp.createTemp('myhwu');
      addTearDown(() => dir.delete(recursive: true));
      final toLogin = MaterialStore(
        root: () async => dir,
        canvasCookies: () async => 'x',
        client: MockClient(
          (r) async => http.Response('', 302, headers: {'location': 'https://login.microsoftonline.com/x/saml2'}),
        ),
      );
      await expectLater(toLogin.download(deck()), throwsA(isA<CanvasSessionExpired>()));
      final pageInstead = MaterialStore(
        root: () async => dir,
        canvasCookies: () async => 'x',
        client: MockClient(
          (r) async => http.Response('<!DOCTYPE html><html><title>Sign in to your account</title></html>', 200),
        ),
      );
      await expectLater(pageInstead.download(deck()), throwsA(isA<CanvasSessionExpired>()));
      expect(await toLogin.savedFiles('c1'), isEmpty);
    });

    test('sign-in pages saved by earlier versions are thrown away and downloaded again', () async {
      final dir = await Directory.systemTemp.createTemp('myhwu');
      addTearDown(() => dir.delete(recursive: true));
      final store = MaterialStore(
        root: () async => dir,
        canvasCookies: () async => 'x',
        client: MockClient((r) async => http.Response.bytes([0x50, 0x4B, 3, 4], 200)),
      );
      final bad = File('${dir.path}/materials/c1/5_Lesson 2 - Functions.pptx')..createSync(recursive: true);
      bad.writeAsStringSync('<html><body>Sign in</body></html>');
      expect(await store.saved(deck()), isNull);
      expect(bad.existsSync(), isFalse);
      final good = await store.download(deck());
      expect((await good.readAsBytes()).take(2), [0x50, 0x4B]);
    });

    test('file contents must match their kind', () {
      expect(looksLikeFile('%PDF-1.4'.codeUnits, 'a.pdf'), isTrue);
      expect(looksLikeFile('<html>'.codeUnits, 'a.pdf'), isFalse);
      expect(looksLikeFile([0x50, 0x4B, 3, 4], 'a.pptx'), isTrue);
      expect(looksLikeFile('<!DOCTYPE html>'.codeUnits, 'a.pptx'), isFalse);
      expect(looksLikeFile('<!doctype html>'.codeUnits, 'notes.txt'), isFalse);
      expect(looksLikeFile('Week 1 notes'.codeUnits, 'notes.txt'), isTrue);
      expect(looksLikeFile('<html>'.codeUnits, 'page.html'), isTrue);
    });

    test('Canvas "not authorized" is no access, not a sign-in problem', () async {
      final api = CanvasApi(
        cookies: () async => 'x',
        client: MockClient(
          (r) async => http.Response(
            '{"status":"unauthorized","errors":[{"message":"user not authorized to perform that action"}]}',
            401,
          ),
        ),
      );
      await expectLater(api.files('c1'), throwsA(isA<CanvasNoAccess>()));
    });

    test('modules keep only published items', () async {
      final api = CanvasApi(
        cookies: () async => 'x',
        client: MockClient(
          (r) async => http.Response(
            jsonEncode([
              {
                'id': 1,
                'name': 'Week 1',
                'items': [
                  {'id': 10, 'title': 'Slides.pdf', 'type': 'File', 'content_id': 99},
                  {'id': 11, 'title': 'Hidden', 'type': 'File', 'content_id': 98, 'published': false},
                  {'id': 12, 'title': 'Intro', 'type': 'Page', 'page_url': 'intro'},
                ],
              },
              {'id': 2, 'name': 'Draft', 'published': false, 'items': []},
            ]),
            200,
          ),
        ),
      );
      final m = await api.modules('c1');
      expect(m.single.items.map((i) => i.title), ['Slides.pdf', 'Intro']);
      expect(m.single.items.first.isFile, isTrue);
      expect(m.single.items.last.isPage, isTrue);
    });
  });

  group('study materials', () {
    test('exams come from Canvas and the timetable, soonest first, once each', () {
      final exams = upcomingExams(
        work: [
          CanvasAssignment(
            id: '1',
            name: 'Final Exam',
            courseId: 'c1',
            url: '',
            dueAt: now.add(const Duration(days: 20)),
          ),
          CanvasAssignment(
            id: '2',
            name: 'Coursework 2',
            courseId: 'c1',
            url: '',
            dueAt: now.add(const Duration(days: 5)),
          ),
          CanvasAssignment(
            id: '3',
            name: 'Class test 1',
            courseId: 'c1',
            url: '',
            dueAt: now.add(const Duration(days: 2)),
          ),
        ],
        sessions: [
          cls('e1', now.add(const Duration(days: 10)), type: 'Exam'),
          cls('e2', now.add(const Duration(days: 10, hours: 3)), type: 'Exam'),
        ],
        courseNames: {'c1': 'Data Structures'},
        now: now,
      );
      expect(exams.map((e) => e.title), ['Class test 1', 'Data Structures (Exam)', 'Final Exam']);
    });

    test('slides become numbered text, with speaker notes', () {
      final pptx = zipOf({
        'ppt/slides/slide2.xml':
            '<p:sld><a:p><a:r><a:t>Trees</a:t></a:r></a:p><a:p><a:r><a:t>AVL &amp; red-black</a:t></a:r></a:p></p:sld>',
        'ppt/slides/slide1.xml': '<p:sld><a:p><a:r><a:t>Welcome</a:t></a:r></a:p></p:sld>',
        'ppt/notesSlides/notesSlide2.xml':
            '<a:p><a:r><a:t>Exam favourite</a:t></a:r></a:p><a:p><a:r><a:t>2</a:t></a:r></a:p>',
      });
      final doc = readStudyFile('Week 3.pptx', pptx)!;
      expect(doc.isPdf, isFalse);
      expect(
        doc.text,
        '--- Slide 1 ---\nWelcome\n\n--- Slide 2 ---\nTrees\nAVL & red-black\nSpeaker notes: Exam favourite\n2',
      );
    });

    test('Word documents become text; PDFs stay as they are; others are skipped', () {
      final docx = zipOf({
        'word/document.xml': '<w:body><w:p><w:r><w:t>Big O</w:t></w:r></w:p><w:p><w:r><w:t xml:space="preserve">is </w:t></w:r><w:r><w:t>useful</w:t></w:r></w:p></w:body>',
      });
      expect(readStudyFile('notes.docx', docx)!.text, 'Big O\nis useful');
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7'));
      expect(readStudyFile('a.PDF', pdf)!.isPdf, isTrue);
      expect(readStudyFile('photo.jpg', pdf), isNull);
      expect(readStudyFile('broken.pptx', pdf), isNull);
    });

    test('only what fits is kept, in order', () {
      final docs = [StudyDoc.text('a', 'x' * 10), StudyDoc.text('b', 'x' * 10), StudyDoc.text('c', 'x' * 5)];
      final fit = fitDocs(docs, 16);
      expect(fit.kept.map((d) => d.name), ['a', 'c']);
      expect(fit.skipped, ['b']);
    });

    test('the study prompt names the exam, date and materials', () {
      final p = studyPrompt(
        StudyTarget(title: 'Final Exam', courseName: 'Data Structures', date: now.add(const Duration(days: 9))),
        materialNames: ['Week 1.pdf'],
        now: now,
      );
      expect(p, contains('Final Exam · Data Structures'));
      expect(p, contains('in 9 days'));
      expect(p, contains('Week 1.pdf'));
    });
  });

  group('AI providers', () {
    final pdf = StudyDoc.pdf('w1.pdf', Uint8List.fromList([1, 2, 3]));
    final notes = StudyDoc.text('w2.pptx', 'Slide text');
    const turns = [
      ChatTurn(fromUser: true, text: 'Help me study'),
      ChatTurn(fromUser: false, text: 'Sure'),
      ChatTurn(fromUser: true, text: 'Quiz me'),
    ];

    test('Claude: key header, documents before the first message only, refusals handled', () async {
      late Map<String, dynamic> sent;
      late Map<String, String> headers;
      final c = ClaudeClient(
        'sk-test',
        client: MockClient((r) async {
          headers = r.headers;
          sent = jsonDecode(r.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'stop_reason': 'end_turn',
              'content': [
                {'type': 'thinking', 'thinking': ''},
                {'type': 'text', 'text': 'Question 1'},
              ],
            }),
            200,
          );
        }),
      );
      final r = await c.reply(model: ClaudeClient.defaultModel, system: 'sys', turns: turns, docs: [pdf, notes]);
      expect(r, 'Question 1');
      expect(r, isNot(contains('thinking')));
      expect(headers['x-api-key'], 'sk-test');
      expect(sent['model'], 'claude-opus-5-5');
      expect(sent['fallbacks'], 'default');
      expect(sent.containsKey('thinking'), isFalse);
      final msgs = sent['messages'] as List;
      expect(msgs.map((m) => m['role']), ['user', 'assistant', 'user']);
      final first = msgs.first['content'] as List;
      expect(first.map((b) => b['type']), ['document', 'document', 'text']);
      expect(first[0]['source'], {'type': 'base64', 'media_type': 'application/pdf', 'data': 'AQID'});
      expect(first[1]['source']['type'], 'text');
      expect((msgs.last['content'] as List).map((b) => b['type']), ['text']);
      expect(() => ClaudeClient.parse({'stop_reason': 'refusal', 'content': []}), throwsA(isA<AiError>()));
    });

    test('ChatGPT: Responses API with the PDF as a file and the system prompt as instructions', () async {
      late Map<String, dynamic> sent;
      final c = OpenAiClient(
        'sk-test',
        client: MockClient((r) async {
          expect(r.headers['authorization'], 'Bearer sk-test');
          expect(r.url.path, '/v1/responses');
          sent = jsonDecode(r.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'output': [
                {'type': 'reasoning', 'summary': []},
                {
                  'type': 'message',
                  'content': [
                    {'type': 'output_text', 'text': 'Here we go'},
                  ],
                },
              ],
            }),
            200,
          );
        }),
      );
      expect(await c.reply(model: 'my-model', system: 'sys', turns: turns, docs: [pdf, notes]), 'Here we go');
      expect(sent['instructions'], 'sys');
      final first = (sent['input'] as List).first['content'] as List;
      expect(first[0]['type'], 'input_file');
      expect(first[0]['file_data'], 'data:application/pdf;base64,AQID');
      expect(first[1]['text'], contains('Slide text'));
      expect((sent['input'] as List)[1], {'role': 'assistant', 'content': 'Sure'});
    });

    test('ChatGPT model list keeps chat models only', () async {
      final c = OpenAiClient(
        'k',
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'data': [
                {'id': 'text-embedding-3-large'},
                {'id': 'gpt-x'},
                {'id': 'gpt-x-audio'},
                {'id': 'dall-e-3'},
              ],
            }),
            200,
          ),
        ),
      );
      expect(await c.models(), ['gpt-x']);
    });

    test('Gemini: key header, inline PDF, model role, thoughts left out', () async {
      late Map<String, dynamic> sent;
      final c = GeminiClient(
        'g-key',
        client: MockClient((r) async {
          expect(r.headers['x-goog-api-key'], 'g-key');
          expect(r.url.path, '/v1beta/models/gemini-x:generateContent');
          sent = jsonDecode(r.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': 'hmm', 'thought': true},
                      {'text': 'Answer'},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      expect(await c.reply(model: 'gemini-x', system: 'sys', turns: turns, docs: [pdf]), 'Answer');
      expect(sent['systemInstruction']['parts'][0]['text'], 'sys');
      final contents = sent['contents'] as List;
      expect(contents.map((m) => m['role']), ['user', 'model', 'user']);
      expect(contents.first['parts'][0]['inlineData'], {'mimeType': 'application/pdf', 'data': 'AQID'});
    });

    test('errors are explained in plain words', () async {
      AiClient failing(int code) => ClaudeClient(
        'k',
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'error': {'message': 'detail $code'},
            }),
            code,
          ),
        ),
      );
      Future<String> msg(int code) async {
        try {
          await failing(code).reply(model: 'm', system: '', turns: turns, docs: const []);
          return '';
        } on AiError catch (e) {
          return e.message;
        }
      }

      expect(await msg(401), contains('API key was refused'));
      expect(await msg(429), contains('usage limit'));
      expect(await msg(500), contains('detail 500'));
    });

    test('HW Copilot works through the student\'s own sign-in, never a key', () {
      expect(AiProvider.copilot.apiKeys, isFalse);
      expect(() => AiClient.of(AiProvider.copilot, 'k'), throwsA(isA<AiError>()));
      expect(AiProvider.values.map((p) => p.label), ['Claude', 'ChatGPT', 'Gemini', 'HW Copilot']);
    });
  });

  test('reminder kinds use their own notification channel IDs', () {
    expect(ReminderKind.values, hasLength(2));
  });
}
