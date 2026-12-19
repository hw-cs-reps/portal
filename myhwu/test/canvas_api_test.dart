import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myhwu/services/canvas_api.dart';

void main() {
  test('assignments default to the future bucket and follow every page', () async {
    final seen = <Uri>[];
    final client = MockClient((req) async {
      seen.add(req.url);
      expect(req.headers['Cookie'], 'canvas_session=abc');
      if (req.url.queryParameters['page'] == '2') {
        return http.Response('while(1);[{"id":"2","name":"Lab 6","due_at":"2027-01-06T10:00:00Z"}]', 200);
      }
      return http.Response(
        '[{"id":"1","name":"ML report","due_at":"2027-01-20T23:59:00Z","submission":{"workflow_state":"unsubmitted"}}]',
        200,
        headers: {
          'link':
              '<https://canvas.hw.ac.uk/api/v1/courses/7/assignments?page=1>; rel="current",'
              '<https://canvas.hw.ac.uk/api/v1/courses/7/assignments?page=2>; rel="next"',
        },
      );
    });
    final api = CanvasApi(client: client, cookies: () async => 'canvas_session=abc');

    final work = await api.assignments('7');

    expect(seen.first.queryParameters['bucket'], 'future');
    expect(seen, hasLength(2));
    expect(work.map((a) => a.name), ['ML report', 'Lab 6']);
    expect(work.first.submitted, isFalse);
  });

  test('no cookies or a 401 means the sign-in expired', () async {
    final noCookies = CanvasApi(client: MockClient((_) async => http.Response('[]', 200)), cookies: () async => '');
    expect(noCookies.courses(), throwsA(isA<CanvasSessionExpired>()));

    final unauthorised = CanvasApi(client: MockClient((_) async => http.Response('', 401)), cookies: () async => 'x=1');
    expect(unauthorised.courses(), throwsA(isA<CanvasSessionExpired>()));
  });

  test('overdue means past due and not handed in', () {
    final now = DateTime(2026, 12, 18);
    CanvasAssignment a({required bool submitted, required DateTime due}) =>
        CanvasAssignment(id: '1', name: 'x', courseId: '1', url: '', dueAt: due, submitted: submitted);
    expect(a(submitted: false, due: DateTime(2026, 12, 10)).isOverdue(now), isTrue);
    expect(a(submitted: true, due: DateTime(2026, 12, 10)).isOverdue(now), isFalse);
    expect(a(submitted: false, due: DateTime(2026, 12, 20)).isOverdue(now), isFalse);
  });

  test('nextPage reads the Link header', () {
    const c = 'https://canvas.hw.ac.uk/api/v1/a';
    expect(CanvasApi.nextPage(null), isNull);
    expect(CanvasApi.nextPage('<$c?page=1>; rel="current"'), isNull);
    expect(CanvasApi.nextPage('<$c?page=1>; rel="current", <$c?page=3>; rel="next"').toString(), '$c?page=3');
  });

  test('nextPage never leaves Canvas, so the cookie stays there', () {
    expect(CanvasApi.nextPage('<https://evil.example/a?page=2>; rel="next"'), isNull);
    expect(CanvasApi.nextPage('<http://canvas.hw.ac.uk/api/v1/a?page=2>; rel="next"'), isNull);
  });
}
